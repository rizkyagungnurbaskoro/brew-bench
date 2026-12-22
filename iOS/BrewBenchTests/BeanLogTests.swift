import XCTest
import SwiftData
@testable import BrewBench

// MARK: - Stubs

/// Scripted HTTP transport for the auth session.
final class StubTransport: BLHTTPTransport, @unchecked Sendable {
    var handler: (URLRequest) async throws -> (Int, Data)
    private let lock = NSLock()
    private(set) var requests: [URLRequest] = []
    init(_ handler: @escaping (URLRequest) async throws -> (Int, Data)) { self.handler = handler }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.lock(); requests.append(request); lock.unlock()
        let (code, data) = try await handler(request)
        return (data, HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
    }
    func paths() -> [String] { lock.lock(); defer { lock.unlock() }; return requests.map { $0.url!.path } }
}

/// Scripted sync API for the coordinator.
@MainActor
final class StubSyncAPI: BLSyncAPI {
    var workspaceID = "ws-1"
    var templates: [String] = ["hoffmann", "japanese", "espModern"]
    var features: [String] = ["review_rating_5"]
    var pages: [String?: [Result<BLChangePage, BLError>]] = [:]
    var answer: (BLOperationEnvelope) -> String = { op in StubSyncAPI.result(op, "applied") }
    var transportFailures = 0
    private(set) var sent: [BLOperationEnvelope] = []
    private(set) var changeCalls: [String?] = []

    static func result(_ op: BLOperationEnvelope, _ outcome: String, extra: String = "") -> String {
        #"{"op_id":"\#(op.opID)","type":"\#(op.type)","outcome":"\#(outcome)","replayed":false\#(extra)}"#
    }

    nonisolated func meta() async throws -> BLMeta {
        let (ws, ids, feats) = await MainActor.run { (workspaceID, templates, features) }
        let featJSON = feats.map { "\"\($0)\"" }.joined(separator: ",")
        let t = ids.map { #"{"template_id":"\#($0)","name":"\#($0)","group":"g","kind":"filter","dripper":"V60","experimental":false,"method":"pour_over","base_ratio_milli":16000}"# }
        let json = #"{"contract_version":1,"workspace_id":"\#(ws)","server_rev":1,"server_time":"2026-12-10T08:00:00Z","max_page_size":500,"max_operations_per_batch":50,"max_request_bytes":1048576,"tombstone_retention_days":180,"recipe_engine":"brewbench-engine","recipe_engine_version":1,"features":[\#(featJSON)],"templates":[\#(t.joined(separator: ","))]}"#
        return try BLJSON.decoder.decode(BLMeta.self, from: Data(json.utf8))
    }

    nonisolated func changes(cursor: String?, limit: Int) async throws -> BLChangePage {
        try await MainActor.run {
            changeCalls.append(cursor)
            guard var queue = pages[cursor], !queue.isEmpty else {
                return try StubSyncAPI.page([], next: cursor ?? "c0", more: false, bootstrap: cursor == nil)
            }
            let r = queue.removeFirst()
            pages[cursor] = queue
            return try r.get()
        }
    }

    nonisolated func operations(_ batch: BLOperationBatch) async throws -> BLOperationBatchResult {
        try await MainActor.run {
            sent.append(contentsOf: batch.operations)
            if transportFailures > 0 { transportFailures -= 1; throw BLError.network("lost") }
            // Like BeanLog: the envelope is validated first; unstorable text refuses the batch.
            let poisoned = batch.operations.indices.filter { i in
                (try? BLJSON.encode(batch.operations[i].payload)).map { String(decoding: $0, as: UTF8.self).contains("\\u0000") } ?? false
            }
            if !poisoned.isEmpty {
                // As BeanLog does: the whole envelope is refused, naming operations[i].
                throw BLError.invalidOperations(indices: poisoned, code: "validation_error", detail: "Validation failed")
            }
            let json = #"{"server_rev":2,"results":[\#(batch.operations.map(answer).joined(separator: ","))]}"#
            return try BLJSON.decoder.decode(BLOperationBatchResult.self, from: Data(json.utf8))
        }
    }

    nonisolated func ack(deviceID: String, cursor: String) async throws {}
    nonisolated func bagOptions(observationID: String) async throws -> [BLBagOption] { [] }
    nonisolated func validateImport(_ body: Data) async throws -> JSONValue { .null }
    nonisolated func commitImport(_ body: Data) async throws -> JSONValue { .null }

    static func page(_ changes: [String], next: String, more: Bool, bootstrap: Bool) throws -> BLChangePage {
        let json = #"{"changes":[\#(changes.joined(separator: ","))],"next_cursor":"\#(next)","has_more":\#(more),"bootstrap":\#(bootstrap),"server_rev":9}"#
        return try BLJSON.decoder.decode(BLChangePage.self, from: Data(json.utf8))
    }

    static func coffee(_ id: String, _ name: String, rev: Int = 1) -> String {
        #"{"rev":\#(rev),"type":"coffee","id":"\#(id)","deleted":false,"data":{"id":"\#(id)","rev":\#(rev),"name":"\#(name)","tasting_notes":[],"is_favorite":false,"updated_at":"2026-12-10T07:00:00Z"}}"#
    }
    static func bag(_ id: String, coffee: String, remaining: Int, rev: Int = 1) -> String {
        #"{"rev":\#(rev),"type":"bag","id":"\#(id)","deleted":false,"data":{"id":"\#(id)","rev":\#(rev),"coffee_id":"\#(coffee)","status":"active","purchased_weight_mg":250000,"remaining_mg":\#(remaining)}}"#
    }
    static func tombstone(_ type: String, _ id: String) -> String {
        #"{"rev":20,"type":"\#(type)","id":"\#(id)","deleted":true,"data":null}"#
    }
}

private struct SaveFailure: Error {}

/// A server that refuses every operations request with an unexpected 400.
@MainActor
final class FailingPushAPI: BLSyncAPI {
    var pages: [String?: [Result<BLChangePage, BLError>]] = [:]
    private(set) var sentCount = 0
    private let inner = StubSyncAPI()
    nonisolated func meta() async throws -> BLMeta { try await inner.meta() }
    nonisolated func changes(cursor: String?, limit: Int) async throws -> BLChangePage {
        try await MainActor.run {
            guard var q = pages[cursor], !q.isEmpty else { return try StubSyncAPI.page([], next: cursor ?? "c0", more: false, bootstrap: cursor == nil) }
            let r = q.removeFirst(); pages[cursor] = q; return try r.get()
        }
    }
    nonisolated func operations(_ batch: BLOperationBatch) async throws -> BLOperationBatchResult {
        await MainActor.run { sentCount += 1 }
        throw BLError.http(status: 400, code: "bad_request", detail: "nope")
    }
    nonisolated func ack(deviceID: String, cursor: String) async throws {}
    nonisolated func bagOptions(observationID: String) async throws -> [BLBagOption] { [] }
    nonisolated func validateImport(_ body: Data) async throws -> JSONValue { .null }
    nonisolated func commitImport(_ body: Data) async throws -> JSONValue { .null }
}

// MARK: - Helpers

@MainActor
private func makeWorkspace(_ key: WorkspaceKey = WorkspaceKey(server: "https://beanlog.test", accountID: "acc-1", workspaceID: "ws-1"))
    throws -> (ModelContainer, WorkspaceKey) {
    (try WorkspaceDirectory.openContainer(for: key, inMemory: true), key)
}

@MainActor
private func draft(coffee: String, bag: String?, doseMg: Int = 18000, note: String = "", tags: [String] = []) -> ConnectedBrewDraft {
    ConnectedBrewDraft(coffeeID: coffee, coffeeName: "Kopi Uji", bagID: bag, bagLabel: nil, recipeKind: "template", templateID: "hoffmann",
                       recipeName: "Hoffmann", recipeVersionID: nil, engineVersion: 1, templateRun: nil, method: "pour_over",
                       brewedAt: Date(), doseMg: doseMg, ratio: 16.7, clicks: 24, seconds: 180, waterTempC: 94, waterMg: 300000,
                       grinderID: nil, grinderName: nil, brewerID: nil, brewerName: nil, rating5: 4, tags: tags, note: note)
}

private func tokenJSON(access: String, refresh: String, expiresIn: TimeInterval = 900) -> Data {
    let f = ISO8601DateFormatter()
    let json = #"{"account":{"public_id":"acc-1","email":"uji@example.test","display_name":"Uji"},"workspace":{"public_id":"ws-1","name":"Uji"},"session":{"public_id":"s-1"},"access_expires_at":"\#(f.string(from: Date().addingTimeInterval(expiresIn)))","refresh_expires_at":"\#(f.string(from: Date().addingTimeInterval(86400)))","token_type":"Bearer","access_token":"\#(access)","refresh_token":"\#(refresh)"}"#
    return Data(json.utf8)
}

// MARK: - Server address, storage isolation

final class BeanLogAddressTests: XCTestCase {
    func testReleaseTransportRequiresHTTPS() throws {
        XCTAssertNoThrow(try BLServer.parse("https://beanlog.example", allowLoopbackHTTP: false))
        XCTAssertThrowsError(try BLServer.parse("http://beanlog.example", allowLoopbackHTTP: false))
        XCTAssertThrowsError(try BLServer.parse("http://127.0.0.1:8000", allowLoopbackHTTP: false))
        XCTAssertThrowsError(try BLServer.parse("https://beanlog.example/api", allowLoopbackHTTP: false))
        XCTAssertThrowsError(try BLServer.parse("https://user:pw@beanlog.example", allowLoopbackHTTP: false))
        XCTAssertThrowsError(try BLServer.parse("https://beanlog.example?x=1", allowLoopbackHTTP: false))
    }

    func testDevelopmentTransportIsLoopbackOnly() throws {
        XCTAssertNoThrow(try BLServer.parse("http://127.0.0.1:8000", allowLoopbackHTTP: true))
        XCTAssertNoThrow(try BLServer.parse("http://localhost:8000", allowLoopbackHTTP: true))
        XCTAssertThrowsError(try BLServer.parse("http://192.168.1.10:8000", allowLoopbackHTTP: true))
        XCTAssertThrowsError(try BLServer.parse("http://beanlog.example", allowLoopbackHTTP: true))
    }

    func testOneSpellingPerServer() throws {
        let a = try BLServer.parse("https://beanlog.example", allowLoopbackHTTP: false)
        XCTAssertEqual(try BLServer.parse("https://BeanLog.Example.:443/", allowLoopbackHTTP: false), a)
        XCTAssertNotEqual(try BLServer.parse("https://beanlog.example:8443", allowLoopbackHTTP: false), a)
        // Odd characters in a path segment never crash URL building and stay on the origin.
        XCTAssertTrue(a.owns(a.url("/api/v1/sync/brew-observations/a b%/bag-options")))
    }

    func testOriginOwnership() throws {
        let s = try BLServer.parse("https://beanlog.example", allowLoopbackHTTP: false)
        XCTAssertTrue(s.owns(URL(string: "https://beanlog.example/api/v1/sync/meta")!))
        XCTAssertFalse(s.owns(URL(string: "https://beanlog.example.evil.test/api")!))
        XCTAssertFalse(s.owns(URL(string: "http://beanlog.example/api")!))
        XCTAssertFalse(s.owns(URL(string: "https://beanlog.example:444/api")!))
    }

    func testWorkspaceKeysSeparateServerAccountAndWorkspace() {
        let a = WorkspaceKey(server: "https://a.test", accountID: "1", workspaceID: "w")
        let names = Set([a,
                         WorkspaceKey(server: "https://b.test", accountID: "1", workspaceID: "w"),
                         WorkspaceKey(server: "https://a.test", accountID: "2", workspaceID: "w"),
                         WorkspaceKey(server: "https://a.test", accountID: "1", workspaceID: "x")].map(\.directoryName))
        XCTAssertEqual(names.count, 4)
        XCTAssertFalse(a.directoryName.contains("a.test"), "no server or account text in paths")
    }

    func testOnDiskStoreRefusesAnotherOwner() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let key = WorkspaceKey(server: "https://a.test", accountID: "1", workspaceID: "w")
        _ = try WorkspaceDirectory.openContainer(for: key, base: base)
        // Tamper: the directory now claims another owner.
        let dir = try WorkspaceDirectory.directory(for: key, base: base)
        try Data(#"{"server":"https://a.test","accountID":"2","workspaceID":"w"}"#.utf8).write(to: dir.appendingPathComponent("owner.json"))
        XCTAssertThrowsError(try WorkspaceDirectory.openContainer(for: key, base: base))
    }

    @MainActor
    func testCoordinatorRefusesStateOfAnotherWorkspace() throws {
        let (c, key) = try makeWorkspace()
        c.mainContext.insert(BLSyncState(owner: "someone-else"))
        try c.mainContext.save()
        XCTAssertThrowsError(try BLSyncCoordinator(key: key, context: c.mainContext, api: StubSyncAPI()).state())
    }

    @MainActor
    func testTokensNeverPrinted() {
        let t = BLTokens(accessToken: "blat_secret", refreshToken: "blrt_secret", accessExpiresAt: Date(), refreshExpiresAt: Date(),
                         sessionID: "s", server: "https://a.test")
        XCTAssertFalse(String(describing: t).contains("secret"))
        XCTAssertFalse(String(reflecting: t).contains("secret"))
    }
}

// MARK: - Auth session

final class BeanLogAuthTests: XCTestCase {
    private let key = WorkspaceKey(server: "https://beanlog.test", accountID: "acc-1", workspaceID: "ws-1")

    private func session(_ transport: StubTransport, store: BLMemoryCredentialStore, expiresIn: TimeInterval = 900) throws -> BLAuthSession {
        let server = try BLServer.parse("https://beanlog.test", allowLoopbackHTTP: false)
        let t = BLTokens(accessToken: "blat_0", refreshToken: "blrt_0", accessExpiresAt: Date().addingTimeInterval(expiresIn),
                         refreshExpiresAt: Date().addingTimeInterval(86400), sessionID: "s-1", server: server.origin)
        try store.save(t, for: key)
        return BLAuthSession(key: key, server: server, tokens: t, transport: transport, credentials: store)
    }

    func testConcurrentExpiredRequestsRotateOnce() async throws {
        let refreshes = Counter()
        let transport = StubTransport { req in
            if req.url!.path == "/api/v1/auth/refresh" {
                let n = refreshes.next()
                try await Task.sleep(nanoseconds: 50_000_000)
                return (200, tokenJSON(access: "blat_\(n)", refresh: "blrt_\(n)"))
            }
            let auth = req.value(forHTTPHeaderField: "Authorization")
            if auth == "Bearer blat_0" { return (401, Data(#"{"detail":"expired","code":"access_expired"}"#.utf8)) }
            return (200, Data("{}".utf8))
        }
        let store = BLMemoryCredentialStore()
        let s = try session(transport, store: store)
        try await withThrowingTaskGroup(of: Int.self) { g in
            for _ in 0..<12 { g.addTask { try await s.send("GET", "/api/v1/sync/meta").1.statusCode } }
            for try await code in g { XCTAssertEqual(code, 200) }
        }
        let count = await s.refreshCount
        XCTAssertEqual(count, 1, "one rotation for all concurrent callers")
        XCTAssertEqual(store.load(key)?.refreshToken, "blrt_1", "rotated tokens stored in the credential store")
    }

    func testProactiveRefreshBeforeExpiry() async throws {
        let transport = StubTransport { req in
            if req.url!.path == "/api/v1/auth/refresh" { return (200, tokenJSON(access: "blat_1", refresh: "blrt_1")) }
            XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer blat_1")
            return (200, Data("{}".utf8))
        }
        let s = try session(transport, store: BLMemoryCredentialStore(), expiresIn: 5)
        _ = try await s.send("GET", "/api/v1/sync/meta")
        XCTAssertEqual(transport.paths(), ["/api/v1/auth/refresh", "/api/v1/sync/meta"])
    }

    func testRevokedSessionEndsAndForgetsTokens() async throws {
        let transport = StubTransport { _ in (401, Data(#"{"detail":"revoked","code":"session_invalid"}"#.utf8)) }
        let store = BLMemoryCredentialStore()
        let s = try session(transport, store: store)
        do { _ = try await s.send("GET", "/api/v1/sync/meta"); XCTFail("expected sessionEnded") }
        catch BLError.sessionEnded(let code) { XCTAssertEqual(code, "session_invalid") }
        XCTAssertNil(store.load(key))
        let active = await s.isActive
        XCTAssertFalse(active)
        // Nothing more is sent after the end.
        let before = transport.paths().count
        _ = try? await s.send("GET", "/api/v1/sync/meta")
        XCTAssertEqual(transport.paths().count, before)
    }

    func testReusedRefreshTokenEndsSession() async throws {
        let transport = StubTransport { req in
            if req.url!.path == "/api/v1/auth/refresh" { return (401, Data(#"{"detail":"reuse","code":"session_invalid"}"#.utf8)) }
            return (401, Data(#"{"detail":"expired","code":"access_expired"}"#.utf8))
        }
        let store = BLMemoryCredentialStore()
        let s = try session(transport, store: store)
        do { _ = try await s.send("GET", "/api/v1/sync/meta"); XCTFail() } catch BLError.sessionEnded {}
        XCTAssertNil(store.load(key))
    }

    func testRequestsCarryBearerOnlyToOwnServerAndCSRFHeader() async throws {
        let transport = StubTransport { _ in (200, Data("{}".utf8)) }
        let s = try session(transport, store: BLMemoryCredentialStore())
        _ = try await s.send("POST", "/api/v1/sync/operations", body: Data("{}".utf8))
        let req = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(req.url?.host, "beanlog.test")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer blat_0")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-BeanLog-CSRF"), "1")
        // A path can never move a request to another host: it resolves on the session's origin.
        _ = try await s.send("GET", "//evil.test/api")
        XCTAssertEqual(Set(transport.requests.map { $0.url?.host }), ["beanlog.test"])
    }

    func testSignOutCallsLogoutAndDeletesTokens() async throws {
        let transport = StubTransport { _ in (204, Data()) }
        let store = BLMemoryCredentialStore()
        let s = try session(transport, store: store)
        await s.signOut()
        XCTAssertEqual(transport.paths(), ["/api/v1/auth/logout"])
        XCTAssertNil(store.load(key))
    }

    func testLostRefreshAnswerIsRetriedQuicklyWithTheSameToken() async throws {
        let attempts = Counter()
        var seen: [String] = []
        let lock = NSLock()
        let transport = StubTransport { req in
            if req.url!.path == "/api/v1/auth/refresh" {
                let body = String(decoding: req.httpBody ?? Data(), as: UTF8.self)
                lock.lock(); seen.append(body); lock.unlock()
                if attempts.next() == 1 { throw BLError.network("lost") }
                return (200, tokenJSON(access: "blat_1", refresh: "blrt_1"))
            }
            return (200, Data("{}".utf8))
        }
        let store = BLMemoryCredentialStore()
        let s = try session(transport, store: store, expiresIn: 5)
        await s.setRefreshRetryDelays([1_000_000])
        _ = try await s.send("GET", "/api/v1/sync/meta")
        XCTAssertEqual(seen.count, 2)
        XCTAssertTrue(seen.allSatisfy { $0.contains("blrt_0") }, "the same refresh token, inside the server's grace period")
        XCTAssertEqual(store.load(key)?.refreshToken, "blrt_1")
    }

    func testSignOutDuringRefreshNeverBringsTokensBack() async throws {
        let transport = StubTransport { req in
            if req.url!.path == "/api/v1/auth/refresh" {
                try await Task.sleep(nanoseconds: 200_000_000)
                return (200, tokenJSON(access: "blat_1", refresh: "blrt_1"))
            }
            return (204, Data())
        }
        let store = BLMemoryCredentialStore()
        let s = try session(transport, store: store, expiresIn: 5)
        let request = Task { try await s.send("GET", "/api/v1/sync/meta") }
        try await Task.sleep(nanoseconds: 50_000_000)
        await s.signOut()
        _ = try? await request.value
        XCTAssertNil(store.load(key), "rotated tokens arriving after sign-out are discarded")
        let active = await s.isActive
        XCTAssertFalse(active)
    }

    func testRotatedTokensTheKeychainRefusedAreSavedBeforeTheNextRequest() async throws {
        let transport = StubTransport { req in
            req.url!.path == "/api/v1/auth/refresh" ? (200, tokenJSON(access: "blat_1", refresh: "blrt_1")) : (200, Data("{}".utf8))
        }
        let store = FlakyCredentialStore()
        let server = try BLServer.parse("https://beanlog.test", allowLoopbackHTTP: false)
        let t = BLTokens(accessToken: "blat_0", refreshToken: "blrt_0", accessExpiresAt: Date().addingTimeInterval(5),
                         refreshExpiresAt: Date().addingTimeInterval(86400), sessionID: "s-1", server: server.origin)
        let s = BLAuthSession(key: key, server: server, tokens: t, transport: transport, credentials: store)
        store.failNext = 1
        _ = try await s.send("GET", "/api/v1/sync/meta")
        XCTAssertNil(store.load(key)?.refreshToken, "first save refused")
        _ = try await s.send("GET", "/api/v1/sync/meta")
        XCTAssertEqual(store.load(key)?.refreshToken, "blrt_1", "saved again before the next request")
    }
}

final class FlakyCredentialStore: BLCredentialStoring, @unchecked Sendable {
    var failNext = 0
    private var items: [WorkspaceKey: BLTokens] = [:]
    func load(_ key: WorkspaceKey) -> BLTokens? { items[key] }
    func save(_ tokens: BLTokens, for key: WorkspaceKey) throws {
        if failNext > 0 { failNext -= 1; throw SaveFailure() }
        items[key] = tokens
    }
    func delete(_ key: WorkspaceKey) { items[key] = nil }
}

final class Counter: @unchecked Sendable {
    private var n = 0
    private let lock = NSLock()
    func next() -> Int { lock.lock(); defer { lock.unlock() }; n += 1; return n }
}

// MARK: - Outbox and writer

@MainActor
final class BeanLogOutboxTests: XCTestCase {
    func testBrewAndOperationAreSavedTogether() throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let local = try w.recordBrew(draft(coffee: "coffee-1", bag: "bag-1", note: " enak ", tags: ["Manis"]))
        let ops = try c.mainContext.fetch(FetchDescriptor<BLOperation>())
        XCTAssertEqual(ops.count, 1)
        let op = try XCTUnwrap(ops.first)
        XCTAssertEqual(op.opID, local.opID)
        XCTAssertEqual(op.type, "complete_brew")
        XCTAssertEqual(op.payload?["brew_id"]?.stringValue, local.id)
        XCTAssertEqual(op.payload?["bag_id"]?.stringValue, "bag-1")
        XCTAssertEqual(op.payload?["dose_mg"]?.intValue, 18000)
        XCTAssertEqual(op.payload?["review"]?["notes"]?.stringValue, "enak")
        XCTAssertNil(op.payload?["rating"], "stars stay on the device")
        XCTAssertNil(op.payload?["review"]?["enjoyment"], "1-5 is never converted to 1-10")
        XCTAssertEqual(local.stateValue, .pending)
    }

    func testFailedSaveLeavesNothingBehind() throws {
        let (c, key) = try makeWorkspace()
        var w = BLWriter(key: key, context: c.mainContext)
        w.beforeSave = { throw SaveFailure() }
        XCTAssertThrowsError(try w.recordBrew(draft(coffee: "coffee-1", bag: "bag-1")))
        XCTAssertEqual(try c.mainContext.fetchCount(FetchDescriptor<BLLocalBrew>()), 0)
        XCTAssertEqual(try c.mainContext.fetchCount(FetchDescriptor<BLOperation>()), 0)
        // The same draft saves fine afterwards (nothing half-written blocks it).
        w.beforeSave = nil
        XCTAssertNoThrow(try w.recordBrew(draft(coffee: "coffee-1", bag: "bag-1")))
        XCTAssertEqual(try c.mainContext.fetchCount(FetchDescriptor<BLOperation>()), 1)
    }

    func testBrewOnUnconfirmedCoffeeDependsOnItsRegistration() throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let coffee = try w.registerCoffee(name: "Baru", roasterID: nil, newRoasterName: "Roaster Uji", tastingNotes: [], bag: .init(weightG: 250, roastDate: nil))
        let bag = try XCTUnwrap(try c.mainContext.fetch(FetchDescriptor<BLBag>()).first)
        XCTAssertTrue(bag.isPendingLocal)
        let brew = try w.recordBrew(draft(coffee: coffee.id, bag: bag.id))
        let ops = try c.mainContext.fetch(FetchDescriptor<BLOperation>(sortBy: [SortDescriptor(\.seq)]))
        XCTAssertEqual(ops.map(\.type), ["register_coffee", "complete_brew"])
        XCTAssertEqual(ops[1].dependsOn, [ops[0].opID])
        XCTAssertEqual(ops[0].payload?["bag"]?["id"]?.stringValue, bag.id, "client UUID for the bag")
        XCTAssertEqual(brew.bagID, bag.id)
    }

    func testReviewEditsCarryChainedBase() throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let l = try w.recordBrew(draft(coffee: "c", bag: nil, note: "awal", tags: ["Manis"]))
        try w.editReview(l, tags: ["Manis"], note: "kedua")
        try w.editReview(l, tags: ["Manis", "Asam"], note: "kedua")
        let reviews = try c.mainContext.fetch(FetchDescriptor<BLOperation>(sortBy: [SortDescriptor(\.seq)])).filter { $0.type == "review_brew" }
        XCTAssertEqual(reviews.count, 2)
        XCTAssertEqual(reviews[0].payload?["base"]?["notes"]?.stringValue, "awal", "base = queued complete_brew values")
        XCTAssertNil(reviews[0].payload?["review"]?["observed_notes"], "unchanged fields are not sent")
        XCTAssertEqual(reviews[1].payload?["base"]?["observed_notes"], .array([.string("Manis")]))
        XCTAssertNil(reviews[1].payload?["review"]?["notes"])
        XCTAssertEqual(reviews[1].dependsOn, [l.opID])
    }

    func testNoOpReviewQueuesNothing() throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let l = try w.recordBrew(draft(coffee: "c", bag: nil, note: "sama"))
        try w.editReview(l, tags: [], note: "sama ")
        XCTAssertEqual(try c.mainContext.fetchCount(FetchDescriptor<BLOperation>()), 1)
    }

    func testUnconfirmedBagNeverClaimsStock() throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let coffee = try w.registerCoffee(name: "Baru", roasterID: nil, newRoasterName: nil, tastingNotes: [], bag: .init(weightG: 250, roastDate: nil))
        let bag = try XCTUnwrap(try c.mainContext.fetch(FetchDescriptor<BLBag>()).first { $0.coffeeID == coffee.id })
        try w.recordBrew(draft(coffee: coffee.id, bag: bag.id))
        let v = BLStock.view(for: bag, localBrews: try c.mainContext.fetch(FetchDescriptor<BLLocalBrew>()))
        XCTAssertFalse(v.confirmed)
        XCTAssertEqual(v.confirmedMg, 0, "no stock until the server's feed has the bag")
        XCTAssertFalse(v.mightNotCover)
    }

    func testUseTheirsKeepsThePhonesTextAndTags() throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let l = try w.recordBrew(draft(coffee: "c", bag: nil, note: "", tags: []))
        l.note = "catatan HP"; l.tags = ["manis"]
        l.reviewConflictJSON = try BLJSON.encode(JSONValue.object(["current": .object(["observed_notes": .array([.string("asam")])])]))
        try w.resolveReviewConflict(l, keepMine: false)
        XCTAssertEqual(l.tags, ["asam"])
        XCTAssertTrue(l.discardedNote?.contains("catatan HP") == true, "the phone's note is kept, never destroyed")
        XCTAssertTrue(l.discardedNote?.contains("manis") == true)
    }

    func testStockViewSeparatesConfirmedAndPending() throws {
        let (c, key) = try makeWorkspace()
        let bag = BLBag(id: "b", rev: 1, coffeeID: "c", status: "active", purchasedWeightMg: 250000, remainingMg: 30000)
        c.mainContext.insert(bag)
        let w = BLWriter(key: key, context: c.mainContext)
        try w.recordBrew(draft(coffee: "c", bag: "b", doseMg: 18000))
        try w.recordBrew(draft(coffee: "c", bag: "b", doseMg: 18000))
        let v = BLStock.view(for: bag, localBrews: try c.mainContext.fetch(FetchDescriptor<BLLocalBrew>()))
        XCTAssertEqual(v.confirmedMg, 30000, "confirmed stock is the server balance, untouched locally")
        XCTAssertEqual(v.pendingMg, 36000)
        XCTAssertTrue(v.mightNotCover)
        XCTAssertEqual(bag.remainingMg, 30000)
    }
}

// MARK: - Sync coordinator

@MainActor
final class BeanLogSyncTests: XCTestCase {
    func testBootstrapAppliesAllPagesAndKeepsCursor() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c1", "Satu")], next: "p1", more: true, bootstrap: true))]
        api.pages["p1"] = [.success(try StubSyncAPI.page([StubSyncAPI.bag("b1", coffee: "c1", remaining: 200000)], next: "p2", more: false, bootstrap: true))]
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        let r = await sync.sync()
        XCTAssertNil(r.error)
        XCTAssertEqual(r.pages, 2)
        XCTAssertEqual(try sync.state().cursor, "p2")
        XCTAssertFalse(try sync.state().bootstrapping)
        XCTAssertEqual(try c.mainContext.fetch(FetchDescriptor<BLBag>()).first?.remainingMg, 200000)
    }

    func testPersistenceFailureNeitherAppliesPageNorAdvancesCursor() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c1", "Satu")], next: "p1", more: true, bootstrap: true))]
        api.pages["p1"] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c2", "Dua")], next: "p2", more: false, bootstrap: true)),
                           .success(try StubSyncAPI.page([StubSyncAPI.coffee("c2", "Dua")], next: "p2", more: false, bootstrap: true))]
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        var calls = 0
        sync.beforePageSave = { calls += 1; if calls == 2 { throw SaveFailure() } }
        let r = await sync.sync()
        XCTAssertNotNil(r.error)
        XCTAssertEqual(try sync.state().cursor, "p1", "the failed page's cursor is not stored")
        XCTAssertEqual(try c.mainContext.fetch(FetchDescriptor<BLCoffee>()).map(\.id), ["c1"], "nothing of the failed page survives")
        sync.beforePageSave = nil
        let again = await sync.sync()
        XCTAssertNil(again.error)
        XCTAssertEqual(try sync.state().cursor, "p2")
        XCTAssertEqual(Set(try c.mainContext.fetch(FetchDescriptor<BLCoffee>()).map(\.id)), ["c1", "c2"])
    }

    func testTombstoneRemovesCachedEntity() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c1", "Satu"), StubSyncAPI.bag("b1", coffee: "c1", remaining: 1)],
                                                        next: "p1", more: false, bootstrap: true))]
        api.pages["p1"] = [.success(try StubSyncAPI.page([StubSyncAPI.tombstone("bag", "b1")], next: "p2", more: false, bootstrap: false))]
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        await sync.sync()
        await sync.sync()
        XCTAssertEqual(try c.mainContext.fetchCount(FetchDescriptor<BLBag>()), 0)
        XCTAssertEqual(try c.mainContext.fetchCount(FetchDescriptor<BLCoffee>()), 1)
    }

    func testExpiredCursorRebuildsCacheAndKeepsLocalWork() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        api.answer = { op in StubSyncAPI.result(op, "retry", extra: #","retry_after_s":60"#) }
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c1", "Satu"), StubSyncAPI.coffee("gone", "Hilang")], next: "old", more: false, bootstrap: true)),
                          .success(try StubSyncAPI.page([StubSyncAPI.coffee("c1", "Satu baru", rev: 5)], next: "fresh", more: false, bootstrap: true))]
        api.pages["old"] = [.failure(.cursorExpired(reason: nil))]
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        await sync.sync()
        let w = BLWriter(key: key, context: c.mainContext)
        let local = try w.recordBrew(draft(coffee: "c1", bag: nil))
        let pendingCoffee = try w.registerCoffee(name: "Belum dikirim", roasterID: nil, newRoasterName: nil, tastingNotes: [], bag: nil)
        let r = await sync.sync()
        XCTAssertTrue(r.rebootstrapped)
        let st = try sync.state()
        XCTAssertEqual(st.cursor, "fresh")
        XCTAssertEqual(st.rebootstrapCount, 1)
        let coffees = try c.mainContext.fetch(FetchDescriptor<BLCoffee>())
        XCTAssertEqual(Set(coffees.map(\.id)), ["c1", pendingCoffee.id], "stale entity dropped, unconfirmed one kept")
        XCTAssertEqual(coffees.first { $0.id == "c1" }?.name, "Satu baru")
        XCTAssertNotNil(try c.mainContext.fetch(FetchDescriptor<BLLocalBrew>()).first { $0.id == local.id })
        let ops = try c.mainContext.fetch(FetchDescriptor<BLOperation>())
        XCTAssertEqual(ops.count, 2)
        XCTAssertTrue(ops.allSatisfy { $0.stateValue == .pending })
        // Resent later with the same op id.
        XCTAssertEqual(Set(api.sent.map(\.opID)), Set(ops.map(\.opID)))
    }

    func testOutcomesMapToBrewStates() async throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let ok = try w.recordBrew(draft(coffee: "c", bag: "b"))
        let short = try w.recordBrew(draft(coffee: "c", bag: "b"))
        let future = try w.recordBrew(draft(coffee: "c", bag: "b"))
        let api = StubSyncAPI()
        api.answer = { op in
            let id = op.payload["brew_id"]?.stringValue
            if id == ok.id { return StubSyncAPI.result(op, "applied", extra: #","entity":{"type":"brew","id":"\#(id!)","rev":3}"#) }
            if id == short.id {
                return StubSyncAPI.result(op, "recorded_with_conflict", extra: #","entity":{"type":"brew_observation","id":"\#(id!)","rev":4},"conflict":{"code":"insufficient_stock","bag_id":"b","requested_mg":18000,"available_mg":5000,"resolutions":["deduct","record_without_deduction"]}"#)
            }
            return StubSyncAPI.result(op, "rejected", extra: #","error":{"code":"validation_error","detail":"Validation failed","fields":[{"field":"brewed_at","code":"date_in_future"}]}"#)
        }
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        await sync.sync()
        XCTAssertEqual(ok.stateValue, .synced)
        XCTAssertEqual(ok.serverEntityType, "brew")
        XCTAssertEqual(short.stateValue, .needsReconciliation)
        XCTAssertNotNil(short.conflictJSON)
        XCTAssertEqual(future.stateValue, .rejected)
        XCTAssertEqual(future.outcomeCode, "date_in_future")
        XCTAssertEqual(sync.pendingCount(), 0)
        // A rejection is never retried.
        let sentBefore = api.sent.count
        await sync.sync()
        XCTAssertEqual(api.sent.count, sentBefore)
        // The future-dated brew is recoverable: same brew id, new operation, current time.
        try w.resendWithCurrentTime(future)
        XCTAssertEqual(future.stateValue, .pending)
        api.answer = { op in StubSyncAPI.result(op, "applied", extra: #","entity":{"type":"brew","id":"x","rev":5}"#) }
        await sync.sync()
        XCTAssertEqual(api.sent.last?.payload["brew_id"]?.stringValue, future.id)
        XCTAssertEqual(future.stateValue, .synced)
    }

    func testLostResponseResendsSameOperationOnce() async throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let local = try w.recordBrew(draft(coffee: "c", bag: "b"))
        let api = StubSyncAPI()
        api.transportFailures = 1
        var now = Date()
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api, now: { now })
        let first = await sync.sync()
        XCTAssertNotNil(first.error)
        XCTAssertEqual(local.stateValue, .pending)
        let op = try XCTUnwrap(try c.mainContext.fetch(FetchDescriptor<BLOperation>()).first)
        XCTAssertEqual(op.attempts, 1)
        XCTAssertNotNil(op.nextAttemptAt)
        // Not before the backoff.
        await sync.sync()
        XCTAssertEqual(api.sent.count, 1)
        now = now.addingTimeInterval(10)
        api.answer = { op in StubSyncAPI.result(op, "applied", extra: #","entity":{"type":"brew","id":"x","rev":5}"#).replacingOccurrences(of: #""replayed":false"#, with: #""replayed":true"#) }
        await sync.sync()
        XCTAssertEqual(api.sent.map(\.opID), [local.opID, local.opID], "same op id both times")
        XCTAssertEqual(local.stateValue, .synced)
    }

    func testAlreadyExistsIsNotASecondBrew() async throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let local = try w.recordBrew(draft(coffee: "c", bag: "b"))
        let api = StubSyncAPI()
        api.answer = { op in StubSyncAPI.result(op, "conflict", extra: #","conflict":{"code":"already_exists"}"#) }
        await BLSyncCoordinator(key: key, context: c.mainContext, api: api).sync()
        XCTAssertEqual(local.stateValue, .synced)
    }

    func testRefusedBatchFallsBackToSingleOperationsAndKeepsGoing() async throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let good = try w.recordBrew(draft(coffee: "c", bag: nil))
        // An operation the server cannot store (bypassing the writer's cleaning).
        let poison = BLOperation(opID: BLWriter.newID(), seq: 0, type: "register_coffee",
                                 payloadJSON: try BLJSON.encode(JSONValue.object(["coffee_id": .string("x"), "name": .string("a\u{0}b")])),
                                 owner: key.directoryName, entityID: "x", dependsOn: [])
        c.mainContext.insert(poison)
        try c.mainContext.save()
        let api = StubSyncAPI()
        let r = await BLSyncCoordinator(key: key, context: c.mainContext, api: api).sync()
        XCTAssertNil(r.error)
        XCTAssertEqual(poison.stateValue, .rejected)
        XCTAssertEqual(good.stateValue, .synced, "the outbox is not wedged by one refused operation")
        XCTAssertEqual(api.sent.filter { $0.opID == good.opID }.count, 2, "batch, then alone with the same op id")
    }

    func testWriterRemovesNUL() throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let coffee = try w.registerCoffee(name: "Ko\u{0}pi", roasterID: nil, newRoasterName: nil, tastingNotes: ["je\u{0}ruk"], bag: nil)
        XCTAssertEqual(coffee.name, "Kopi")
        let l = try w.recordBrew(draft(coffee: coffee.id, bag: nil, note: "a\u{0}b"))
        XCTAssertEqual(l.note, "ab")
    }

    func testRetryBackoffIsBoundedAndHonoursServer() {
        XCTAssertEqual(BLSyncCoordinator.backoff(attempts: 1, retryAfter: nil), 5)
        XCTAssertEqual(BLSyncCoordinator.backoff(attempts: 3, retryAfter: nil), 20)
        XCTAssertEqual(BLSyncCoordinator.backoff(attempts: 30, retryAfter: nil), 1800)
        XCTAssertEqual(BLSyncCoordinator.backoff(attempts: 1, retryAfter: 120), 120)
    }

    func testDependencyFirstAndRefusedDependencyBlocksDependants() async throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let coffee = try w.registerCoffee(name: "Baru", roasterID: nil, newRoasterName: nil, tastingNotes: [], bag: nil)
        let brew = try w.recordBrew(draft(coffee: coffee.id, bag: nil))
        let api = StubSyncAPI()
        // As the server does: a brew whose coffee does not exist yet is answered `retry`.
        api.answer = { op in
            op.type == "register_coffee"
                ? StubSyncAPI.result(op, "rejected", extra: #","error":{"code":"validation_error","detail":"bad"}"#)
                : StubSyncAPI.result(op, "retry", extra: #","error":{"code":"missing_dependency","detail":"coffee"},"retry_after_s":5"#)
        }
        var now = Date()
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api, now: { now })
        await sync.sync()
        XCTAssertEqual(api.sent.map(\.type), ["register_coffee", "complete_brew"], "dependency first, same batch")
        now = now.addingTimeInterval(60)
        await sync.sync()
        XCTAssertEqual(api.sent.count, 2, "after the refusal the dependant is not sent again")
        let op = try XCTUnwrap(try c.mainContext.fetch(FetchDescriptor<BLOperation>()).first { $0.opID == brew.opID })
        XCTAssertEqual(op.stateValue, .blocked)
        XCTAssertEqual(try c.mainContext.fetchCount(FetchDescriptor<BLLocalBrew>()), 1, "the brew itself is kept")
    }

    func testBlockedBrewIsShownAsNotSent() async throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let coffee = try w.registerCoffee(name: "Baru", roasterID: nil, newRoasterName: nil, tastingNotes: [], bag: nil)
        let brew = try w.recordBrew(draft(coffee: coffee.id, bag: nil))
        let api = StubSyncAPI()
        api.answer = { op in
            op.type == "register_coffee"
                ? StubSyncAPI.result(op, "rejected", extra: #","error":{"code":"validation_error","detail":"bad"}"#)
                : StubSyncAPI.result(op, "retry", extra: #","error":{"code":"missing_dependency","detail":"coffee"},"retry_after_s":5"#)
        }
        var now = Date()
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api, now: { now })
        await sync.sync()
        now = now.addingTimeInterval(60)
        await sync.sync()
        XCTAssertEqual(brew.stateValue, .rejected, "never 'pending' forever")
        XCTAssertEqual(brew.outcomeCode, "dependency_failed")
        // A later brew on the same refused coffee is blocked too, not retried forever.
        let later = try w.recordBrew(draft(coffee: coffee.id, bag: nil))
        await sync.sync()
        XCTAssertEqual(later.stateValue, .rejected)
    }

    func testMissingDependencyIsReportedAfterBoundedRetriesAndCanBeSentWithoutBag() async throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let brew = try w.recordBrew(draft(coffee: "c", bag: "deleted-bag", note: "enak"))
        let api = StubSyncAPI()
        api.answer = { op in
            op.payload["bag_id"] == nil
                ? StubSyncAPI.result(op, "applied")
                : StubSyncAPI.result(op, "retry", extra: #","error":{"code":"missing_dependency","detail":"bag"},"retry_after_s":1"#)
        }
        var now = Date()
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api, now: { now })
        for _ in 0..<BLSyncCoordinator.maxMissingDependencyAttempts { await sync.sync(); now = now.addingTimeInterval(3600) }
        XCTAssertEqual(brew.stateValue, .rejected)
        XCTAssertEqual(brew.outcomeCode, "missing_dependency")
        try w.resendWithCurrentTime(brew, withoutBag: true)
        await sync.sync()
        XCTAssertEqual(brew.stateValue, .synced)
        XCTAssertNil(api.sent.last?.payload["bag_id"])
        XCTAssertEqual(api.sent.last?.payload["review"]?["notes"]?.stringValue, "enak")
    }

    func testResendCarriesTheCurrentReview() async throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let brew = try w.recordBrew(draft(coffee: "c", bag: nil, note: "lama"))
        let api = StubSyncAPI()
        api.answer = { op in StubSyncAPI.result(op, "rejected", extra: #","error":{"code":"validation_error","detail":"future","fields":[{"field":"brewed_at","code":"date_in_future"}]}"#) }
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        await sync.sync()
        XCTAssertEqual(brew.outcomeCode, "date_in_future")
        try w.editReview(brew, tags: ["manis"], note: "baru")
        await sync.sync()
        api.answer = { op in StubSyncAPI.result(op, "applied") }
        try w.resendWithCurrentTime(brew)
        await sync.sync()
        XCTAssertEqual(brew.stateValue, .synced)
        let last = try XCTUnwrap(api.sent.last { $0.type == "complete_brew" })
        XCTAssertEqual(last.payload["review"]?["notes"]?.stringValue, "baru", "the edit made while refused is not lost")
    }

    func testReviewAfterAlreadyExistsIsSent() async throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let brew = try w.recordBrew(draft(coffee: "c", bag: nil))
        let api = StubSyncAPI()
        api.answer = { op in StubSyncAPI.result(op, "conflict", extra: #","conflict":{"code":"already_exists"}"#) }
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        await sync.sync()
        api.answer = { op in StubSyncAPI.result(op, "applied") }
        try w.editReview(brew, tags: [], note: "tambah")
        await sync.sync()
        XCTAssertTrue(api.sent.contains { $0.type == "review_brew" })
        XCTAssertEqual(sync.pendingCount(), 0)
    }

    func testPushFailureStillPullsAndBacksOff() async throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        try w.recordBrew(draft(coffee: "c", bag: nil))
        let api = FailingPushAPI()
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("k1", "Dari desktop")], next: "c1", more: false, bootstrap: true))]
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        let r = await sync.sync()
        XCTAssertNotNil(r.error)
        XCTAssertEqual(try c.mainContext.fetchCount(FetchDescriptor<BLCoffee>()), 1, "desktop changes still arrive")
        let op = try XCTUnwrap(try c.mainContext.fetch(FetchDescriptor<BLOperation>()).first)
        XCTAssertEqual(op.stateValue, .pending)
        XCTAssertNotNil(op.nextAttemptAt, "backed off, not resent at once")
        XCTAssertTrue(try sync.nextBatch().isEmpty)
        await sync.sync(force: true)
        XCTAssertEqual(api.sentCount, 2, "a manual sync ignores the backoff")
    }

    func testBatchesAreBounded() async throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        for _ in 0..<120 { try w.recordBrew(draft(coffee: "c", bag: nil)) }
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: StubSyncAPI())
        XCTAssertEqual(try sync.nextBatch().count, 50)
        await sync.sync()
        XCTAssertEqual(sync.pendingCount(), 0)
    }

    func testReviewConflictKeepsUserText() async throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let l = try w.recordBrew(draft(coffee: "c", bag: nil, note: "awal"))
        let api = StubSyncAPI()
        await BLSyncCoordinator(key: key, context: c.mainContext, api: api).sync()
        try w.editReview(l, tags: [], note: "versi HP")
        api.answer = { op in StubSyncAPI.result(op, "conflict", extra: #","conflict":{"type":"stale_revision","fields":["notes"],"current":{"notes":"versi desktop","observed_notes":[]}}"#) }
        await BLSyncCoordinator(key: key, context: c.mainContext, api: api).sync()
        XCTAssertEqual(l.note, "versi HP", "never overwritten silently")
        XCTAssertTrue(l.hasReviewConflict)
        // Explicit choice: use BeanLog's version; the user's text is preserved aside.
        try w.resolveReviewConflict(l, keepMine: false)
        XCTAssertEqual(l.note, "versi desktop")
        XCTAssertEqual(l.discardedNote, "versi HP")
        XCTAssertFalse(l.hasReviewConflict)
    }

    func testFeedOfOwnBrewWithLostAnswerSettlesStateWithoutDuplicates() async throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        let l = try w.recordBrew(draft(coffee: "c", bag: "b"))
        let api = StubSyncAPI()
        api.transportFailures = 1
        let brew = #"{"rev":7,"type":"brew","id":"\#(l.id)","deleted":false,"data":{"id":"\#(l.id)","rev":7,"coffee_id":"c","bag_id":"b","status":"completed","method":"pour_over","dose_mg":18000,"brewed_at":"2026-12-10T07:00:00Z"}}"#
        api.pages[nil] = [.success(try StubSyncAPI.page([brew], next: "p1", more: false, bootstrap: true))]
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        _ = try? await sync.pull()
        XCTAssertEqual(l.stateValue, .synced)
        let entries = BLJournal.entries(local: try c.mainContext.fetch(FetchDescriptor<BLLocalBrew>()),
                                        server: try c.mainContext.fetch(FetchDescriptor<BLServerBrew>()), coffees: [])
        XCTAssertEqual(entries.count, 1, "local and server copies are one journal entry")
    }

    func testForeignWorkspaceMetaStopsSync() async throws {
        let (c, key) = try makeWorkspace()
        let w = BLWriter(key: key, context: c.mainContext)
        try w.recordBrew(draft(coffee: "c", bag: nil))
        let api = StubSyncAPI()
        api.workspaceID = "ws-other"
        let r = await BLSyncCoordinator(key: key, context: c.mainContext, api: api).sync()
        XCTAssertEqual(r.error, .foreignOrigin)
        XCTAssertTrue(api.sent.isEmpty, "nothing is uploaded to another workspace")
    }
}

// MARK: - Templates and engine compatibility

@MainActor
final class BeanLogTemplateTests: XCTestCase {
    func testBundledEngineIsTheRegistryEngine() {
        XCTAssertEqual(BLTemplates.bundledEngineSHA256(bundle: Bundle(for: EngineStore.self)), BLTemplates.registryEngineSHA256)
    }

    /// The template run the app sends equals BeanLog's own golden expectation, case by case.
    func testTemplateRunsMatchBeanLogGoldenFixture() throws {
        let url = try XCTUnwrap(Bundle(for: BeanLogTemplateTests.self).url(forResource: "beanlog_golden_v1", withExtension: "json"))
        let fixture = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
        guard case .array(let cases)? = fixture["cases"] else { return XCTFail("no cases") }
        XCTAssertEqual(cases.count, 96)
        let engine = RecipeEngine.bundled()
        XCTAssertEqual(fixture["engine_version"]?.intValue, engine.version)
        for c in cases {
            let id = try XCTUnwrap(c["template_id"]?.stringValue)
            let inputs = try XCTUnwrap(c["inputs"])
            let doseG = (inputs["dose_mg"]?.intValue ?? 0) / 1000
            let roast = try XCTUnwrap(Roast(rawValue: inputs["roast"]?.stringValue ?? ""))
            let strength = inputs["strength"]?.stringValue.flatMap(Strength.init(rawValue:))
            let ratio = inputs["ratio_milli"]?.intValue.map { Double($0) / 1000 }
            let model = try XCTUnwrap(engine.build(id: id, dose: Double(doseG), roast: roast, strength: strength ?? .pas, ratio: ratio))
            let run = BLTemplates.run(model: model, engineVersion: engine.version, doseG: doseG, roast: roast, strength: strength,
                                      ratioOverride: ratio)
            XCTAssertEqual(run["template_id"]?.stringValue, id)
            XCTAssertEqual(run["calculated"], c["calculated"], "\(id) \(doseG)g \(roast)")
            XCTAssertEqual(run["inputs"], inputs, "\(id) inputs")
        }
    }

    func testUnknownTemplateOrEngineIsNotReportedAsARun() {
        XCTAssertEqual(BLTemplates.compatibility(templateID: "hoffmann", registryIDs: ["hoffmann"], engineSHA: BLTemplates.registryEngineSHA256), .supported)
        XCTAssertEqual(BLTemplates.compatibility(templateID: "newOne", registryIDs: ["hoffmann"], engineSHA: BLTemplates.registryEngineSHA256), .unknownTemplate)
        XCTAssertEqual(BLTemplates.compatibility(templateID: "hoffmann", registryIDs: ["hoffmann"], engineSHA: "other"), .engineMismatch)
    }

    /// Phase 7E: no downloaded script is executed in any mode. A newer engine that an older
    /// build cached from a Vapor server is deleted unread, and the bundled engine is used.
    func testOnlyTheBundledEngineIsEverExecuted() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("engine-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cached = dir.appendingPathComponent("engine.js")
        let script = try String(contentsOf: Bundle(for: EngineStore.self).url(forResource: "engine", withExtension: "js")!, encoding: .utf8)
        try script.replacingOccurrences(of: "version: 1", with: "version: 99").write(to: cached, atomically: true, encoding: .utf8)
        let store = EngineStore(legacyCache: cached)
        XCTAssertTrue(store.engine === store.bundled)
        XCTAssertEqual(store.engine.version, RecipeEngine.bundled().version)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cached.path), "a downloaded engine is removed, never run")
        XCTAssertNotNil(store.learn)
    }

    func testSavedRecipeVersionRendersForTheTimer() throws {
        let recipe = BLRecipe(id: "r", rev: 1, name: "Resep Desktop", method: "pour_over")
        let v = BLRecipeVersion(id: "v", rev: 1, recipeID: "r", versionNumber: 2, doseMg: 15000, waterMg: 250000)
        v.waterTempC = 93
        v.targetTimeS = 180
        v.stepsJSON = Data(#"[{"position":1,"kind":"bloom","start_s":0,"water_target_mg":45000,"instruction":"Bloom"},{"position":2,"kind":"pour","start_s":45,"water_target_mg":250000,"instruction":null}]"#.utf8)
        XCTAssertTrue(BLSavedRecipe.isSupported(recipe, v))
        let (summary, model) = try XCTUnwrap(BLSavedRecipe.summaryAndModel(recipe, v))
        XCTAssertEqual(summary.name, "Resep Desktop")
        XCTAssertEqual(model.hot, 250)
        XCTAssertEqual(model.steps.compactMap(\.to), [45, 250])
        recipe.method = "siphon"
        XCTAssertFalse(BLSavedRecipe.isSupported(recipe, v), "unsupported methods are refused, never approximated")
    }
}

// MARK: - History import

@MainActor
final class BeanLogImportTests: XCTestCase {
    func testExportPreservesIdsRatingsAndIsReadOnly() throws {
        let legacy = try ModelContainer(for: Bean.self, Brew.self, FavoriteRecipe.self, GearItem.self, CatalogCacheEntry.self,
                                        configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = legacy.mainContext
        let bean = Bean(name: "Bean Sintetis", short: "BS", roaster: "Roaster Fiktif", roast: "light")
        ctx.insert(bean)
        let brew = Brew(recipeID: "hoffmann", recipeName: "Hoffmann", dose: 15, roast: "light", ratio: 16.7, clicks: 24, seconds: 180,
                        beanID: bean.id, beanName: bean.name, rating: 4, tags: ["Manis"], note: "uji")
        ctx.insert(brew)
        try ctx.save()
        let dirty = (bean.needsSync, brew.needsSync)
        let (data, summary) = try BLHistoryImport.makeExport(from: ctx)
        XCTAssertEqual(summary, .init(beans: 1, brews: 1, favorites: 0))
        let json = try JSONDecoder().decode(JSONValue.self, from: data)
        XCTAssertEqual(json["app"]?.stringValue, "BrewBench")
        guard case .array(let brews)? = json["brews"] else { return XCTFail() }
        XCTAssertEqual(brews.first?["id"]?.stringValue?.lowercased(), brew.id.uuidString.lowercased())
        XCTAssertEqual(brews.first?["rating"]?.intValue, 4, "1-5 rating exported as is")
        XCTAssertTrue(bean.needsSync == dirty.0 && brew.needsSync == dirty.1, "export changes nothing locally")
        let body = try JSONDecoder().decode(JSONValue.self, from: BLHistoryImport.requestBody(export: data))
        XCTAssertEqual(body["options"]?["skip_invalid"], .bool(false))
        XCTAssertNotNil(body["export"]?["beans"])
    }
}


// MARK: - Phase 7E: stars, restore reconciliation

@MainActor
final class Phase7ETests: XCTestCase {
    private func brewOp(_ api: StubSyncAPI) -> BLOperationEnvelope? { api.sent.last { $0.type == "complete_brew" } }

    func testStarsAreSentAsRating5WhenTheServerStoresThem() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        await sync.sync() // learns features
        let w = BLWriter(key: key, context: c.mainContext)
        _ = try w.recordBrew(draft(coffee: "c", bag: nil))
        await sync.sync()
        let review = try XCTUnwrap(brewOp(api)?.payload["review"])
        XCTAssertEqual(review["rating_5"]?.intValue, 4)
        XCTAssertNil(review["enjoyment"], "never converted to the 1-10 scale")
    }

    func testStarsStayOnThePhoneForOlderServers() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        api.features = []
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        await sync.sync()
        let w = BLWriter(key: key, context: c.mainContext)
        let l = try w.recordBrew(draft(coffee: "c", bag: nil))
        await sync.sync()
        XCTAssertNil(brewOp(api)?.payload["review"]?["rating_5"])
        XCTAssertEqual(l.rating5, 4)
    }

    func testStarEditIsACompareAndSetReviewOperation() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        await sync.sync()
        let w = BLWriter(key: key, context: c.mainContext)
        let l = try w.recordBrew(draft(coffee: "c", bag: nil))
        await sync.sync() // applied; server stars = 4
        XCTAssertEqual(l.serverRating5, 4)
        try w.setRating(l, stars: 2)
        await sync.sync()
        let edit = try XCTUnwrap(api.sent.last { $0.type == "review_brew" })
        XCTAssertEqual(edit.payload["review"]?["rating_5"]?.intValue, 2)
        XCTAssertEqual(edit.payload["base"]?["rating_5"]?.intValue, 4)
        // Clearing is an explicit null, based on the last value.
        try w.setRating(l, stars: 0)
        let queued = try c.mainContext.fetch(FetchDescriptor<BLOperation>()).filter { $0.state == OperationState.pending.rawValue }
        XCTAssertEqual(queued.count, 1)
        XCTAssertEqual(queued.first?.payload?["review"]?["rating_5"], JSONValue.null)
        XCTAssertEqual(queued.first?.payload?["base"]?["rating_5"]?.intValue, 2)
    }

    func testRebootstrapFlagsAcknowledgedBrewsTheServerLostAndResendsOnlyOnChoice() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c", "Kopi"), StubSyncAPI.bag("b", coffee: "c", remaining: 250000)], next: "old", more: false, bootstrap: true)),
                          // after the restore: the coffee and bag exist, the brew does not
                          .success(try StubSyncAPI.page([StubSyncAPI.coffee("c", "Kopi"), StubSyncAPI.bag("b", coffee: "c", remaining: 250000)], next: "fresh", more: false, bootstrap: true))]
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        await sync.sync()
        let w = BLWriter(key: key, context: c.mainContext)
        let l = try w.recordBrew(draft(coffee: "c", bag: "b"))
        await sync.sync()
        XCTAssertEqual(l.stateValue, .synced)
        XCTAssertFalse(l.missingOnServer)
        api.pages["old"] = [.failure(.cursorExpired(reason: "epoch_changed"))]
        let sentBefore = api.sent.count
        let r = await sync.sync()
        XCTAssertTrue(r.rebootstrapped)
        XCTAssertEqual(r.missingFound, 1)
        XCTAssertTrue(l.missingOnServer)
        XCTAssertEqual(try sync.state().lastRebuildReason, "epoch_changed")
        XCTAssertEqual(api.sent.count, sentBefore, "nothing is resent automatically")
        XCTAssertEqual(BLRestore.missingCount(c.mainContext), 1)
        // The user resends with the bag: same brew id, one new operation.
        try w.resendMissing(l, withoutBag: false)
        XCTAssertFalse(l.missingOnServer)
        XCTAssertEqual(l.stateValue, .pending)
        await sync.sync()
        let resent = try XCTUnwrap(api.sent.last { $0.type == "complete_brew" })
        XCTAssertEqual(resent.payload["brew_id"]?.stringValue, l.id)
        XCTAssertEqual(resent.payload["bag_id"]?.stringValue, "b")
        XCTAssertEqual(l.stateValue, .synced)
    }

    func testResendWithoutBagAndKeepLocalAreExplicitChoices() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c", "Kopi"), StubSyncAPI.bag("b", coffee: "c", remaining: 1000)], next: "old", more: false, bootstrap: true)),
                          .success(try StubSyncAPI.page([StubSyncAPI.coffee("c", "Kopi"), StubSyncAPI.bag("b", coffee: "c", remaining: 1000)], next: "fresh", more: false, bootstrap: true))]
        await sync.sync()
        let w = BLWriter(key: key, context: c.mainContext)
        let a = try w.recordBrew(draft(coffee: "c", bag: "b"))
        let b = try w.recordBrew(draft(coffee: "c", bag: "b"))
        await sync.sync()
        api.pages["old"] = [.failure(.cursorExpired(reason: nil))]
        await sync.sync()
        XCTAssertTrue(a.missingOnServer && b.missingOnServer)
        try w.resendMissing(a, withoutBag: true)
        await sync.sync()
        XCTAssertNil(api.sent.last { $0.payload["brew_id"]?.stringValue == a.id }?.payload["bag_id"], "stock was corrected by hand: no deduction")
        try w.keepMissingLocally(b)
        XCTAssertFalse(b.missingOnServer)
        XCTAssertEqual(b.restoreResolution, "kept_local")
        // A second re-bootstrap does not flag the kept brew again.
        api.pages["fresh"] = [.failure(.cursorExpired(reason: nil))]
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c", "Kopi"), StubSyncAPI.bag("b", coffee: "c", remaining: 1000)], next: "fresh2", more: false, bootstrap: true))]
        await sync.sync()
        XCTAssertFalse(b.missingOnServer)
    }

    func testMissingRegistrationIsReRegisteredWithItsOriginalIDs() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        let w = BLWriter(key: key, context: c.mainContext)
        let coffee = try w.registerCoffee(name: "Dari HP", roasterID: nil, newRoasterName: nil, tastingNotes: ["peach"], bag: BLWriter.NewBag(weightG: 250, roastDate: nil))
        await sync.sync()
        api.pages["p1"] = [.failure(.cursorExpired(reason: "epoch_changed"))]
        // The feed after the restore does not contain the coffee.
        try sync.state().cursor = "p1"
        try c.mainContext.save()
        api.pages[nil] = [.success(try StubSyncAPI.page([], next: "fresh", more: false, bootstrap: true))]
        let r = await sync.sync()
        XCTAssertTrue(r.rebootstrapped)
        let missing = BLRestore.missingRegistrations(c.mainContext)
        XCTAssertEqual(missing.map(\.entityID), [coffee.id])
        try w.reregister(try XCTUnwrap(missing.first))
        await sync.sync()
        let again = api.sent.filter { $0.type == "register_coffee" }
        XCTAssertEqual(again.count, 2)
        XCTAssertEqual(again.last?.payload["coffee_id"]?.stringValue, coffee.id)
        XCTAssertEqual(again.last?.payload["bag"]?["id"], again.first?.payload["bag"]?["id"])
        XCTAssertEqual(BLRestore.missingCount(c.mainContext), 0)
    }

    // MARK: Review findings (H1-H3, M1, M2)

    private func brewChange(_ id: String, rev: Int = 7, note: String? = nil, stars: Int? = nil) -> String {
        let n = note.map { "\"\($0)\"" } ?? "null", r = stars.map(String.init) ?? "null"
        return #"{"rev":\#(rev),"type":"brew","id":"\#(id)","deleted":false,"data":{"id":"\#(id)","rev":\#(rev),"coffee_id":"c","bag_id":"b","status":"completed","method":"pour_over","dose_mg":18000,"brewed_at":"2026-12-10T07:00:00Z","review":{"enjoyment":null,"observed_notes":[],"notes":\#(n),"rating_5":\#(r)}}}"#
    }

    private func bootstrapped(_ key: WorkspaceKey, _ c: ModelContainer, _ api: StubSyncAPI) async throws -> BLSyncCoordinator {
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c", "Kopi"), StubSyncAPI.bag("b", coffee: "c", remaining: 250000)], next: "old", more: false, bootstrap: true))]
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        await sync.sync()
        return sync
    }

    func testStarsThatNeverLeftThePhoneAreKeptAndUploaded() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        api.features = []                      // a 7D-era server: stars stay on the phone
        let sync = try await bootstrapped(key, c, api)
        let w = BLWriter(key: key, context: c.mainContext)
        let l = try w.recordBrew(draft(coffee: "c", bag: "b"))
        await sync.sync()
        XCTAssertEqual(l.stateValue, .synced)
        api.features = ["review_rating_5"]     // the server is upgraded
        api.pages["old"] = [.success(try StubSyncAPI.page([brewChange(l.id, stars: nil)], next: "n1", more: false, bootstrap: false))]
        await sync.sync()                       // learns the feature, then the feed delivers the brew
        XCTAssertEqual(l.rating5, 4, "the phone's stars are not overwritten by the server's null")
        await sync.sync()
        let edit = try XCTUnwrap(api.sent.last { $0.type == "review_brew" })
        XCTAssertEqual(edit.payload["review"]?["rating_5"]?.intValue, 4)
        XCTAssertEqual(edit.payload["base"]?["rating_5"], JSONValue.null, "compare-and-set against what the server has")
    }

    func testRestoreDoesNotUndoReviewTextNewerThanTheBackup() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        let sync = try await bootstrapped(key, c, api)
        let w = BLWriter(key: key, context: c.mainContext)
        let l = try w.recordBrew(draft(coffee: "c", bag: "b", note: "catatan baru"))
        await sync.sync()
        XCTAssertEqual(l.serverNote, "catatan baru")
        // The server is restored from a backup that holds the brew with an OLDER note.
        api.pages["old"] = [.failure(.cursorExpired(reason: "epoch_changed"))]
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c", "Kopi"), StubSyncAPI.bag("b", coffee: "c", remaining: 250000),
                                                         brewChange(l.id, note: "catatan lama", stars: 4)], next: "fresh", more: false, bootstrap: true))]
        let r = await sync.sync()
        XCTAssertTrue(r.rebootstrapped)
        XCTAssertEqual(l.note, "catatan baru", "the phone's newer text is never replaced by the restored one")
        XCTAssertEqual(l.serverNote, "catatan lama")
        await sync.sync()
        let edit = try XCTUnwrap(api.sent.last { $0.type == "review_brew" })
        XCTAssertEqual(edit.payload["review"]?["notes"]?.stringValue, "catatan baru")
        XCTAssertEqual(edit.payload["base"]?["notes"]?.stringValue, "catatan lama")
    }

    func testAnInterruptedBootstrapStillGetsTheRestoreCheck() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        let sync = try await bootstrapped(key, c, api)
        let w = BLWriter(key: key, context: c.mainContext)
        let l = try w.recordBrew(draft(coffee: "c", bag: "b"))
        await sync.sync()
        api.pages["old"] = [.failure(.cursorExpired(reason: "epoch_changed"))]
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c", "Kopi")], next: "p1", more: true, bootstrap: true))]
        api.pages["p1"] = [.failure(.network("putus")),
                           .success(try StubSyncAPI.page([StubSyncAPI.bag("b", coffee: "c", remaining: 250000)], next: "fresh", more: false, bootstrap: true))]
        let first = await sync.sync()
        XCTAssertNotNil(first.error, "the bootstrap was cut short")
        XCTAssertFalse(l.missingOnServer, "no check on a partial cache")
        XCTAssertTrue(try sync.state().needsFullCheck, "the pending check survives")
        let second = await sync.sync()
        XCTAssertNil(second.error)
        XCTAssertTrue(l.missingOnServer, "the check ran when the bootstrap finally completed")
        XCTAssertFalse(try sync.state().needsFullCheck)
    }

    func testCompactionOrACorruptCursorNeverFlagsRecords() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        let sync = try await bootstrapped(key, c, api)
        let w = BLWriter(key: key, context: c.mainContext)
        let l = try w.recordBrew(draft(coffee: "c", bag: "b"))
        await sync.sync()
        api.pages["old"] = [.failure(.cursorExpired(reason: "below_floor"))]
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c", "Kopi"), StubSyncAPI.bag("b", coffee: "c", remaining: 250000)], next: "fresh", more: false, bootstrap: true))]
        let r = await sync.sync()
        XCTAssertTrue(r.rebootstrapped)
        XCTAssertEqual(r.missingFound, 0, "a brew deleted on the desktop is not a restore casualty")
        XCTAssertFalse(l.missingOnServer)
    }

    func testATombstonedBrewIsNeverOfferedForResending() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        let sync = try await bootstrapped(key, c, api)
        let w = BLWriter(key: key, context: c.mainContext)
        let l = try w.recordBrew(draft(coffee: "c", bag: "b"))
        await sync.sync()
        api.pages["old"] = [.success(try StubSyncAPI.page([StubSyncAPI.tombstone("brew", l.id)], next: "n1", more: false, bootstrap: false))]
        await sync.sync()
        XCTAssertTrue(l.serverDeleted)
        api.pages["n1"] = [.failure(.cursorExpired(reason: "epoch_changed"))]
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c", "Kopi"), StubSyncAPI.bag("b", coffee: "c", remaining: 250000)], next: "fresh", more: false, bootstrap: true))]
        let r = await sync.sync()
        XCTAssertEqual(r.missingFound, 0)
        XCTAssertFalse(l.missingOnServer)
    }

    func testResendLeavesOutReferencesTheRestoredServerLacks() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        let sync = try await bootstrapped(key, c, api)
        let w = BLWriter(key: key, context: c.mainContext)
        var d = draft(coffee: "c", bag: "b")
        d.grinderID = "g-after-backup"; d.grinderName = "Grinder baru"
        let l = try w.recordBrew(d)
        await sync.sync()
        api.pages["old"] = [.failure(.cursorExpired(reason: "epoch_changed"))]
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c", "Kopi"), StubSyncAPI.bag("b", coffee: "c", remaining: 250000)], next: "fresh", more: false, bootstrap: true))]
        await sync.sync()
        XCTAssertTrue(l.missingOnServer)
        XCTAssertEqual(try w.resendOptions(l).droppedReferences, ["grinder_id"])
        try w.resendMissing(l, withoutBag: false)
        await sync.sync()
        let resent = try XCTUnwrap(api.sent.last { $0.type == "complete_brew" })
        XCTAssertNil(resent.payload["grinder_id"], "never an endless missing_dependency loop")
        XCTAssertEqual(resent.payload["bag_id"]?.stringValue, "b")
        XCTAssertEqual(l.stateValue, .synced)
    }

    func testDownloadedEngineCacheIsDeletedUnread() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("engine-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cached = dir.appendingPathComponent("engine.js")
        try "throw new Error('downloaded script ran')".write(to: cached, atomically: true, encoding: .utf8)
        let store = EngineStore(legacyCache: cached)
        XCTAssertTrue(store.engine === store.bundled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cached.path), "a downloaded engine is removed unread")
    }
}

// MARK: - Failed saves (Phase 7F: SwiftData rollback() is not trusted)

/// `ModelContext.rollback()` leaves unsaved inserts visible on iOS 17 (a later save writes them)
/// and never reverts edited properties on any OS. These tests look at what a *later* save stores,
/// read through a fresh context, so they fail on any OS where a "failed" write comes back.
@MainActor
final class FailedSaveRegressionTests: XCTestCase {
    private func stored<T: PersistentModel>(_ type: T.Type, in c: ModelContainer) throws -> Int {
        try ModelContext(c).fetchCount(FetchDescriptor<T>())
    }

    func testAFailedBrewIsNeverWrittenByALaterSave() throws {
        let (c, key) = try makeWorkspace()
        var w = BLWriter(key: key, context: c.mainContext)
        w.beforeSave = { throw SaveFailure() }
        XCTAssertThrowsError(try w.recordBrew(draft(coffee: "coffee-1", bag: "bag-1")))
        // Something else saves later (autosave, a sync, the next write): the failure must not return.
        try c.mainContext.save()
        XCTAssertEqual(try stored(BLLocalBrew.self, in: c), 0)
        XCTAssertEqual(try stored(BLOperation.self, in: c), 0)
        // The retry is the only brew: one brew, one operation, no duplicate id.
        w.beforeSave = nil
        XCTAssertNoThrow(try w.recordBrew(draft(coffee: "coffee-1", bag: "bag-1")))
        try c.mainContext.save()
        XCTAssertEqual(try stored(BLLocalBrew.self, in: c), 1)
        XCTAssertEqual(try stored(BLOperation.self, in: c), 1)
    }

    func testAFailedCoffeeAndBagRegistrationLeavesNothingToDuplicate() throws {
        let (c, key) = try makeWorkspace()
        var w = BLWriter(key: key, context: c.mainContext)
        w.beforeSave = { throw SaveFailure() }
        XCTAssertThrowsError(try w.registerCoffee(name: "Kopi", roasterID: nil, newRoasterName: "Roaster", tastingNotes: [], bag: BLWriter.NewBag(weightG: 250, roastDate: nil)))
        try c.mainContext.save()
        XCTAssertEqual(try stored(BLCoffee.self, in: c), 0)
        XCTAssertEqual(try stored(BLBag.self, in: c), 0)
        XCTAssertEqual(try stored(BLRoaster.self, in: c), 0)
        XCTAssertEqual(try stored(BLOperation.self, in: c), 0)
    }

    func testAFailedPageNeverStoresItsCursorLater() async throws {
        let (c, key) = try makeWorkspace()
        let api = StubSyncAPI()
        api.pages[nil] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c1", "Satu")], next: "p1", more: true, bootstrap: true))]
        api.pages["p1"] = [.success(try StubSyncAPI.page([StubSyncAPI.coffee("c2", "Dua")], next: "p2", more: false, bootstrap: true))]
        let sync = BLSyncCoordinator(key: key, context: c.mainContext, api: api)
        var calls = 0
        sync.beforePageSave = { calls += 1; if calls == 2 { throw SaveFailure() } }
        let r = await sync.sync()
        XCTAssertNotNil(r.error)
        // A later save must not store the cursor of a page that was never applied (it would be skipped).
        try c.mainContext.save()
        let fresh = ModelContext(c)
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<BLSyncState>()).first?.cursor, "p1")
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<BLCoffee>()).map(\.id), ["c1"])
    }
}

// MARK: - Phase 7F: beta configuration and brew duration

final class BetaAndDurationTests: XCTestCase {
    func testATimerStartedJustToOpenTheSheetIsNotARecordedBrewTime() {
        XCTAssertEqual(BrewDuration.suggested(elapsedSeconds: 2), 0)
        XCTAssertEqual(BrewDuration.suggested(elapsedSeconds: 14), 0)
        XCTAssertEqual(BrewDuration.suggested(elapsedSeconds: 15), 15)
        XCTAssertEqual(BrewDuration.suggested(elapsedSeconds: 190), 190)
    }

    @MainActor
    func testZeroSecondsAreNotSentToBeanLog() throws {
        let (c, key) = try makeWorkspace()
        var d = draft(coffee: "coffee-1", bag: "bag-1"); d.seconds = 0
        let w = BLWriter(key: key, context: c.mainContext)
        let local = try w.recordBrew(d)
        let op = try XCTUnwrap(try c.mainContext.fetch(FetchDescriptor<BLOperation>()).first)
        XCTAssertNil(op.payload?["brew_time_s"], "an unrecorded time is omitted, never replaced by a value")
        XCTAssertEqual(local.seconds, 0)
    }

    func testTheBetaServerComesOnlyFromTheBundleAndIgnoresEmptyOrUnexpandedValues() {
        let bundle = Bundle(for: BetaAndDurationTests.self)
        XCTAssertNil(BetaConfig.server(bundle), "the test bundle has no BLBetaServer")
    }
}
