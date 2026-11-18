import Vapor
import Fluent
import Crypto
import BrewShared

enum TokenTools {
    static func newToken() -> String {
        let bytes = (0..<32).map { _ in UInt8.random(in: 0...255) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func hash(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static let lifetime: TimeInterval = 60 * 60 * 24 * 90
}

/// Mengecek header "Authorization: Bearer <token>" dan memasang User ke request.
struct BearerMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: AsyncResponder) async throws -> Response {
        guard let bearer = request.headers.bearerAuthorization else {
            throw Abort(.unauthorized, reason: "Belum login")
        }
        let hash = TokenTools.hash(bearer.token)
        guard let token = try await UserToken.query(on: request.db).filter(\.$tokenHash == hash).first(),
              token.expiresAt > Date(),
              let user = try await User.find(token.$user.id, on: request.db) else {
            throw Abort(.unauthorized, reason: "Sesi tidak valid atau sudah habis")
        }
        request.auth.login(user)
        return try await next.respond(to: request)
    }
}

/// Pembatas percobaan login per email (di memori, cukup untuk satu instance).
actor LoginLimiter {
    static let shared = LoginLimiter()
    private var attempts: [String: [Date]] = [:]
    private let window: TimeInterval = 600
    private let maxAttempts = 10

    func isBlocked(_ key: String) -> Bool {
        prune(key)
        return (attempts[key]?.count ?? 0) >= maxAttempts
    }
    func recordFailure(_ key: String) {
        prune(key)
        attempts[key, default: []].append(Date())
    }
    func reset(_ key: String) { attempts[key] = nil }

    private func prune(_ key: String) {
        let cutoff = Date().addingTimeInterval(-window)
        attempts[key] = attempts[key]?.filter { $0 > cutoff }
    }
}
