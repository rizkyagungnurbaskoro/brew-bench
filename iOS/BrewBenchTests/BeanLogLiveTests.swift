import XCTest
import SwiftData
@testable import BrewBench

/// End-to-end against a real, isolated BeanLog backend (synthetic accounts only), through the
/// loopback fault proxy. Skipped unless the runner provides:
///   TEST_RUNNER_BEANLOG_E2E_PROXY    e.g. http://127.0.0.1:8072  (client traffic, faults)
///   TEST_RUNNER_BEANLOG_E2E_DIRECT   e.g. http://127.0.0.1:8071  ("desktop" actions)
///   TEST_RUNNER_BEANLOG_E2E_EMAIL / _PASSWORD, _EMAIL2 / _PASSWORD2
@MainActor
final class BeanLogLiveTests: XCTestCase {
    private var env: [String: String] { ProcessInfo.processInfo.environment }
    private var proxy: String { env["BEANLOG_E2E_PROXY"] ?? "" }
    private var direct: String { env["BEANLOG_E2E_DIRECT"] ?? "" }
    private var base: URL!
    private let run = String(UUID().uuidString.prefix(6))

    override func setUp() async throws {
        try XCTSkipIf(proxy.isEmpty || direct.isEmpty || env["BEANLOG_E2E_PASSWORD"] == nil, "live BeanLog not configured")
        base = FileManager.default.temporaryDirectory.appendingPathComponent("bl-live-\(UUID().uuidString)")
        try await setOffline(false)
    }

    override func tearDown() async throws {
        if !proxy.isEmpty { try? await setOffline(false) }
        if let base { try? FileManager.default.removeItem(at: base) }
    }

    // MARK: Proxy and desktop helpers

    private func control(_ path: String) async throws -> JSONValue {
        let (d, _) = try await URLSession.shared.data(from: URL(string: proxy + path)!)
        return try JSONDecoder().decode(JSONValue.self, from: d)
    }
    private func setOffline(_ on: Bool) async throws { _ = try await control("/__proxy/offline?on=\(on ? 1 : 0)") }

    /// The "desktop": BeanLog's web API with a cookie session, straight to the server.
    final class Desktop {
        let base: String
        let session = URLSession(configuration: .ephemeral)
        /// Production cookies are `Secure` and URLSession will not send them over loopback
        /// HTTP, so the harness's "desktop" authenticates with a bearer token (same routes).
        private var bearer: String?
        init(base: String) { self.base = base }

        @discardableResult
        func call(_ method: String, _ path: String, _ body: Any? = nil, expect: Int? = nil) async throws -> JSONValue {
            var r = URLRequest(url: URL(string: base + "/api/v1" + path)!)
            r.httpMethod = method
            r.setValue("1", forHTTPHeaderField: "X-BeanLog-CSRF")
            if let bearer { r.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
            if method == "POST" { r.setValue(UUID().uuidString, forHTTPHeaderField: "Idempotency-Key") }
            if let body {
                r.httpBody = try JSONSerialization.data(withJSONObject: body)
                r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            let (d, resp) = try await session.data(for: r)
            let code = (resp as! HTTPURLResponse).statusCode
            if let expect { XCTAssertEqual(code, expect, "\(method) \(path): \(String(decoding: d, as: UTF8.self).prefix(300))") }
            return d.isEmpty ? .null : ((try? JSONDecoder().decode(JSONValue.self, from: d)) ?? .null)
        }
        func login(_ email: String, _ password: String) async throws {
            let r = try await call("POST", "/auth/login", ["email": email, "password": password, "client": "mobile",
                                                           "device_label": "E2E desktop harness"], expect: 200)
            bearer = r["access_token"]?.stringValue
        }
    }

    private func desktop() async throws -> Desktop {
        let d = Desktop(base: direct)
        try await d.login(env["BEANLOG_E2E_EMAIL"] ?? "preview@beanlog.test", env["BEANLOG_E2E_PASSWORD"]!)
        return d
    }

    // MARK: Client helpers (the app's real stack)

    @MainActor
    struct Client {
        let key: WorkspaceKey
        let container: ModelContainer
        let session: BLAuthSession
        let api: BLAPI
        let coordinator: BLSyncCoordinator
        var context: ModelContext { container.mainContext }
        var writer: BLWriter { BLWriter(key: key, context: context) }
    }

    private let credentials = BLMemoryCredentialStore()
    private var clock = Date()

    private func signIn(email: String? = nil, password: String? = nil) async throws -> Client {
        let server = try BLServer.parse(proxy)
        let result = try await BLAuthAPI.login(server: server, email: email ?? env["BEANLOG_E2E_EMAIL"] ?? "preview@beanlog.test",
                                               password: password ?? env["BEANLOG_E2E_PASSWORD"]!, deviceLabel: "E2E simulator",
                                               transport: BLURLSessionTransport())
        let tokens = try BLAuthAPI.tokens(from: result, server: server)
        let key = WorkspaceKey(server: server.origin, accountID: result.account.publicID.lowercased(), workspaceID: result.workspace.publicID.lowercased())
        try credentials.save(tokens, for: key)
        return try open(key)
    }

    /// Opens the on-disk workspace with whatever the credential store holds: also used to
    /// "relaunch" after a simulated termination (all in-memory objects are dropped first).
    private func open(_ key: WorkspaceKey) throws -> Client {
        let container = try WorkspaceDirectory.openContainer(for: key, base: base)
        let tokens = try XCTUnwrap(credentials.load(key))
        let session = BLAuthSession(key: key, server: try BLServer.parse(key.server), tokens: tokens,
                                    transport: BLURLSessionTransport(), credentials: credentials)
        let api = BLAPI(session: session)
        let coordinator = BLSyncCoordinator(key: key, context: container.mainContext, api: api, now: { [unowned self] in self.clock })
        return Client(key: key, container: container, session: session, api: api, coordinator: coordinator)
    }

    private func coffee(named name: String, in c: Client) throws -> BLCoffee {
        try XCTUnwrap(try c.context.fetch(FetchDescriptor<BLCoffee>(predicate: #Predicate { $0.name == name })).first, "coffee \(name) synced")
    }

    private func bag(of coffeeID: String, in c: Client) throws -> BLBag {
        try XCTUnwrap(try c.context.fetch(FetchDescriptor<BLBag>(predicate: #Predicate { $0.coffeeID == coffeeID })).first)
    }

    private func templateDraft(coffee: BLCoffee, bag: BLBag?, doseG: Int, brewedAt: Date = Date(), note: String = "") throws -> ConnectedBrewDraft {
        let engine = RecipeEngine.bundled()
        let model = try XCTUnwrap(engine.build(id: "hoffmann", dose: Double(doseG), roast: .light, strength: .pas, ratio: nil))
        let run = BLTemplates.run(model: model, engineVersion: engine.version, doseG: doseG, roast: .light, strength: .pas, ratioOverride: nil)
        return ConnectedBrewDraft(coffeeID: coffee.id, coffeeName: coffee.name, bagID: bag?.id, bagLabel: nil, recipeKind: "template",
                                  templateID: "hoffmann", recipeName: model.name, recipeVersionID: nil, engineVersion: engine.version,
                                  templateRun: run, method: "pour_over", brewedAt: brewedAt, doseMg: doseG * 1000, ratio: 16.7,
                                  clicks: model.clicks, seconds: Int(model.finish), waterTempC: Int(model.temp), waterMg: Int(model.hot * 1000),
                                  grinderID: nil, grinderName: nil, brewerID: nil, brewerName: nil, rating5: 5, tags: ["Manis"], note: note)
    }

    private func createDesktopCoffee(_ d: Desktop, name: String, bagG: Int) async throws -> (Int, Int) {
        let coffee = try await d.call("POST", "/coffees", ["name": name], expect: 201)
        let coffeeID = try XCTUnwrap(coffee["id"]?.intValue)
        let bag = try await d.call("POST", "/coffees/\(coffeeID)/bags", ["purchased_weight_mg": bagG * 1000, "roast_date": "2026-11-28"], expect: 201)
        return (coffeeID, try XCTUnwrap(bag["bag"]?["id"]?.intValue ?? bag["id"]?.intValue))
    }

    private func consumptionEvents(_ d: Desktop, bag: Int) async throws -> Int {
        let events = try await d.call("GET", "/bags/\(bag)/events?limit=200", expect: 200)
        guard case .array(let items)? = events["items"] ?? events else { return -1 }
        return items.filter { ($0["event_type"]?.stringValue ?? "").contains("consum") || ($0["event_type"]?.stringValue ?? "").contains("brew") }.count
    }

    // MARK: Acceptance: desktop -> mobile -> offline brew -> exactly one deduction -> desktop -> mobile

    func testRoundTripOfflineBrewDeductsExactlyOnce() async throws {
        let d = try await desktop()
        let name = "E2E Kopi \(run)"
        let (desktopCoffee, desktopBag) = try await createDesktopCoffee(d, name: name, bagG: 100)

        // Mobile sign-in and bootstrap: nothing local is uploaded, the server's coffee arrives.
        var c = try await signIn()
        var report = await c.coordinator.sync()
        XCTAssertNil(report.error)
        let kopi = try coffee(named: name, in: c)
        let kopiID = kopi.id
        let theBag = try bag(of: kopiID, in: c)
        XCTAssertEqual(theBag.remainingMg, 100_000)
        XCTAssertEqual(c.coordinator.pendingCount(), 0)

        // Offline brew: saved durably, reported as saved locally, nothing deducted.
        try await setOffline(true)
        let local = try c.writer.recordBrew(try templateDraft(coffee: kopi, bag: theBag, doseG: 18, note: "dari HP"))
        let brewID = local.id, opID = local.opID
        report = await c.coordinator.sync()
        XCTAssertNotNil(report.error, "offline")
        XCTAssertEqual(local.stateValue, .pending)
        XCTAssertEqual(theBag.remainingMg, 100_000, "no local deduction of authoritative stock")

        // "Termination": drop every in-memory object and reopen from disk.
        let key = c.key
        c = try open(key)
        let reopened = try XCTUnwrap(try c.context.fetch(FetchDescriptor<BLLocalBrew>(predicate: #Predicate { $0.id == brewID })).first)
        XCTAssertEqual(reopened.opID, opID, "same op id after relaunch")
        XCTAssertEqual(c.coordinator.pendingCount(), 1)

        // Connectivity back, but the server's answer is lost once.
        try await setOffline(false)
        _ = try await control("/__proxy/drop_ops?n=1")
        clock = clock.addingTimeInterval(3600)
        report = await c.coordinator.sync()
        XCTAssertNotNil(report.error, "answer lost")
        // The pull still runs after a failed push: the feed may already settle the brew
        // (same public id); the operation itself stays queued and is replayed.
        XCTAssertTrue([.pending, .synced].contains(reopened.stateValue))
        let queued = try XCTUnwrap(try c.context.fetch(FetchDescriptor<BLOperation>(predicate: #Predicate { $0.opID == opID })).first)
        XCTAssertEqual(queued.stateValue, .pending, "the lost answer is asked for again with the same op id")
        // Next round: resent with the same op id, server replays, exactly one deduction.
        clock = clock.addingTimeInterval(3600)
        report = await c.coordinator.sync()
        XCTAssertNil(report.error)
        XCTAssertEqual(reopened.stateValue, .synced)
        XCTAssertEqual(queued.stateValue, .applied, "replayed answer for the original op id")
        let stats = try await control("/__proxy/stats")
        XCTAssertGreaterThanOrEqual(stats["dropped"]?.intValue ?? 0, 1)

        let desktopBagNow = try await d.call("GET", "/bags/\(desktopBag)", expect: 200)
        XCTAssertEqual(desktopBagNow["remaining_weight_mg"]?.intValue, 82_000, "exactly one 18 g deduction")
        let brews = try await d.call("GET", "/brews?coffee_id=\(desktopCoffee)&limit=50", expect: 200)
        guard case .array(let items)? = brews["items"] else { return XCTFail("brews") }
        XCTAssertEqual(items.count, 1, "the brew appears once in BeanLog")
        XCTAssertEqual(items.first?["dose_mg"]?.intValue, 18_000)
        XCTAssertEqual(items.first?["deducted_mg"]?.intValue, 18_000)
        XCTAssertEqual(items.first?["review"]?["notes"]?.stringValue, "dari HP")
        print("E2E-EVIDENCE exactly-once: bag remaining 100000 -> \(desktopBagNow["remaining_weight_mg"]?.intValue ?? -1), desktop brews for coffee = \(items.count), consumption-like events = \(try await consumptionEvents(d, bag: desktopBag)), proxy = \(stats)")

        // The feed brings the authoritative brew (template run kept) and the new balance.
        report = await c.coordinator.sync()
        let server = try XCTUnwrap(try c.context.fetch(FetchDescriptor<BLServerBrew>(predicate: #Predicate { $0.id == brewID })).first)
        XCTAssertEqual(server.entityType, "brew")
        XCTAssertEqual(server.templateID, "hoffmann")
        XCTAssertEqual(try bag(of: kopiID, in: c).remainingMg, 82_000)
        let entries = BLJournal.entries(local: try c.context.fetch(FetchDescriptor<BLLocalBrew>()),
                                        server: try c.context.fetch(FetchDescriptor<BLServerBrew>()), coffees: [])
        XCTAssertEqual(entries.filter { $0.id == brewID }.count, 1, "no duplicate history after ack")

        // A later desktop change appears on mobile.
        try await d.call("PATCH", "/coffees/\(desktopCoffee)", ["personal_notes": "diubah di desktop \(run)"], expect: 200)
        report = await c.coordinator.sync()
        XCTAssertNil(report.error)
        XCTAssertEqual(try coffee(named: name, in: c).personalNotes, "diubah di desktop \(run)")
    }

    func testInsufficientStockIsRecordedForReconciliation() async throws {
        let d = try await desktop()
        let name = "E2E Sedikit \(run)"
        let (_, desktopBag) = try await createDesktopCoffee(d, name: name, bagG: 10)
        let c = try await signIn()
        await c.coordinator.sync()
        let kopi = try coffee(named: name, in: c)
        let theBag = try bag(of: kopi.id, in: c)
        let local = try c.writer.recordBrew(try templateDraft(coffee: kopi, bag: theBag, doseG: 18))
        let report = await c.coordinator.sync()
        XCTAssertNil(report.error)
        XCTAssertEqual(local.stateValue, .needsReconciliation)
        let conflict = try XCTUnwrap(local.conflictJSON.flatMap { try? BLJSON.decoder.decode(JSONValue.self, from: $0) })
        XCTAssertEqual(conflict["requested_mg"]?.intValue, 18_000)
        XCTAssertEqual(conflict["available_mg"]?.intValue, 10_000)
        let desktopBagNow = try await d.call("GET", "/bags/\(desktopBag)", expect: 200)
        XCTAssertEqual(desktopBagNow["remaining_weight_mg"]?.intValue, 10_000, "no deduction, never below zero")
        // Pending observation, visible to the desktop resolution workflow; bag options listed.
        let obs = try await d.call("GET", "/brew-observations/\(local.id)", expect: 200)
        XCTAssertEqual(obs["stock_status"]?.stringValue, "pending")
        let options = try await c.api.bagOptions(observationID: local.id)
        XCTAssertTrue(options.contains { $0.id == theBag.id })
        // The phone never picked another bag on its own.
        XCTAssertEqual(local.bagID, theBag.id)
    }

    func testFutureDatedBrewIsRecoverable() async throws {
        let d = try await desktop()
        let name = "E2E Besok \(run)"
        _ = try await createDesktopCoffee(d, name: name, bagG: 100)
        let c = try await signIn()
        await c.coordinator.sync()
        let kopi = try coffee(named: name, in: c)
        let local = try c.writer.recordBrew(try templateDraft(coffee: kopi, bag: nil, doseG: 15, brewedAt: Date().addingTimeInterval(3 * 86400)))
        await c.coordinator.sync()
        XCTAssertEqual(local.stateValue, .rejected)
        XCTAssertEqual(local.outcomeCode, "date_in_future")
        try c.writer.resendWithCurrentTime(local)
        await c.coordinator.sync()
        XCTAssertEqual(local.stateValue, .synced)
    }

    func testReviewConflictPreservesMobileText() async throws {
        let d = try await desktop()
        let name = "E2E Catatan \(run)"
        let (desktopCoffee, _) = try await createDesktopCoffee(d, name: name, bagG: 100)
        let c = try await signIn()
        await c.coordinator.sync()
        let kopi = try coffee(named: name, in: c)
        let local = try c.writer.recordBrew(try templateDraft(coffee: kopi, bag: try bag(of: kopi.id, in: c), doseG: 15, note: "awal"))
        await c.coordinator.sync()
        XCTAssertEqual(local.stateValue, .synced)
        // Desktop edits the note; the phone edits it too, from the old base, before syncing.
        let brews = try await d.call("GET", "/brews?coffee_id=\(desktopCoffee)", expect: 200)
        guard case .array(let items)? = brews["items"], let sid = items.first?["id"]?.intValue else { return XCTFail("brew") }
        try await d.call("PUT", "/brews/\(sid)/review", ["notes": "versi desktop"], expect: 200)
        try c.writer.editReview(local, tags: local.tags, note: "versi HP")
        await c.coordinator.sync()
        XCTAssertTrue(local.hasReviewConflict)
        XCTAssertEqual(local.note, "versi HP", "mobile text kept")
        let after = try await d.call("GET", "/brews/\(sid)", expect: 200)
        XCTAssertEqual(after["review"]?["notes"]?.stringValue, "versi desktop", "desktop text not overwritten")
        // Explicit choice to keep the phone's text.
        try c.writer.resolveReviewConflict(local, keepMine: true)
        await c.coordinator.sync()
        XCTAssertFalse(local.hasReviewConflict)
        let resolved = try await d.call("GET", "/brews/\(sid)", expect: 200)
        XCTAssertEqual(resolved["review"]?["notes"]?.stringValue, "versi HP")
    }

    func testAccountsAndServersAreIsolatedAndRotationIsSerial() async throws {
        try XCTSkipIf(env["BEANLOG_E2E_PASSWORD2"] == nil, "second account not configured")
        // Own synthetic coffee, so the test does not depend on what the account already holds.
        try await desktop().call("POST", "/coffees", ["name": "Isolasi \(run)"], expect: 201)
        let first = try await signIn()
        await first.coordinator.sync()
        try first.writer.recordBrew(try templateDraft(coffee: try XCTUnwrap(try first.context.fetch(FetchDescriptor<BLCoffee>()).first), bag: nil, doseG: 15))
        try await setOffline(true)
        await first.coordinator.sync()
        try await setOffline(false)
        let second = try await signIn(email: env["BEANLOG_E2E_EMAIL2"], password: env["BEANLOG_E2E_PASSWORD2"])
        XCTAssertNotEqual(first.key.directoryName, second.key.directoryName)
        let r = await second.coordinator.sync()
        XCTAssertNil(r.error)
        let firstNames = Set(try first.context.fetch(FetchDescriptor<BLCoffee>()).map(\.name))
        let secondNames = Set(try second.context.fetch(FetchDescriptor<BLCoffee>()).map(\.name))
        XCTAssertTrue(firstNames.isDisjoint(with: secondNames) || secondNames.isEmpty, "no data from the other account")
        XCTAssertEqual(second.coordinator.pendingCount(), 0, "the first account's pending brew stays with it")
        XCTAssertEqual(first.coordinator.pendingCount(), 1)

        // Serial rotation against the real server: many concurrent calls, one refresh.
        let expiring = BLAuthSession(key: first.key, server: try BLServer.parse(first.key.server), tokens: try XCTUnwrap(credentials.load(first.key)),
                                     transport: BLURLSessionTransport(), credentials: credentials, now: { Date().addingTimeInterval(14 * 60 + 50) })
        let api = BLAPI(session: expiring)
        try await withThrowingTaskGroup(of: Void.self) { g in
            for _ in 0..<8 { g.addTask { _ = try await api.meta() } }
            try await g.waitForAll()
        }
        let count = await expiring.refreshCount
        XCTAssertEqual(count, 1)

        // Sign-out ends the server session: the old refresh token is refused afterwards.
        let old = try XCTUnwrap(credentials.load(first.key))
        await expiring.signOut()
        let server = try BLServer.parse(first.key.server)
        let (_, resp) = try await BLURLSessionTransport().send(BLHTTP.request("POST", server.url("/api/v1/auth/refresh"),
                                                               body: try BLJSON.encode(BLRefreshRequest(refreshToken: old.refreshToken)), bearer: nil))
        XCTAssertEqual(resp.statusCode, 401)
    }

    func testUnauthorizedAndOversizedRequestsAreRefused() async throws {
        let c = try await signIn()
        do { _ = try await c.api.commitImport(Data(count: 8 * 1024 * 1024 + 1)); XCTFail("too large") }
        catch BLError.tooLarge {}
        // A token from nowhere: the session ends, nothing else is sent.
        let bogus = BLTokens(accessToken: "blat_bogus", refreshToken: "blrt_bogus", accessExpiresAt: Date().addingTimeInterval(900),
                             refreshExpiresAt: Date().addingTimeInterval(9000), sessionID: "x", server: c.key.server)
        let s = BLAuthSession(key: WorkspaceKey(server: c.key.server, accountID: "x", workspaceID: "y"), server: try BLServer.parse(c.key.server),
                              tokens: bogus, transport: BLURLSessionTransport(), credentials: BLMemoryCredentialStore())
        do { _ = try await BLAPI(session: s).meta(); XCTFail("unauthorized") } catch BLError.sessionEnded {}
        // NUL in user text is removed before queuing; the coffee registers normally.
        await c.coordinator.sync()
        let coffee = try c.writer.registerCoffee(name: "Kopi\u{0}Bersih \(run)", roasterID: nil, newRoasterName: nil, tastingNotes: [], bag: nil)
        // An operation the server cannot store (bypassing the writer) refuses its whole batch
        // at BeanLog; the client resends one by one and only that operation is refused.
        let poisonID = BLWriter.newID()
        let poison = BLOperation(opID: BLWriter.newID(), seq: 0, type: "register_coffee",
                                 payloadJSON: try BLJSON.encode(JSONValue.object(["coffee_id": .string(poisonID), "name": .string("a\u{0}b")])),
                                 owner: c.key.directoryName, entityID: poisonID, dependsOn: [])
        c.context.insert(poison)
        try c.context.save()
        let r = await c.coordinator.sync()
        XCTAssertNil(r.error)
        XCTAssertEqual(poison.stateValue, .rejected)
        let op = try XCTUnwrap(try c.context.fetch(FetchDescriptor<BLOperation>()).first { $0.entityID == coffee.id })
        XCTAssertEqual(op.stateValue, .applied)
        XCTAssertNotNil(try c.context.fetch(FetchDescriptor<BLCoffee>()).first { $0.name == "KopiBersih \(run)" && !$0.isPendingLocal })
    }

    func testSyntheticHistoryImportIsPreviewedAndIdempotent() async throws {
        let c = try await signIn()
        let legacy = try ModelContainer(for: Bean.self, Brew.self, FavoriteRecipe.self, GearItem.self, CatalogCacheEntry.self,
                                        configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let bean = Bean(name: "Bean Sintetis \(run)", short: "BS", roaster: "Roaster Fiktif \(run)", roast: "light")
        legacy.mainContext.insert(bean)
        let brew = Brew(recipeID: "hoffmann", recipeName: "Hoffmann", dose: 15, roast: "light", ratio: 16.7, clicks: 24, seconds: 180,
                        beanID: bean.id, beanName: bean.name, rating: 4, tags: ["Manis"], note: "impor uji")
        legacy.mainContext.insert(brew)
        try legacy.mainContext.save()
        let (export, summary) = try BLHistoryImport.makeExport(from: legacy.mainContext)
        XCTAssertEqual(summary.brews, 1)
        let body = try BLHistoryImport.requestBody(export: export)
        let preview = BLHistoryImport.Report(try await c.api.validateImport(body))
        XCTAssertEqual(preview.status, "validated")
        await c.coordinator.sync()
        XCTAssertNil(try c.context.fetch(FetchDescriptor<BLCoffee>()).first { $0.name == bean.name }, "dry run wrote nothing")
        let done = BLHistoryImport.Report(try await c.api.commitImport(body))
        XCTAssertEqual(done.status, "committed")
        let again = BLHistoryImport.Report(try await c.api.commitImport(body))
        XCTAssertEqual(again.status, "no_changes", "re-import creates nothing new")
        await c.coordinator.sync()
        let imported = try XCTUnwrap(try c.context.fetch(FetchDescriptor<BLCoffee>()).first { $0.name == bean.name })
        XCTAssertEqual(try c.context.fetch(FetchDescriptor<BLBag>()).filter { $0.coffeeID == imported.id }.count, 0, "no artificial bags")
        let bid = brew.id.uuidString.lowercased()
        let obs = try XCTUnwrap(try c.context.fetch(FetchDescriptor<BLServerBrew>(predicate: #Predicate { $0.sourceID == bid })).first,
                                "original UUID kept as import provenance")
        XCTAssertEqual(obs.entityType, "brew_observation")
        XCTAssertEqual(obs.rating5, 4, "1-5 rating preserved, not converted")
        XCTAssertEqual(obs.note, "impor uji")
    }

    // MARK: 410 cursor_expired, orchestrated by the host (two phases around a compaction)

    private var stateDir: URL? { env["BEANLOG_E2E_STATE"].map { URL(fileURLWithPath: $0) } }

    func testPhaseA_cursorThenTombstoneThenOfflineBrew() async throws {
        try XCTSkipIf(env["BEANLOG_E2E_PHASE"] != "A" || stateDir == nil, "orchestrated phase A")
        base = stateDir!
        let d = try await desktop()
        let name = "E2E 410 \(run)"
        let (_, desktopBag) = try await createDesktopCoffee(d, name: name, bagG: 100)
        let c = try await signIn()
        await c.coordinator.sync()
        let kopi = try coffee(named: name, in: c)
        // After the client's cursor: a deletion on the desktop (a tombstone the client never saw).
        let gone = try await d.call("POST", "/coffees", ["name": "E2E Dihapus \(run)"], expect: 201)
        try await d.call("DELETE", "/coffees/\(gone["id"]!.intValue!)", expect: 204)
        try await setOffline(true)
        let local = try c.writer.recordBrew(try templateDraft(coffee: kopi, bag: try bag(of: kopi.id, in: c), doseG: 20))
        await c.coordinator.sync()
        XCTAssertEqual(local.stateValue, .pending)
        let st = try c.coordinator.state()
        let info: [String: Any] = ["server": c.key.server, "account": c.key.accountID, "workspace": c.key.workspaceID,
                                   "brew": local.id, "op": local.opID, "cursor": st.cursor ?? "", "bag": desktopBag, "coffee": name,
                                   "tokens": String(decoding: try JSONEncoder().encode(try XCTUnwrap(credentials.load(c.key))), as: UTF8.self)]
        try JSONSerialization.data(withJSONObject: info).write(to: stateDir!.appendingPathComponent("phaseA.json"))
        base = nil // keep the store for phase B
    }

    func testPhaseB_expiredCursorRebootstrapsAndKeepsPendingBrew() async throws {
        try XCTSkipIf(env["BEANLOG_E2E_PHASE"] != "B" || stateDir == nil, "orchestrated phase B")
        base = stateDir!
        let info = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: stateDir!.appendingPathComponent("phaseA.json"))) as? [String: Any])
        let key = WorkspaceKey(server: info["server"] as! String, accountID: info["account"] as! String, workspaceID: info["workspace"] as! String)
        try credentials.save(try JSONDecoder().decode(BLTokens.self, from: Data((info["tokens"] as! String).utf8)), for: key)
        let c = try open(key)
        let brewID = info["brew"] as! String
        let before = try c.coordinator.state()
        XCTAssertEqual(before.cursor, info["cursor"] as? String)
        let report = await c.coordinator.sync()
        XCTAssertNil(report.error)
        XCTAssertTrue(report.rebootstrapped, "410 cursor_expired -> bootstrap again")
        XCTAssertEqual(try c.coordinator.state().rebootstrapCount, 1)
        let local = try XCTUnwrap(try c.context.fetch(FetchDescriptor<BLLocalBrew>(predicate: #Predicate { $0.id == brewID })).first)
        XCTAssertEqual(local.opID, info["op"] as? String, "original op id kept")
        XCTAssertEqual(local.stateValue, .synced)
        let name = info["coffee"] as! String
        XCTAssertNotNil(try c.context.fetch(FetchDescriptor<BLCoffee>(predicate: #Predicate { $0.name == name })).first)
        XCTAssertTrue(try c.context.fetch(FetchDescriptor<BLCoffee>()).allSatisfy { !$0.name.hasPrefix("E2E Dihapus") }, "deleted coffee absent after rebuild")
        let d = try await desktop()
        let bag = try await d.call("GET", "/bags/\(info["bag"] as! Int)", expect: 200)
        XCTAssertEqual(bag["remaining_weight_mg"]?.intValue, 80_000, "exactly one deduction across the rebuild")
        print("E2E-EVIDENCE 410: cursor \(before.cursor ?? "-") expired, rebootstrapped, brew \(brewID) synced once, bag 100000 -> \(bag["remaining_weight_mg"]?.intValue ?? -1)")
    }

    // MARK: Phase 7E required demonstration (synthetic data only)

    func testRequiredDemonstration250gBagOffline20gBrew() async throws {
        let d = try await desktop()
        let name = "Demo Sintetis \(run)"
        // 1-2. A synthetic 250 g bag registered on BeanLog reaches the phone.
        let (desktopCoffee, desktopBag) = try await createDesktopCoffee(d, name: name, bagG: 250)
        let c = try await signIn()
        let r1 = await c.coordinator.sync()
        XCTAssertNil(r1.error)
        let kopi = try coffee(named: name, in: c)
        let theBag = try bag(of: kopi.id, in: c)
        XCTAssertEqual(theBag.remainingMg, 250_000)
        // 3. A 20 g brew completed offline, with stars, tags and a note.
        try await setOffline(true)
        let local = try c.writer.recordBrew(try templateDraft(coffee: kopi, bag: theBag, doseG: 20, note: "catatan dari HP"))
        let r10 = await c.coordinator.sync()
        XCTAssertNotNil(r10.error)
        XCTAssertEqual(local.stateValue, .pending)
        // 4-5. Back online: remaining stock is exactly 230 g.
        try await setOffline(false)
        clock = clock.addingTimeInterval(3600)
        let r2 = await c.coordinator.sync()
        XCTAssertNil(r2.error)
        XCTAssertEqual(local.stateValue, .synced)
        let bagNow = try await d.call("GET", "/bags/\(desktopBag)", expect: 200)
        XCTAssertEqual(bagNow["remaining_weight_mg"]?.intValue, 230_000)
        // 6. One brew record and one consumption event.
        let brews = try await d.call("GET", "/brews?coffee_id=\(desktopCoffee)&limit=50", expect: 200)
        guard case .array(let items)? = brews["items"], items.count == 1, let sid = items[0]["id"]?.intValue else { return XCTFail("one brew") }
        let events = try await consumptionEvents(d, bag: desktopBag)
        XCTAssertEqual(events, 1)
        // 7. Mobile stars (rating_5, not enjoyment) and notes appear on the desktop.
        let review = try await d.call("GET", "/brews/\(sid)", expect: 200)["review"]
        XCTAssertEqual(review?["rating_5"]?.intValue, 5)
        XCTAssertNil(review?["enjoyment"]?.intValue, "stars are never converted to the 1-10 scale")
        XCTAssertEqual(review?["notes"]?.stringValue, "catatan dari HP")
        XCTAssertEqual(review?["observed_notes"], .array([.string("Manis")]))
        // 8. A note edited on the desktop appears on the phone (nothing queued, so it is adopted).
        try await d.call("PUT", "/brews/\(sid)/review", ["notes": "diubah di desktop", "observed_notes": ["Manis"]], expect: 200)
        let r3 = await c.coordinator.sync()
        XCTAssertNil(r3.error)
        XCTAssertEqual(local.note, "diubah di desktop")
        XCTAssertEqual(local.rating5, 5, "the desktop edit kept the phone's stars")
        let afterEdit = try await d.call("GET", "/brews/\(sid)", expect: 200)["review"]
        XCTAssertEqual(afterEdit?["rating_5"]?.intValue, 5)
        // A phone star change reaches the desktop as its own value.
        try c.writer.setRating(local, stars: 3)
        let r4 = await c.coordinator.sync()
        XCTAssertNil(r4.error)
        let rated = try await d.call("GET", "/brews/\(sid)", expect: 200)["review"]
        XCTAssertEqual(rated?["rating_5"]?.intValue, 3)
        XCTAssertEqual(rated?["notes"]?.stringValue, "diubah di desktop", "a star edit never touches the note")
        print("E2E-EVIDENCE demonstration: bag 250000 -> \(bagNow["remaining_weight_mg"]?.intValue ?? -1), brews = \(items.count), consumption events = \(events), rating_5 5 -> 3, desktop note on phone = \(local.note)")
    }

    // MARK: Restore reconciliation, orchestrated by the host around a real backup and restore

    func testRestoreR1_registerAndSync() async throws {
        try XCTSkipIf(env["BEANLOG_E2E_PHASE"] != "R1" || stateDir == nil, "orchestrated phase R1")
        base = stateDir!
        let d = try await desktop()
        let name = "Pemulihan \(run)"
        let (_, desktopBag) = try await createDesktopCoffee(d, name: name, bagG: 250)
        let c = try await signIn()
        let r5 = await c.coordinator.sync()
        XCTAssertNil(r5.error)
        _ = try coffee(named: name, in: c)
        let info: [String: Any] = ["coffee": name, "bag": desktopBag, "server": c.key.server, "account": c.key.accountID, "workspace": c.key.workspaceID]
        try JSONSerialization.data(withJSONObject: info).write(to: stateDir!.appendingPathComponent("R1.json"))
        base = nil
    }

    func testRestoreR2_brewAfterTheBackup() async throws {
        try XCTSkipIf(env["BEANLOG_E2E_PHASE"] != "R2" || stateDir == nil, "orchestrated phase R2")
        base = stateDir!
        let info = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: stateDir!.appendingPathComponent("R1.json"))) as? [String: Any])
        let c = try await signIn()
        let r6 = await c.coordinator.sync()
        XCTAssertNil(r6.error)
        let name = info["coffee"] as! String
        let kopi = try coffee(named: name, in: c)
        let local = try c.writer.recordBrew(try templateDraft(coffee: kopi, bag: try bag(of: kopi.id, in: c), doseG: 20, note: "setelah cadangan"))
        let r7 = await c.coordinator.sync()
        XCTAssertNil(r7.error)
        XCTAssertEqual(local.stateValue, .synced)
        let d = try await desktop()
        let bagNow = try await d.call("GET", "/bags/\(info["bag"] as! Int)", expect: 200)
        XCTAssertEqual(bagNow["remaining_weight_mg"]?.intValue, 230_000)
        var out = info
        out["brew"] = local.id
        try JSONSerialization.data(withJSONObject: out).write(to: stateDir!.appendingPathComponent("R2.json"))
        base = nil
    }

    func testRestoreR3_afterTheServerWasRestored() async throws {
        try XCTSkipIf(env["BEANLOG_E2E_PHASE"] != "R3" || stateDir == nil, "orchestrated phase R3")
        base = stateDir!
        let info = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: stateDir!.appendingPathComponent("R2.json"))) as? [String: Any])
        let brewID = info["brew"] as! String
        let bagID = info["bag"] as! Int
        let d = try await desktop()
        // The restored server has the older state: the bag is whole again, the brew is gone.
        let restored = try await d.call("GET", "/bags/\(bagID)", expect: 200)
        XCTAssertEqual(restored["remaining_weight_mg"]?.intValue, 250_000, "the backup predates the brew")
        // The restore ended every session; the phone signs in again with the same account.
        let c = try await signIn()
        let report = await c.coordinator.sync()
        XCTAssertNil(report.error)
        XCTAssertTrue(report.rebootstrapped, "410: the server's history was replaced")
        XCTAssertEqual(try c.coordinator.state().lastRebuildReason, "epoch_changed")
        let local = try XCTUnwrap(try c.context.fetch(FetchDescriptor<BLLocalBrew>(predicate: #Predicate { $0.id == brewID })).first)
        XCTAssertTrue(local.missingOnServer, "the brew it had acknowledged is no longer on the server")
        XCTAssertEqual(report.missingFound, 1)
        // Nothing is resent automatically.
        _ = await c.coordinator.sync()
        let untouched = try await d.call("GET", "/bags/\(bagID)", expect: 200)
        XCTAssertEqual(untouched["remaining_weight_mg"]?.intValue, 250_000)
        // The user resends it with its bag: one deduction, one brew, one event; repeated syncs add nothing.
        let options = try c.writer.resendOptions(local)
        XCTAssertTrue(options.withBag)
        try c.writer.resendMissing(local, withoutBag: false)
        let r8 = await c.coordinator.sync()
        XCTAssertNil(r8.error)
        let r9 = await c.coordinator.sync()
        XCTAssertNil(r9.error)
        XCTAssertEqual(local.stateValue, .synced)
        XCTAssertFalse(local.missingOnServer)
        let after = try await d.call("GET", "/bags/\(bagID)", expect: 200)
        XCTAssertEqual(after["remaining_weight_mg"]?.intValue, 230_000)
        let ev11 = try await consumptionEvents(d, bag: bagID)
        XCTAssertEqual(ev11, 1)
        let brews = try await d.call("GET", "/brews?limit=50", expect: 200)
        guard case .array(let items)? = brews["items"] else { return XCTFail("brews") }
        XCTAssertEqual(items.filter { $0["review"]?["notes"]?.stringValue == "setelah cadangan" }.count, 1, "one brew record for the resent brew")
        print("E2E-EVIDENCE restore: backup predates brew, restored bag 250000, flagged missing, resent once by choice, bag now \(after["remaining_weight_mg"]?.intValue ?? -1), events = 1")
    }
}
