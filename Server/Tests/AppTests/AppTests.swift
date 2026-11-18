@testable import App
import XCTVapor
import BrewShared

final class AppTests: XCTestCase {
    private func makeApp() async throws -> Application {
        let app = try await Application.make(.testing)
        try await configure(app)
        return app
    }

    private func register(_ app: Application, email: String = "a@example.com") async throws -> AuthResponse {
        var result: AuthResponse?
        try await app.test(.POST, "v1/auth/register", beforeRequest: { req in
            try req.content.encode(AuthRequest(email: email, password: "password123"))
        }, afterResponse: { res async throws in
            XCTAssertEqual(res.status, .ok)
            result = try res.content.decode(AuthResponse.self)
        })
        return try XCTUnwrap(result)
    }

    private func sync(_ app: Application, token: String, _ body: SyncRequest) async throws -> SyncResponse {
        var result: SyncResponse?
        try await app.test(.POST, "v1/sync", beforeRequest: { req in
            req.headers.bearerAuthorization = BearerAuthorization(token: token)
            try req.content.encode(body)
        }, afterResponse: { res async throws in
            XCTAssertEqual(res.status, .ok)
            result = try res.content.decode(SyncResponse.self)
        })
        return try XCTUnwrap(result)
    }

    func testHealth() async throws {
        let app = try await makeApp()
        defer { Task { try? await app.asyncShutdown() } }
        try await app.test(.GET, "health", afterResponse: { res async in
            XCTAssertEqual(res.status, .ok)
        })
    }

    func testRegisterLoginAndBadPassword() async throws {
        let app = try await makeApp()
        defer { Task { try? await app.asyncShutdown() } }
        _ = try await register(app)

        try await app.test(.POST, "v1/auth/login", beforeRequest: { req in
            try req.content.encode(AuthRequest(email: "A@Example.com", password: "password123"))
        }, afterResponse: { res async in
            XCTAssertEqual(res.status, .ok)
        })
        try await app.test(.POST, "v1/auth/login", beforeRequest: { req in
            try req.content.encode(AuthRequest(email: "a@example.com", password: "salah-salah"))
        }, afterResponse: { res async in
            XCTAssertEqual(res.status, .unauthorized)
        })
        try await app.test(.POST, "v1/auth/register", beforeRequest: { req in
            try req.content.encode(AuthRequest(email: "a@example.com", password: "password123"))
        }, afterResponse: { res async in
            XCTAssertEqual(res.status, .conflict)
        })
        try await app.test(.POST, "v1/auth/register", beforeRequest: { req in
            try req.content.encode(AuthRequest(email: "bukan-email", password: "password123"))
        }, afterResponse: { res async in
            XCTAssertEqual(res.status, .badRequest)
        })
    }

    func testSyncRequiresAuth() async throws {
        let app = try await makeApp()
        defer { Task { try? await app.asyncShutdown() } }
        try await app.test(.POST, "v1/sync", beforeRequest: { req in
            try req.content.encode(SyncRequest(since: nil, beans: [], brews: [], favorites: []))
        }, afterResponse: { res async in
            XCTAssertEqual(res.status, .unauthorized)
        })
    }

    func testSyncLastWriteWinsAndDelta() async throws {
        let app = try await makeApp()
        defer { Task { try? await app.asyncShutdown() } }
        let auth = try await register(app)
        let t0 = Date().roundedToMillis

        var bean = BeanDTO(name: "Tropi Frutty", short: "Tropi", roaster: "Two Hands Full", roast: "light", updatedAt: t0)
        let first = try await sync(app, token: auth.token, SyncRequest(since: nil, beans: [bean], brews: [], favorites: [FavoriteDTO(recipeID: "hoffmann", isFavorite: true, updatedAt: t0)]))
        XCTAssertEqual(first.beans.count, 1)
        XCTAssertEqual(first.favorites.count, 1)

        // Versi lebih baru menang.
        bean.name = "Tropi Frutty v2"
        bean.updatedAt = t0.addingTimeInterval(10)
        let second = try await sync(app, token: auth.token, SyncRequest(since: nil, beans: [bean], brews: [], favorites: []))
        XCTAssertEqual(second.beans.first?.name, "Tropi Frutty v2")

        // Versi lebih lama ditolak.
        var stale = bean
        stale.name = "versi lama"
        stale.updatedAt = t0.addingTimeInterval(5)
        let third = try await sync(app, token: auth.token, SyncRequest(since: nil, beans: [stale], brews: [], favorites: []))
        XCTAssertEqual(third.beans.first?.name, "Tropi Frutty v2")

        // Soft delete ikut tersinkron.
        var deleted = bean
        deleted.deletedAt = t0.addingTimeInterval(20)
        deleted.updatedAt = t0.addingTimeInterval(20)
        let fourth = try await sync(app, token: auth.token, SyncRequest(since: nil, beans: [deleted], brews: [], favorites: []))
        XCTAssertNotNil(fourth.beans.first?.deletedAt)

        // Delta: tidak ada perubahan baru setelah serverTime terakhir.
        let delta = try await sync(app, token: auth.token, SyncRequest(since: fourth.serverTime.addingTimeInterval(1), beans: [], brews: [], favorites: []))
        XCTAssertTrue(delta.beans.isEmpty)
    }

    func testBrewValidationClampsValues() async throws {
        let app = try await makeApp()
        defer { Task { try? await app.asyncShutdown() } }
        let auth = try await register(app)
        let brew = BrewDTO(recipeID: "japanese", recipeName: "Japanese Iced", dose: 9999, roast: "gosong", ratio: 16, clicks: 96,
                           seconds: 190, rating: 99, note: String(repeating: "x", count: 5000))
        let res = try await sync(app, token: auth.token, SyncRequest(since: nil, beans: [], brews: [brew], favorites: []))
        let saved = try XCTUnwrap(res.brews.first)
        XCTAssertEqual(saved.dose, 60)
        XCTAssertEqual(saved.roast, "light")
        XCTAssertEqual(saved.rating, 5)
        XCTAssertEqual(saved.note.count, 2000)
    }

    func testUsersCannotTouchEachOthersData() async throws {
        let app = try await makeApp()
        defer { Task { try? await app.asyncShutdown() } }
        let alice = try await register(app, email: "alice@example.com")
        let bob = try await register(app, email: "bob@example.com")
        let t0 = Date().roundedToMillis
        let bean = BeanDTO(name: "Punya Alice", short: "A", roaster: "", roast: "light", updatedAt: t0)
        _ = try await sync(app, token: alice.token, SyncRequest(since: nil, beans: [bean], brews: [], favorites: []))

        // Bob mencoba menimpa bean milik Alice dengan ID yang sama.
        var hijack = bean
        hijack.name = "Dibajak Bob"
        hijack.updatedAt = t0.addingTimeInterval(100)
        let bobView = try await sync(app, token: bob.token, SyncRequest(since: nil, beans: [hijack], brews: [], favorites: []))
        XCTAssertTrue(bobView.beans.isEmpty)

        let aliceView = try await sync(app, token: alice.token, SyncRequest(since: nil, beans: [], brews: [], favorites: []))
        XCTAssertEqual(aliceView.beans.first?.name, "Punya Alice")
    }

    func testDeleteAccountRemovesData() async throws {
        let app = try await makeApp()
        defer { Task { try? await app.asyncShutdown() } }
        let auth = try await register(app)
        let bean = BeanDTO(name: "X", short: "X", roaster: "", roast: "light")
        _ = try await sync(app, token: auth.token, SyncRequest(since: nil, beans: [bean], brews: [], favorites: []))
        try await app.test(.DELETE, "v1/me", beforeRequest: { req in
            req.headers.bearerAuthorization = BearerAuthorization(token: auth.token)
        }, afterResponse: { res async in
            XCTAssertEqual(res.status, .noContent)
        })
        let count = try await Bean.query(on: app.db).count()
        XCTAssertEqual(count, 0)
        try await app.test(.GET, "v1/me", beforeRequest: { req in
            req.headers.bearerAuthorization = BearerAuthorization(token: auth.token)
        }, afterResponse: { res async in
            XCTAssertEqual(res.status, .unauthorized)
        })
    }
}
