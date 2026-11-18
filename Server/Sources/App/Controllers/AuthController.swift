import Vapor
import Fluent
import BrewShared

extension AuthRequest: Content {}
extension AuthResponse: Content {}
extension UserDTO: Content {}

struct AuthController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let auth = routes.grouped("auth")
        auth.post("register", use: register)
        auth.post("login", use: login)

        let protected = routes.grouped(BearerMiddleware())
        protected.post("auth", "logout", use: logout)
        protected.get("me", use: me)
        protected.delete("me", use: deleteAccount)
    }

    private func issueToken(for user: User, on req: Request) async throws -> AuthResponse {
        let token = TokenTools.newToken()
        let row = UserToken(userID: try user.requireID(), tokenHash: TokenTools.hash(token),
                            expiresAt: Date().addingTimeInterval(TokenTools.lifetime))
        try await row.save(on: req.db)
        return AuthResponse(token: token, user: try user.toDTO())
    }

    @Sendable
    func register(req: Request) async throws -> AuthResponse {
        let body = try req.content.decode(AuthRequest.self)
        guard let email = Validation.email(body.email) else {
            throw Abort(.badRequest, reason: "Email tidak valid")
        }
        guard body.password.count >= 8, body.password.count <= 128 else {
            throw Abort(.badRequest, reason: "Password harus 8 sampai 128 karakter")
        }
        if try await User.query(on: req.db).filter(\.$email == email).first() != nil {
            throw Abort(.conflict, reason: "Email sudah terdaftar")
        }
        let user = User(email: email, passwordHash: try Bcrypt.hash(body.password))
        try await user.save(on: req.db)
        return try await issueToken(for: user, on: req)
    }

    @Sendable
    func login(req: Request) async throws -> AuthResponse {
        let body = try req.content.decode(AuthRequest.self)
        let email = body.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if await LoginLimiter.shared.isBlocked(email) {
            throw Abort(.tooManyRequests, reason: "Terlalu banyak percobaan. Coba lagi beberapa menit lagi.")
        }
        guard let user = try await User.query(on: req.db).filter(\.$email == email).first(),
              (try? Bcrypt.verify(body.password, created: user.passwordHash)) == true else {
            await LoginLimiter.shared.recordFailure(email)
            throw Abort(.unauthorized, reason: "Email atau password salah")
        }
        await LoginLimiter.shared.reset(email)
        return try await issueToken(for: user, on: req)
    }

    @Sendable
    func logout(req: Request) async throws -> HTTPStatus {
        guard let bearer = req.headers.bearerAuthorization else { return .noContent }
        let hash = TokenTools.hash(bearer.token)
        try await UserToken.query(on: req.db).filter(\.$tokenHash == hash).delete()
        return .noContent
    }

    @Sendable
    func me(req: Request) async throws -> UserDTO {
        try req.auth.require(User.self).toDTO()
    }

    /// Hapus akun dan semua datanya. Wajib ada di app iOS yang punya akun.
    @Sendable
    func deleteAccount(req: Request) async throws -> HTTPStatus {
        let user = try req.auth.require(User.self)
        let uid = try user.requireID()
        try await Bean.query(on: req.db).filter(\.$user.$id == uid).delete()
        try await Brew.query(on: req.db).filter(\.$user.$id == uid).delete()
        try await Favorite.query(on: req.db).filter(\.$user.$id == uid).delete()
        try await UserToken.query(on: req.db).filter(\.$user.$id == uid).delete()
        try await user.delete(on: req.db)
        return .noContent
    }
}
