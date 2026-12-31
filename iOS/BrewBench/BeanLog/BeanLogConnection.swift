import Foundation
import SwiftData
import Network
import UIKit

/// The open BeanLog workspace: its own store, session and sync coordinator.
@MainActor
final class ActiveWorkspace {
    let key: WorkspaceKey
    var record: WorkspaceRecord
    let container: ModelContainer
    var context: ModelContext { container.mainContext }
    let session: BLAuthSession?
    let api: BLSyncAPI?
    let coordinator: BLSyncCoordinator?
    var writer: BLWriter { BLWriter(key: key, context: context) }

    init(key: WorkspaceKey, record: WorkspaceRecord, container: ModelContainer, session: BLAuthSession?, api: BLSyncAPI?) {
        self.key = key
        self.record = record
        self.container = container
        self.session = session
        self.api = api
        self.coordinator = api.map { BLSyncCoordinator(key: key, context: container.mainContext, api: $0, deviceLabel: BeanLogConnection.deviceLabel) }
    }
}

/// BeanLog-connected mode, explicitly separate from standalone and legacy Vapor operation.
///
/// * Never turned on automatically: only "Masuk ke BeanLog" activates it.
/// * Signing in never uploads anything: the workspace store starts empty and is filled
///   from the server's bootstrap. Existing local records move only through the explicit,
///   previewed import (`BLHistoryImport`).
/// * One store per (server, account, workspace). Switching accounts opens another store;
///   pending operations always stay with the workspace that created them.
///
/// Offline policy:
/// * Session revoked or expired on the server → the workspace stays open read-only for
///   browsing, brewing keeps working offline, and every pending operation is kept; sync
///   resumes after signing in again **to the same account** (another account opens its own store).
/// * Explicit sign-out → the session is ended on the server and the tokens deleted; the
///   app returns to local mode and the workspace store stays on disk, unseen, with its pending
///   operations, until the same account signs in again or the user deletes it explicitly
///   ("Hapus data BeanLog dari HP ini", which states how many unsent changes would be lost).
@MainActor
final class BeanLogConnection: ObservableObject {
    @Published private(set) var workspace: ActiveWorkspace?
    @Published private(set) var isSyncing = false
    @Published private(set) var sessionEnded = false
    @Published private(set) var statusText: String?
    @Published private(set) var pendingCount = 0
    /// Restore reconciliation: acknowledged items the server no longer has (Phase 7E).
    @Published private(set) var missingCount = 0
    @Published private(set) var lastSyncAt: Date?
    /// What happened to the server session opened by the last sign-in that then failed locally (for example a refused
    /// Keychain write): `.confirmed` only if the server answered the logout with a 2xx. `nil` when the last sign-in
    /// succeeded. Not shown to the person; a persistent retry of an unconfirmed revocation is a documented follow-up.
    private(set) var lastFailedSignInCleanup: LogoutOutcome?
    /// Offline as the user should see it: the network path is down, or the last sync could not
    /// reach the server (airplane mode, server down). True until one of them says otherwise.
    @Published private(set) var isOnline = true
    private var pathSatisfied = true { didSet { isOnline = pathSatisfied && serverReachable } }
    private var serverReachable = true { didSet { isOnline = pathSatisfied && serverReachable } }
    /// Bumped after every sync so views re-read the store.
    @Published private(set) var revision = 0

    let registry: WorkspaceRegistry
    private let credentials: BLCredentialStoring
    private let transport: BLHTTPTransport
    private let storeBase: URL?
    private var pendingSync: Task<Void, Never>?
    private var monitor: NWPathMonitor?
    private var timer: Timer?

    static var deviceLabel: String { "Brew Bench · \(UIDevice.current.model)" }

    init(registry: WorkspaceRegistry? = nil, credentials: BLCredentialStoring? = nil,
         transport: BLHTTPTransport? = nil, storeBase: URL? = nil, restore: Bool = true) {
        self.registry = registry ?? WorkspaceRegistry()
        self.credentials = credentials ?? BLKeychainStore()
        self.transport = transport ?? BLURLSessionTransport()
        self.storeBase = storeBase
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-beanlogResetForTesting") { resetForTesting() }
        #endif
        if restore { self.restore() }
    }

    var isConnected: Bool { workspace != nil }

    /// Reopen the active workspace at launch, with its tokens if they still exist.
    private func restore() {
        guard let key = registry.active, let record = registry.record(key) else { return }
        // A beta build talks to its own server only: a workspace restored from another server is not opened.
        if let fixed = BetaConfig.server(), let beta = try? BLServer.parse(fixed), key.server != beta.origin {
            statusText = L10n.Beta.otherServerIgnored
            return
        }
        do {
            let container = try WorkspaceDirectory.openContainer(for: key, base: storeBase)
            let tokens = credentials.load(key)
            let server = try BLServer.parse(key.server)
            let session = tokens.map { BLAuthSession(key: key, server: server, tokens: $0, transport: transport, credentials: credentials) }
            open(ActiveWorkspace(key: key, record: record, container: container, session: session, api: session.map(BLAPI.init)))
            sessionEnded = session == nil
        } catch {
            statusText = error.localizedDescription
        }
    }

    private func open(_ ws: ActiveWorkspace) {
        workspace = ws
        if let session = ws.session {
            let key = ws.key
            Task { await session.setOnEnded { [weak self] _ in Task { @MainActor in self?.handleSessionEnded(for: key) } } }
        }
        _ = try? ws.coordinator?.state() ?? BLSyncCoordinator(key: ws.key, context: ws.context, api: NoAPI()).state()
        refreshCounts()
        startMonitoring()
    }

    /// Only the open workspace's session can mark the UI as signed out.
    private func handleSessionEnded(for key: WorkspaceKey) {
        guard workspace?.key == key else { return }
        sessionEnded = true
        statusText = L10n.BeanLog.sessionEnded
    }

    // MARK: Sign in / out

    func signIn(server serverText: String, email: String, password: String) async throws {
        let server = try BLServer.parse(serverText)
        let result = try await BLAuthAPI.login(server: server, email: email.trimmingCharacters(in: .whitespaces),
                                               password: password, deviceLabel: Self.deviceLabel, transport: transport)
        let tokens = try BLAuthAPI.tokens(from: result, server: server)
        let key = WorkspaceKey(server: server.origin, accountID: result.account.publicID.lowercased(),
                               workspaceID: result.workspace.publicID.lowercased())
        let session = BLAuthSession(key: key, server: server, tokens: tokens, transport: transport, credentials: credentials)
        // Prepare the new workspace completely before closing the current one: a failure
        // leaves the current workspace open and ends the new server session.
        let storeExisted = WorkspaceDirectory.exists(key, base: storeBase)
        let container: ModelContainer
        do {
            container = try prepareWorkspace(key, tokens: tokens)
        } catch {
            // The container is released by now. Remove only what THIS sign-in created: a store that was already on the
            // phone (earlier sign-in, unsent changes) is never deleted here.
            if !storeExisted { try? WorkspaceDirectory.delete(key, base: storeBase) }
            // Best effort, and honest about it: the server session counts as ended only if the server said so.
            lastFailedSignInCleanup = await session.signOut()
            throw error
        }
        lastFailedSignInCleanup = nil
        // Switching accounts: the previous session is ended on the server (its tokens would
        // never be used again; signing in again always starts a new session). Its store and
        // pending operations stay on disk, owned by it.
        BetaExport.removeTemporaryFile()
        if let previous = workspace, previous.key != key {
            await previous.session?.signOut()
            credentials.delete(previous.key)
        }
        stopMonitoring()
        workspace = nil
        isSyncing = false
        let record = WorkspaceRecord(key: key, email: result.account.email, displayName: result.account.displayName,
                                     workspaceName: result.workspace.name, lastSignedInAt: Date())
        registry.remember(record)
        registry.active = key
        sessionEnded = false
        statusText = nil
        open(ActiveWorkspace(key: key, record: record, container: container, session: session, api: BLAPI(session: session)))
        await syncNow()
    }

    /// Opens (creating it when needed) the workspace store and saves the session tokens. Throws without keeping the store open.
    private func prepareWorkspace(_ key: WorkspaceKey, tokens: BLTokens) throws -> ModelContainer {
        let container = try WorkspaceDirectory.openContainer(for: key, base: storeBase)
        try credentials.save(tokens, for: key)
        return container
    }

    /// Operator-issued recovery code and a new password. Signs nobody in: the server revokes every session.
    func redeemRecovery(server serverText: String, token: String, newPassword: String) async throws {
        let server = try BLServer.parse(serverText)
        try await BLAuthAPI.redeemRecovery(server: server, token: token, newPassword: newPassword, transport: transport)
    }

    /// Explicit sign-out (see the offline policy above). Nothing local is deleted.
    func signOut() async {
        guard let ws = workspace else { return }
        await ws.session?.signOut()
        credentials.delete(ws.key)
        BetaExport.removeTemporaryFile()
        registry.active = nil
        stopMonitoring()
        workspace = nil
        sessionEnded = false
        statusText = nil
        pendingCount = 0
    }

    /// Delete the signed-in account on the server (irreversible), then every trace of it on this
    /// phone: tokens, the workspace store with its unsent operations, the registry entry and any
    /// unfinished timer. Nothing local is touched unless the server confirmed (204): a wrong
    /// password or no connection leaves everything as it was.
    func deleteAccount(password: String) async throws {
        guard let ws = workspace, let api = ws.api as? BLAPI else { throw BLError.sessionEnded("signed_out") }
        try await api.deleteAccount(password: password)
        pendingSync?.cancel()
        stopMonitoring()
        let key = ws.key
        // Forget the account everywhere first, so the screen that re-renders when `workspace`
        // becomes nil no longer lists it under "Tersimpan di HP ini".
        await ws.session?.signOutLocally()
        credentials.delete(key)
        registry.forget(key)
        registry.active = nil
        workspace = nil
        isSyncing = false
        sessionEnded = false
        statusText = nil
        pendingCount = 0
        missingCount = 0
        BetaExport.removeTemporaryFile()
        do { try WorkspaceDirectory.delete(key, base: storeBase) }
        catch { statusText = L10n.Beta.deleteLocalLeftover }   // the account is gone; say so if the phone copy could not be removed
        BrewSessionStore.clear(workspace: key.directoryName)
    }

    /// Pending operations of a (signed-out) workspace store, for the delete confirmation.
    /// `nil` when the store cannot be opened: the count is unknown, never "0".
    func pendingOperations(in key: WorkspaceKey) -> Int? {
        if let ws = workspace, ws.key == key { return pendingCount }
        guard let container = try? WorkspaceDirectory.openContainer(for: key, base: storeBase) else { return nil }
        let p = OperationState.pending.rawValue
        return (try? container.mainContext.fetchCount(FetchDescriptor<BLOperation>(predicate: #Predicate { $0.state == p }))) ?? 0
    }

    /// Explicitly delete a signed-out workspace's local copy (the caller confirmed it,
    /// knowing how many unsent changes it holds). Never the active one.
    func forget(_ key: WorkspaceKey) async throws {
        guard workspace?.key != key else { return }
        // Still holding a session for it? End it on the server too (best effort).
        if let tokens = credentials.load(key), let server = try? BLServer.parse(key.server) {
            await BLAuthSession(key: key, server: server, tokens: tokens, transport: transport, credentials: credentials).signOut()
        }
        credentials.delete(key)
        try WorkspaceDirectory.delete(key, base: storeBase)
        registry.forget(key)
    }

    // MARK: Sync

    func scheduleSync(after delay: TimeInterval = 1.5) {
        pendingSync?.cancel()
        pendingSync = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if Task.isCancelled { return }
            await self?.syncNow()
        }
    }

    /// `force` (the manual button): send waiting operations now, ignoring their backoff.
    func syncNow(force: Bool = false) async {
        guard let ws = workspace, let coordinator = ws.coordinator, !coordinator.isRunning else { refreshCounts(); return }
        guard !sessionEnded else { statusText = L10n.BeanLog.sessionEnded; refreshCounts(); return }
        isSyncing = true
        let report = await coordinator.sync(force: force)
        // The user may have switched accounts meanwhile: that report is not about this UI.
        guard workspace?.key == ws.key else { return }
        isSyncing = false
        serverReachable = !(report.error.map(isNetworkFailure) ?? false)
        if case .sessionEnded? = report.error { handleSessionEnded(for: ws.key) }
        else if let e = report.error { statusText = e.isTransient ? L10n.BeanLog.offline : e.errorDescription }
        else { statusText = nil }
        refreshCounts()
    }

    /// Transport-level failure (no answer), as opposed to a server that answered "slow down".
    private func isNetworkFailure(_ e: BLError) -> Bool {
        if case .network = e { return true }
        if case .unavailable = e { return true }
        return false
    }

    /// The server stores Brew Bench stars (`review_rating_5`); otherwise they stay on the phone.
    var supportsRating5: Bool {
        guard let ws = workspace else { return false }
        return (try? ws.context.fetch(FetchDescriptor<BLSyncState>()).first)?.supportsRating5 ?? false
    }

    /// Why the last full re-bootstrap happened (server restore, compaction), if it said.
    var lastRebuildReason: String? {
        guard let ws = workspace else { return nil }
        return (try? ws.context.fetch(FetchDescriptor<BLSyncState>()).first)?.lastRebuildReason
    }

    func refreshCounts() {
        guard let ws = workspace else { pendingCount = 0; missingCount = 0; return }
        let p = OperationState.pending.rawValue
        pendingCount = (try? ws.context.fetchCount(FetchDescriptor<BLOperation>(predicate: #Predicate { $0.state == p }))) ?? 0
        missingCount = BLRestore.missingCount(ws.context)
        lastSyncAt = (try? ws.context.fetch(FetchDescriptor<BLSyncState>()).first)?.lastSyncAt
        revision += 1
    }

    /// After a local write: refresh the UI now and send soon.
    func didWrite() {
        refreshCounts()
        scheduleSync()
    }

    private func startMonitoring() {
        stopMonitoring()
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                self?.pathSatisfied = online
                if online { self?.scheduleSync(after: 1) }
            }
        }
        m.start(queue: DispatchQueue(label: "beanlog.path"))
        monitor = m
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.pendingCount > 0, UIApplication.shared.applicationState == .active else { return }
                await self.syncNow()
            }
        }
    }

    private func stopMonitoring() {
        monitor?.cancel()
        monitor = nil
        timer?.invalidate()
        timer = nil
    }

    #if DEBUG
    /// Isolated simulator testing only: forget every BeanLog workspace, token and store.
    /// Never touches the legacy Brew Bench store.
    private func resetForTesting() {
        BrewSessionStore.clear()
        for r in registry.known {
            credentials.delete(r.key)
            try? WorkspaceDirectory.delete(r.key, base: storeBase)
            registry.forget(r.key)
        }
        registry.active = nil
        if let root = try? WorkspaceDirectory.root(storeBase) { try? FileManager.default.removeItem(at: root) }
    }
    #endif
}

/// Placeholder API for a workspace without a session (state bootstrap only).
private final class NoAPI: BLSyncAPI {
    func meta() async throws -> BLMeta { throw BLError.sessionEnded("signed_out") }
    func changes(cursor: String?, limit: Int) async throws -> BLChangePage { throw BLError.sessionEnded("signed_out") }
    func operations(_ batch: BLOperationBatch) async throws -> BLOperationBatchResult { throw BLError.sessionEnded("signed_out") }
    func ack(deviceID: String, cursor: String) async throws { throw BLError.sessionEnded("signed_out") }
    func bagOptions(observationID: String) async throws -> [BLBagOption] { throw BLError.sessionEnded("signed_out") }
    func validateImport(_ body: Data) async throws -> JSONValue { throw BLError.sessionEnded("signed_out") }
    func commitImport(_ body: Data) async throws -> JSONValue { throw BLError.sessionEnded("signed_out") }
}

// MARK: - Brew contexts and selection

extension BeanLogConnection {
    struct Selection {
        var coffee: BLCoffee?
        var bag: BLBag?
    }

    func selection() -> Selection {
        guard let ctx = workspace?.context, let st = try? ctx.fetch(FetchDescriptor<BLSyncState>()).first else { return Selection() }
        let coffeeID = st.selectedCoffeeID, bagID = st.selectedBagID
        let coffee = coffeeID.flatMap { id in try? ctx.fetch(FetchDescriptor<BLCoffee>(predicate: #Predicate { $0.id == id })).first }
        let bag = bagID.flatMap { id in try? ctx.fetch(FetchDescriptor<BLBag>(predicate: #Predicate { $0.id == id })).first }
        // A finished/cancelled bag or an archived coffee is never preselected or sent.
        guard let coffee, coffee.archivedAt == nil else { return Selection() }
        return Selection(coffee: coffee, bag: (bag?.coffeeID == coffee.id && bag?.status == "active") ? bag : nil)
    }

    static func bagLabel(_ bag: BLBag) -> String {
        var parts = [BLStock.grams(bag.purchasedWeightMg)]
        if let r = bag.roastDate { parts.append("roast \(r)") }
        return parts.joined(separator: " · ")
    }

    /// Context for an adaptive-template brew in connected mode, or nil in local mode. The
    /// template run holds the exact engine inputs and outputs, computed by the bundled engine;
    /// it is attached only when the server's registry knows the template and the bundled
    /// engine is the registry's.
    func templateContext(recipe: RecipeSummary, model: BrewModel, app: AppState, engine: RecipeEngine) -> ConnectedBrewContext? {
        guard let ws = workspace, let st = try? ws.context.fetch(FetchDescriptor<BLSyncState>()).first else { return nil }
        let sel = selection()
        let compat = BLTemplates.compatibility(templateID: recipe.id, registryIDs: st.registryTemplateIDs,
                                               engineSHA: BLTemplates.bundledSHA)
        let run = compat == .supported
            ? BLTemplates.run(model: model, engineVersion: engine.version, doseG: app.dose(for: recipe), roast: app.roast,
                              strength: app.strength, ratioOverride: app.ratioOverride(for: recipe))
            : nil
        let water = model.isEspresso || model.hot <= 0 ? nil : Int((model.hot * 1000).rounded())
        return ConnectedBrewContext(coffeeID: sel.coffee?.id, coffeeName: sel.coffee?.name, bagID: sel.bag?.id,
                                    bagLabel: sel.bag.map(Self.bagLabel), recipeKind: "template", recipeVersionID: nil,
                                    templateRun: run, engineVersion: run == nil ? nil : engine.version,
                                    method: BLTemplates.method(for: recipe, registryMethod: st.method(for: recipe.id)),
                                    waterMg: water, notice: compat == .supported ? nil : L10n.BeanLog.unsupportedTemplate)
    }

    struct SavedRecipeBrew {
        let recipe: BLRecipe
        let version: BLRecipeVersion
        let context: ConnectedBrewContext
    }

    func savedRecipe(versionID: String) -> SavedRecipeBrew? {
        guard let ctx = workspace?.context,
              let version = try? ctx.fetch(FetchDescriptor<BLRecipeVersion>(predicate: #Predicate { $0.id == versionID })).first else { return nil }
        let rid = version.recipeID
        guard let recipe = try? ctx.fetch(FetchDescriptor<BLRecipe>(predicate: #Predicate { $0.id == rid })).first,
              BLSavedRecipe.isSupported(recipe, version) else { return nil }
        let sel = selection()
        let context = ConnectedBrewContext(coffeeID: sel.coffee?.id, coffeeName: sel.coffee?.name, bagID: sel.bag?.id,
                                           bagLabel: sel.bag.map(Self.bagLabel), recipeKind: "saved", recipeVersionID: version.id,
                                           templateRun: nil, engineVersion: nil, method: recipe.method,
                                           waterMg: recipe.method == "espresso" ? nil : version.waterMg, notice: nil,
                                           doseMg: version.doseMg, grindText: version.grindSetting)
        return SavedRecipeBrew(recipe: recipe, version: version, context: context)
    }
}

extension BeanLogConnection {
    /// Reads from the open workspace store; empty when local mode is active.
    func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T> = FetchDescriptor<T>()) -> [T] {
        guard let ctx = workspace?.context else { return [] }
        return (try? ctx.fetch(descriptor)) ?? []
    }
}
