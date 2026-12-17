import SwiftUI
import SwiftData

/// BeanLog in the account sheet: sign in, sync status, sign out, local copies of other
/// accounts, and the explicit history import. Independent of the legacy server card above.
@MainActor
struct BeanLogAccountCard: View {
    @EnvironmentObject private var beanlog: BeanLogConnection
    @Environment(\.modelContext) private var legacyContext

    @State private var server = ""
    /// A beta build always signs in to its own server, whatever the field holds.
    private var effectiveServer: String { BetaConfig.server() ?? server }
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @State private var confirmSignOut = false
    @State private var forgetting: WorkspaceRecord?
    @State private var importing = false
    @State private var showRecovery = false
    @State private var recoveryCode = ""
    @State private var recoveryPassword = ""
    @State private var recoveryDone = false

    var body: some View {
        NBCard(fill: NB.green) {
            NBSectionHeader(title: L10n.BeanLog.title, systemName: "leaf.fill", fill: NB.surface, compact: true)
            if let ws = beanlog.workspace {
                connected(ws)
            } else {
                signInForm
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.nbSmall).foregroundStyle(NB.ink)
                    .nbInset(NB.pink)
                    .accessibilityIdentifier("beanlog.error")
            }
            otherWorkspaces
        }
        .sheet(isPresented: $importing) { BeanLogImportView() }
        .confirmationDialog(L10n.BeanLog.signOut, isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button(L10n.BeanLog.signOut, role: .destructive) { Task { await beanlog.signOut() } }
                .accessibilityIdentifier("beanlog.signOut.confirm")
            Button(L10n.BeanLog.cancel, role: .cancel) {}
        } message: {
            Text(beanlog.pendingCount > 0 ? L10n.BeanLog.signOutPending(beanlog.pendingCount) : L10n.BeanLog.signOutWarning)
        }
        .confirmationDialog(L10n.BeanLog.forgetDevice, isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }),
                            titleVisibility: .visible, presenting: forgetting) { record in
            Button(L10n.BeanLog.forgetYes, role: .destructive) {
                Task { do { try await beanlog.forget(record.key) } catch { self.error = error.localizedDescription } }
            }
            Button(L10n.BeanLog.cancel, role: .cancel) {}
        } message: { record in
            Text(beanlog.pendingOperations(in: record.key).map(L10n.BeanLog.forgetConfirm) ?? L10n.BeanLog.forgetConfirmUnknown)
        }
        .onAppear {
            if server.isEmpty {
                #if DEBUG
                server = ProcessInfo.processInfo.environment["BEANLOG_DEV_SERVER"] ?? ""
                #endif
            }
        }
    }

    private var signInForm: some View {
        VStack(alignment: .leading, spacing: NBSpace.s) {
            Text(L10n.BeanLog.connectHint).font(.nbSmall).foregroundStyle(NB.ink)
            if let fixed = BetaConfig.server() {
                Text("\(L10n.BeanLog.server): \(fixed)").font(.nbMonoSmall).foregroundStyle(NB.ink)
                    .accessibilityIdentifier("beanlog.server.fixed")
            } else {
                TextField(L10n.BeanLog.serverField, text: $server)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    .nbField(NB.surface)
                    .accessibilityIdentifier("beanlog.server")
            }
            TextField(L10n.BeanLog.email, text: $email)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.emailAddress)
                .textContentType(.username)
                .nbField(NB.surface)
                .accessibilityIdentifier("beanlog.email")
            SecureField(L10n.BeanLog.password, text: $password)
                .textContentType(.password)
                .nbField(NB.surface)
                .accessibilityIdentifier("beanlog.password")
            Button {
                Task { await signIn() }
            } label: {
                Label(busy ? L10n.BeanLog.signingIn : L10n.BeanLog.signIn, systemImage: "arrow.right.circle.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(NBButtonStyle(fill: NB.lime))
            .disabled(busy || effectiveServer.isEmpty || email.isEmpty || password.isEmpty)
            .accessibilityIdentifier("beanlog.signIn")
            recovery
        }
    }

    private var recovery: some View {
        VStack(alignment: .leading, spacing: NBSpace.s) {
            Button { showRecovery.toggle(); recoveryDone = false } label: {
                Label(L10n.Beta.recoveryToggle, systemImage: showRecovery ? "chevron.down" : "chevron.right").font(.nbSmall.weight(.semibold))
            }
            .buttonStyle(.plain).foregroundStyle(NB.ink)
            .accessibilityIdentifier("beanlog.recovery.toggle")
            if showRecovery {
                Text(L10n.Beta.recoveryHint).font(.nbSmall).foregroundStyle(NB.ink)
                TextField(L10n.Beta.recoveryCode, text: $recoveryCode)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .nbField(NB.surface).accessibilityIdentifier("beanlog.recovery.code")
                SecureField(L10n.Beta.recoveryNewPassword, text: $recoveryPassword)
                    .textContentType(.newPassword)
                    .nbField(NB.surface).accessibilityIdentifier("beanlog.recovery.password")
                Button { Task { await redeem() } } label: {
                    Label(L10n.Beta.recoveryRedeem, systemImage: "key.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(NBButtonStyle(fill: NB.surface))
                .disabled(busy || effectiveServer.isEmpty || recoveryCode.isEmpty || recoveryPassword.isEmpty)
                .accessibilityIdentifier("beanlog.recovery.redeem")
                if recoveryDone {
                    Text(L10n.Beta.recoveryDone).font(.nbSmall.weight(.semibold)).foregroundStyle(NB.ink).nbInset(NB.lime)
                        .accessibilityIdentifier("beanlog.recovery.done")
                }
            }
        }
    }

    private func redeem() async {
        busy = true; error = nil; recoveryDone = false
        defer { busy = false }
        do {
            try await beanlog.redeemRecovery(server: effectiveServer, token: recoveryCode, newPassword: recoveryPassword)
            recoveryCode = ""; recoveryPassword = ""; recoveryDone = true
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? L10n.BeanLog.refusedGeneric
        }
    }

    private func connected(_ ws: ActiveWorkspace) -> some View {
        VStack(alignment: .leading, spacing: NBSpace.s) {
            VStack(alignment: .leading, spacing: NBSpace.xxs) {
                NBLabel(L10n.BeanLog.connectedAs)
                Text(ws.record.displayName ?? ws.record.email).font(.nbStrong).foregroundStyle(NB.ink)
                    .accessibilityIdentifier("beanlog.account")
                Text("\(L10n.BeanLog.workspace): \(ws.record.workspaceName)").font(.nbSmall).foregroundStyle(NB.ink)
                Text("\(L10n.BeanLog.server): \(ws.key.server)").font(.nbMonoSmall).foregroundStyle(NB.ink)
            }
            BeanLogSyncStatus()
            BLRestoreBanner()
            if beanlog.sessionEnded {
                Text(L10n.BeanLog.sessionEnded).font(.nbSmall).foregroundStyle(NB.ink).nbInset(NB.yellow)
                    .accessibilityIdentifier("beanlog.sessionEnded")
                // Signing in again: same account resumes this store; another opens its own.
                VStack(alignment: .leading, spacing: NBSpace.s) {
                    TextField(L10n.BeanLog.email, text: $email).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .nbField(NB.surface)
                        .accessibilityIdentifier("beanlog.email")
                    SecureField(L10n.BeanLog.password, text: $password).nbField(NB.surface)
                        .accessibilityIdentifier("beanlog.password")
                    Button { server = ws.key.server; Task { await signIn() } } label: {
                        Label(L10n.BeanLog.signIn, systemImage: "arrow.right.circle.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(NBButtonStyle(fill: NB.lime))
                    .disabled(busy || email.isEmpty || password.isEmpty)
                    .accessibilityIdentifier("beanlog.signIn")
                }
            }
            HStack(spacing: NBSpace.s) {
                Button { Task { await beanlog.syncNow(force: true) } } label: {
                    Label(beanlog.isSyncing ? L10n.BeanLog.syncing : L10n.BeanLog.syncNow, systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(NBButtonStyle(fill: NB.surface))
                .disabled(beanlog.isSyncing || beanlog.sessionEnded)
                .accessibilityIdentifier("beanlog.syncNow")
                Button { confirmSignOut = true } label: { Label(L10n.BeanLog.signOut, systemImage: "rectangle.portrait.and.arrow.right") }
                    .buttonStyle(NBButtonStyle(fill: NB.surface))
                    .accessibilityIdentifier("beanlog.signOut")
            }
            Button { importing = true } label: { Label(L10n.BeanLog.importTitle, systemImage: "square.and.arrow.up.on.square") }
                .buttonStyle(NBButtonStyle(fill: NB.surface))
                .disabled(beanlog.sessionEnded)
                .accessibilityIdentifier("beanlog.import")
        }
    }

    @ViewBuilder
    private var otherWorkspaces: some View {
        let others = beanlog.registry.known.filter { $0.key != beanlog.workspace?.key }
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: NBSpace.xs) {
                NBLabel("Tersimpan di HP ini")
                ForEach(others, id: \.key) { r in
                    HStack {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(r.email).font(.nbSmall.weight(.semibold)).foregroundStyle(NB.ink)
                            Text(r.key.server).font(.nbMonoSmall).foregroundStyle(NB.muted)
                        }
                        Spacer()
                        Button { forgetting = r } label: { Image(systemName: "trash") }
                            .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 44, hPadding: NBSpace.s))
                            .accessibilityLabel(L10n.BeanLog.forgetDevice)
                    }
                }
            }
        }
    }

    private func signIn() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await beanlog.signIn(server: effectiveServer, email: email, password: password)
            password = ""
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

/// One line of sync state: pending count, last sync, offline or error text.
@MainActor
struct BeanLogSyncStatus: View {
    @EnvironmentObject private var beanlog: BeanLogConnection

    var body: some View {
        VStack(alignment: .leading, spacing: NBSpace.xxs) {
            HStack(spacing: NBSpace.xs) {
                Image(systemName: beanlog.pendingCount > 0 ? "clock.arrow.circlepath" : "checkmark.icloud.fill")
                Text(beanlog.pendingCount > 0 ? L10n.BeanLog.pending(beanlog.pendingCount) : L10n.BeanLog.allSynced)
                    .accessibilityIdentifier("beanlog.pendingCount")
            }
            .font(.nbSmall.weight(.semibold)).foregroundStyle(NB.ink)
            Text(beanlog.lastSyncAt.map { L10n.BeanLog.lastSync($0.formatted(.relative(presentation: .named).locale(Locale(identifier: "id_ID")))) } ?? L10n.BeanLog.neverSynced)
                .font(.nbSmall).foregroundStyle(NB.muted)
            if let s = beanlog.statusText, !beanlog.sessionEnded {
                Text(s).font(.nbSmall).foregroundStyle(NB.ink).accessibilityIdentifier("beanlog.status")
            }
        }
    }
}

/// Explicit, previewed import of the local Brew Bench history into the connected workspace.
@MainActor
struct BeanLogImportView: View {
    @EnvironmentObject private var beanlog: BeanLogConnection
    @Environment(\.modelContext) private var legacyContext
    @Environment(\.dismiss) private var dismiss
    @State private var summary: BLHistoryImport.Summary?
    @State private var body_: Data?
    @State private var report: BLHistoryImport.Report?
    @State private var result: BLHistoryImport.Report?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.section) {
                HStack {
                    Text(L10n.BeanLog.importTitle).font(.nbH2).foregroundStyle(NB.ink)
                    Spacer()
                    Button { dismiss() } label: { Label(L10n.BeanLog.cancel, systemImage: "xmark") }.buttonStyle(.nb)
                        .accessibilityIdentifier("import.cancel")
                }
                Text(L10n.BeanLog.importHint).font(.nbBody).foregroundStyle(NB.ink)
                if let summary {
                    NBCard {
                        NBLabel("Dari HP ini")
                        Text("\(summary.beans) bean · \(summary.brews) seduhan · \(summary.favorites) favorit")
                            .font(.nbStrong).foregroundStyle(NB.ink).accessibilityIdentifier("import.summary")
                    }
                }
                if let report { reportCard(report, title: "Hasil cek (belum ada yang diimpor)") }
                if let result { reportCard(result, title: result.status == "no_changes" ? L10n.BeanLog.importNothing : L10n.BeanLog.importDone) }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill").font(.nbSmall).foregroundStyle(NB.ink).nbInset(NB.pink)
                }
                if result == nil {
                    if report == nil {
                        Button { Task { await check() } } label: { Label(L10n.BeanLog.importCheck, systemImage: "magnifyingglass").frame(maxWidth: .infinity) }
                            .buttonStyle(NBButtonStyle(fill: NB.lime)).disabled(busy)
                            .accessibilityIdentifier("import.check")
                    } else if report?.canCommit == true {
                        Button { Task { await commit() } } label: { Label(L10n.BeanLog.importConfirm, systemImage: "checkmark").frame(maxWidth: .infinity) }
                            .buttonStyle(NBButtonStyle(fill: NB.lime)).disabled(busy)
                            .accessibilityIdentifier("import.confirm")
                    }
                }
            }
            .nbSheetPage()
        }
        .background(NB.bg.ignoresSafeArea())
    }

    private func reportCard(_ r: BLHistoryImport.Report, title: String) -> some View {
        NBCard {
            Text(title).font(.nbH3).foregroundStyle(NB.ink)
            ForEach(r.counts.sorted(by: { $0.key < $1.key }), id: \.key) { k, v in
                HStack { Text(k).font(.nbMonoSmall); Spacer(); Text("\(v)").font(.nbMonoValue) }.foregroundStyle(NB.ink)
            }
            ForEach(r.warnings, id: \.self) { Text($0).font(.nbSmall).foregroundStyle(NB.muted) }
            ForEach(r.errors, id: \.self) { Text($0).font(.nbSmall).foregroundStyle(NB.ink).nbInset(NB.pink) }
        }
        .accessibilityIdentifier("import.report")
    }

    private func check() async {
        busy = true; defer { busy = false }
        error = nil
        do {
            let (export, s) = try BLHistoryImport.makeExport(from: legacyContext)
            summary = s
            let body = try BLHistoryImport.requestBody(export: export)
            body_ = body
            guard let api = beanlog.workspace?.api else { throw BLError.sessionEnded("signed_out") }
            report = BLHistoryImport.Report(try await api.validateImport(body))
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func commit() async {
        guard let body = body_, let api = beanlog.workspace?.api else { return }
        busy = true; defer { busy = false }
        do {
            result = BLHistoryImport.Report(try await api.commitImport(body))
            await beanlog.syncNow()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
