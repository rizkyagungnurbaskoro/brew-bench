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
