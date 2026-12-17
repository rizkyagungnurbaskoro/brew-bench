import Foundation

/// Typed calls of the sync contract v1. Every call goes through `BLAuthSession`, so it is
/// authenticated, origin-bound and refresh-safe.
protocol BLSyncAPI: AnyObject {
    func meta() async throws -> BLMeta
    func changes(cursor: String?, limit: Int) async throws -> BLChangePage
    func operations(_ batch: BLOperationBatch) async throws -> BLOperationBatchResult
    func ack(deviceID: String, cursor: String) async throws
    func bagOptions(observationID: String) async throws -> [BLBagOption]
    func validateImport(_ body: Data) async throws -> JSONValue
    func commitImport(_ body: Data) async throws -> JSONValue
}

final class BLAPI: BLSyncAPI {
    let session: BLAuthSession

    init(session: BLAuthSession) { self.session = session }

    private func call<T: Decodable>(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
                                    limit: Int = BLContract.maxSyncRequestBytes, as: T.Type) async throws -> T {
        if let body, body.count > limit { throw BLError.tooLarge }
        let (data, r) = try await session.send(method, path, query: query, body: body)
        guard (200..<300).contains(r.statusCode) else { throw BLHTTP.failure(data, r) }
        do { return try BLJSON.decoder.decode(T.self, from: data) } catch { throw BLError.decoding }
    }

    func meta() async throws -> BLMeta {
        let m = try await call("GET", "/api/v1/sync/meta", as: BLMeta.self)
        guard m.contractVersion == BLContract.version, m.recipeEngine == BLContract.engineFamily else { throw BLError.contractUnsupported }
        return m
    }

    func changes(cursor: String?, limit: Int) async throws -> BLChangePage {
        var q = [URLQueryItem(name: "limit", value: String(min(max(limit, 1), BLContract.maxPageSize)))]
        if let cursor { q.append(URLQueryItem(name: "cursor", value: cursor)) }
        return try await call("GET", "/api/v1/sync/changes", query: q, as: BLChangePage.self)
    }

    func operations(_ batch: BLOperationBatch) async throws -> BLOperationBatchResult {
        try await call("POST", "/api/v1/sync/operations", body: BLJSON.encode(batch), as: BLOperationBatchResult.self)
    }

    func ack(deviceID: String, cursor: String) async throws {
        _ = try await call("POST", "/api/v1/sync/ack", body: BLJSON.encode(BLAck(deviceID: deviceID, cursor: cursor)), as: JSONValue.self)
    }

    func bagOptions(observationID: String) async throws -> [BLBagOption] {
        try await call("GET", "/api/v1/brew-observations/\(observationID)/bag-options", as: [BLBagOption].self)
    }

    func validateImport(_ body: Data) async throws -> JSONValue {
        try await call("POST", "/api/v1/imports/brewbench/validate", body: body, limit: BLContract.maxImportRequestBytes, as: JSONValue.self)
    }

    func commitImport(_ body: Data) async throws -> JSONValue {
        try await call("POST", "/api/v1/imports/brewbench", body: body, limit: BLContract.maxImportRequestBytes, as: JSONValue.self)
    }
}

// MARK: - Beta account endpoints (docs/contracts/beta-account-api.md in the BeanLog repository)

/// Result of a feedback submission.
struct BLFeedbackReceipt: Decodable { let id: String }

extension BLAPI {
    /// `DELETE /api/v1/account` with the current password: permanent, 204 on success.
    /// A wrong password is a 422 (`password_incorrect`) and nothing is deleted.
    func deleteAccount(password: String) async throws {
        struct Body: Encodable { let password: String }
        let (data, r) = try await session.send("DELETE", "/api/v1/account", body: try JSONEncoder().encode(Body(password: password)))
        guard r.statusCode == 204 else { throw BLHTTP.failure(data, r) }
    }

    /// `GET /api/v1/account/export`: the JSON document (`beanlog-export-v1`), as received.
    func exportAccount() async throws -> Data {
        let (data, r) = try await session.send("GET", "/api/v1/account/export")
        guard r.statusCode == 200 else { throw BLHTTP.failure(data, r) }
        return data
    }

    /// `POST /api/v1/feedback` (kind: bug, idea or other). Only the user's own text and app facts.
    func submitFeedback(kind: String, message: String, appVersion: String, platform: String) async throws -> BLFeedbackReceipt {
        struct Body: Encodable { let kind: String; let message: String; let app = "ios"; let appVersion: String; let platform: String
            enum CodingKeys: String, CodingKey { case kind, message, app, appVersion = "app_version", platform } }
        let body = try JSONEncoder().encode(Body(kind: kind, message: message, appVersion: appVersion, platform: platform))
        let (data, r) = try await session.send("POST", "/api/v1/feedback", body: body)
        guard r.statusCode == 201 else { throw BLHTTP.failure(data, r) }
        guard let receipt = try? JSONDecoder().decode(BLFeedbackReceipt.self, from: data) else { throw BLError.decoding }
        return receipt
    }
}

extension BLAuthAPI {
    /// `POST /api/v1/auth/recovery/redeem`: operator-issued one-time code and a new password.
    /// 204 on success (every session of the account is then revoked: sign in again).
    static func redeemRecovery(server: BLServer, token: String, newPassword: String, transport: BLHTTPTransport) async throws {
        struct Body: Encodable { let token: String; let newPassword: String
            enum CodingKeys: String, CodingKey { case token, newPassword = "new_password" } }
        let body = try JSONEncoder().encode(Body(token: token.trimmingCharacters(in: .whitespacesAndNewlines), newPassword: newPassword))
        let (data, r) = try await transport.send(BLHTTP.request("POST", server.url("/api/v1/auth/recovery/redeem"), body: body, bearer: nil))
        switch r.statusCode {
        case 204: return
        case 429: throw BLError.throttled(retryAfter: BLHTTP.retryAfter(r))
        case 422:
            throw BLHTTP.failure(data, r)   // a password-policy refusal carries its field code; the token is not spent
        default: throw BLHTTP.failure(data, r)
        }
    }
}

