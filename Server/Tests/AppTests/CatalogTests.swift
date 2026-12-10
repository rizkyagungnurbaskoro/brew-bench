@testable import App
import XCTVapor
import BrewShared

final class CatalogTests: XCTestCase {
    private func makeApp() async throws -> Application {
        let app = try await Application.make(.testing)
        try await configure(app)
        await CatalogRateLimiter.shared.reset()
        return app
    }

    private func token(_ app: Application, email: String) async throws -> String {
        var token = ""
        try await app.test(.POST, "v1/auth/register", beforeRequest: { req in
            try req.content.encode(AuthRequest(email: email, password: "password123"))
        }, afterResponse: { res async throws in
            XCTAssertEqual(res.status, .ok)
            token = try res.content.decode(AuthResponse.self).token
        })
        return token
    }

    private func gearPage(_ app: Application, _ path: String, token: String? = nil) async throws -> CatalogPage<GearCatalogEntryDTO> {
        var page: CatalogPage<GearCatalogEntryDTO>?
        try await app.test(.GET, path, beforeRequest: { req in
            if let token { req.headers.bearerAuthorization = BearerAuthorization(token: token) }
        }, afterResponse: { res async throws in
            XCTAssertEqual(res.status, .ok)
            page = try BrewJSON.makeDecoder().decode(CatalogPage<GearCatalogEntryDTO>.self, from: Data(buffer: res.body))
        })
        return try XCTUnwrap(page)
    }

    private func customSync(_ app: Application, token: String, _ items: [CustomCatalogItemDTO], since: Date? = nil) async throws -> CustomCatalogSyncResponse {
        var out: CustomCatalogSyncResponse?
        try await app.test(.POST, "v1/catalog/custom/sync", beforeRequest: { req in
            req.headers.bearerAuthorization = BearerAuthorization(token: token)
            try req.content.encode(CustomCatalogSyncRequest(since: since, items: items))
        }, afterResponse: { res async throws in
            XCTAssertEqual(res.status, .ok)
            out = try res.content.decode(CustomCatalogSyncResponse.self)
        })
        return try XCTUnwrap(out)
    }

    private func customGrinder(_ id: UUID = UUID(), model: String, updatedAt: Date, deletedAt: Date? = nil) -> CustomCatalogItemDTO {
        CustomCatalogItemDTO(id: id, kind: .grinder,
                             gear: GearCatalogEntryDTO(id: "x", kind: .grinder, brand: "Rumah", model: model, source: .user,
                                                       lastUpdated: updatedAt, grinder: GrinderSpec(adjustment: .clicks, stepsPerRotation: 30)),
                             updatedAt: updatedAt, deletedAt: deletedAt)
    }

    func testVersionListsProvidersWithCoffeeDBOffByDefault() async throws {
        let app = try await makeApp()
        defer { Task { try? await app.asyncShutdown() } }
        try await app.test(.GET, "v1/catalog/version", afterResponse: { res async throws in
            XCTAssertEqual(res.status, .ok)
            let v = try BrewJSON.makeDecoder().decode(CatalogVersionDTO.self, from: Data(buffer: res.body))
            XCTAssertGreaterThanOrEqual(v.version, 1)
            XCTAssertGreaterThan(v.gearCount, 20)
            XCTAssertEqual(v.providers, ["user", "seed"])
        })
    }

    func testGearFilterSearchAndPaging() async throws {
        let app = try await makeApp()
        defer { Task { try? await app.asyncShutdown() } }
        let grinders = try await gearPage(app, "v1/catalog/gear?type=grinder&per=100")
        XCTAssertTrue(grinders.items.allSatisfy { $0.kind == .grinder })
        XCTAssertEqual(grinders.total, grinders.items.count)
        // Verified sebelum community.
        let firstCommunity = grinders.items.firstIndex { $0.source == .community } ?? grinders.items.count
        XCTAssertTrue(grinders.items[..<firstCommunity].allSatisfy { $0.source == .verified })

        let search = try await gearPage(app, "v1/catalog/gear?q=k-ULTRA")
        XCTAssertEqual(search.items.map(\.id), ["grinder.1zpresso.k-ultra"])

        let p1 = try await gearPage(app, "v1/catalog/gear?type=grinder&per=4&page=1")
        let p2 = try await gearPage(app, "v1/catalog/gear?type=grinder&per=4&page=2")
        XCTAssertEqual(p1.items.count, 4)
        XCTAssertTrue(p1.hasMore)
        XCTAssertTrue(Set(p1.items.map(\.id)).isDisjoint(with: p2.items.map(\.id)))

        try await app.test(.GET, "v1/catalog/gear?type=teapot", afterResponse: { res async in
            XCTAssertEqual(res.status, .badRequest)
        })
    }

    func testETagReturnsNotModified() async throws {
        let app = try await makeApp()
        defer { Task { try? await app.asyncShutdown() } }
        var etag = ""
        try await app.test(.GET, "v1/catalog/gear?type=scale", afterResponse: { res async in
            XCTAssertEqual(res.status, .ok)
            etag = res.headers.first(name: .eTag) ?? ""
            XCTAssertEqual(res.headers.first(name: .cacheControl), "public, max-age=3600")
        })
        XCTAssertFalse(etag.isEmpty)
        try await app.test(.GET, "v1/catalog/gear?type=scale", beforeRequest: { req in
            req.headers.replaceOrAdd(name: .ifNoneMatch, value: etag)
        }, afterResponse: { res async in
            XCTAssertEqual(res.status, .notModified)
            XCTAssertEqual(res.body.readableBytes, 0)
        })
    }

    func testRateLimitReturns429WithRetryAfter() async throws {
        let app = try await makeApp()
        defer { Task { try? await app.asyncShutdown() } }
        app.catalog.rateLimit = 3
        for _ in 0..<3 {
            try await app.test(.GET, "v1/catalog/version", afterResponse: { res async in XCTAssertEqual(res.status, .ok) })
        }
        try await app.test(.GET, "v1/catalog/version", afterResponse: { res async in
            XCTAssertEqual(res.status, .tooManyRequests)
            XCTAssertNotNil(res.headers.first(name: .retryAfter))
        })
    }

    func testCustomEntriesSyncLastWriteWinsAndStayPrivate() async throws {
        let app = try await makeApp()
        defer { Task { try? await app.asyncShutdown() } }
        let a = try await token(app, email: "a@example.com")
        let b = try await token(app, email: "b@example.com")
        let id = UUID()
        let t1 = Date().roundedToMillis

        _ = try await customSync(app, token: a, [customGrinder(id, model: "Versi 2", updatedAt: t1)])
        // Versi lama tidak boleh menimpa.
        let res = try await customSync(app, token: a, [customGrinder(id, model: "Versi 1", updatedAt: t1.addingTimeInterval(-60))])
        XCTAssertEqual(res.items.first { $0.id == id }?.gear?.model, "Versi 2")

        let mine = try await gearPage(app, "v1/catalog/gear?type=grinder&per=100", token: a)
        XCTAssertEqual(mine.items.first?.id, "custom.\(id.uuidString.lowercased())")
        XCTAssertEqual(mine.items.first?.source, .user)
        let theirs = try await gearPage(app, "v1/catalog/gear?type=grinder&per=100", token: b)
        XCTAssertFalse(theirs.items.contains { $0.source == .user })
        let anon = try await gearPage(app, "v1/catalog/gear?type=grinder&per=100")
        XCTAssertFalse(anon.items.contains { $0.source == .user })

        // Akun lain tidak bisa menimpa entri ini.
        _ = try await customSync(app, token: b, [customGrinder(id, model: "Diambil alih", updatedAt: t1.addingTimeInterval(60))])
        let still = try await customSync(app, token: a, [])
        XCTAssertEqual(still.items.first { $0.id == id }?.gear?.model, "Versi 2")

        // Soft delete: tetap dikirim lewat sync, hilang dari katalog.
        let del = try await customSync(app, token: a, [customGrinder(id, model: "Versi 2", updatedAt: t1.addingTimeInterval(120),
                                                                   deletedAt: t1.addingTimeInterval(120))])
        XCTAssertNotNil(del.items.first { $0.id == id }?.deletedAt)
        let after = try await gearPage(app, "v1/catalog/gear?type=grinder&per=100", token: a)
        XCTAssertFalse(after.items.contains { $0.source == .user })
    }

    func testCustomSyncRejectsMismatchedKindAndRequiresLogin() async throws {
        let app = try await makeApp()
        defer { Task { try? await app.asyncShutdown() } }
        let a = try await token(app, email: "a@example.com")
        let bad = CustomCatalogItemDTO(kind: .bean, gear: customGrinder(model: "x", updatedAt: Date()).gear, updatedAt: Date())
        try await app.test(.POST, "v1/catalog/custom/sync", beforeRequest: { req in
            req.headers.bearerAuthorization = BearerAuthorization(token: a)
            try req.content.encode(CustomCatalogSyncRequest(since: nil, items: [bad]))
        }, afterResponse: { res async in
            XCTAssertEqual(res.status, .badRequest)
        })
        try await app.test(.POST, "v1/catalog/custom/sync", beforeRequest: { req in
            try req.content.encode(CustomCatalogSyncRequest(since: nil, items: []))
        }, afterResponse: { res async in
            XCTAssertEqual(res.status, .unauthorized)
        })
    }

    func testBeansWithoutProvidersAreEmptyAndCarryNoAttribution() async throws {
        let app = try await makeApp()
        defer { Task { try? await app.asyncShutdown() } }
        try await app.test(.GET, "v1/catalog/beans?q=ethiopia&process=natural", afterResponse: { res async throws in
            XCTAssertEqual(res.status, .ok)
            let page = try BrewJSON.makeDecoder().decode(CatalogPage<BeanCatalogEntryDTO>.self, from: Data(buffer: res.body))
            XCTAssertTrue(page.items.isEmpty)
            XCTAssertTrue(page.attributions.isEmpty)
        })
    }

    // MARK: Logika murni

    func testMergeKeepsHighestPriorityAndOrdersUserFirst() {
        let t = Date()
        let community = GearCatalogEntryDTO(id: "same", kind: .scale, brand: "B", model: "Komunitas", source: .community, lastUpdated: t)
        let verified = GearCatalogEntryDTO(id: "same", kind: .scale, brand: "B", model: "Kurasi", source: .verified, lastUpdated: t)
        let other = GearCatalogEntryDTO(id: "other", kind: .scale, brand: "A", model: "Lain", source: .community, lastUpdated: t)
        let mine = GearCatalogEntryDTO(id: "custom.1", kind: .scale, brand: "Z", model: "Punyaku", source: .user, lastUpdated: t)
        let merged = CatalogMerge.gear([[community, other], [verified], [mine]])
        XCTAssertEqual(merged.map(\.id), ["custom.1", "same", "other"])
        XCTAssertEqual(merged[1].model, "Kurasi")
    }

    func testBeanFilterMatchesOriginProcessAndRoast() {
        let bean = BeanCatalogEntryDTO(id: "b", roaster: "Herd", name: "Bura Baturo", country: "ET", region: "Guji",
                                       process: "Anaerobic Natural", roastLevel: "light", tastingNotes: ["mandarin"],
                                       source: .user, lastUpdated: Date())
        XCTAssertTrue(CatalogFilter.matches(bean, BeanQuery(q: "herd", origin: "guji", process: "natural", roast: "LIGHT")))
        XCTAssertTrue(CatalogFilter.matches(bean, BeanQuery(q: "mandarin")))
        XCTAssertFalse(CatalogFilter.matches(bean, BeanQuery(roast: "dark")))
        XCTAssertFalse(CatalogFilter.matches(bean, BeanQuery(process: "washed")))
    }

    func testCoffeeDBDisabledWithoutKeyAndMapsLots() throws {
        XCTAssertFalse(CoffeeDBProvider(config: .init(enabled: false, apiKey: "")).isEnabled)
        let json = #"{"id":"0b0","name":"Kochere","roaster_name":"Roaster","country_code":"et","region":"Yirgacheffe","altitude_masl":2000,"process_id":"p1","roast_level":"light","tasting_notes":["jasmine"],"coffeedb_url":"https://www.coffeedb.pro/c/0b0"}"#
        let lot = try JSONDecoder().decode(CoffeeDBProvider.Lot.self, from: Data(json.utf8))
        let e = lot.toEntry(processes: ["p1": "Washed"], now: Date())
        XCTAssertEqual(e.id, "coffeedb.0b0")
        XCTAssertEqual(e.country, "ET")
        XCTAssertEqual(e.process, "Washed")
        XCTAssertEqual(e.source, .community)
        XCTAssertEqual(e.sourceURL, "https://www.coffeedb.pro/c/0b0")
        XCTAssertEqual(e.attribution, CoffeeDBProvider.attributionText)
    }

    func testSeedDecodesAndEveryNonGenericEntryHasSource() throws {
        let seed = try SeedCatalogProvider.load(directory: DirectoryConfiguration.detect().workingDirectory)
        XCTAssertEqual(Set(seed.gear.map(\.id)).count, seed.gear.count, "id ganda di seed")
        for e in seed.gear where !e.id.contains(".generic.") {
            XCTAssertNotNil(e.sourceURL, "\(e.id) tanpa sourceURL")
            XCTAssertNotEqual(e.source, .user)
        }
    }
}
