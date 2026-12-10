import Foundation
import SwiftData
import BrewShared

/// Moving existing Brew Bench history into BeanLog, only with the user's approval.
///
/// 1. `makeExport` reads the legacy store (read-only fetches; nothing is changed or marked)
///    and builds the same JSON the app's backup uses: `{app, exportedAt, beans, brews,
///    favorites}` with original UUIDs, millisecond dates, 1-5 ratings, tags and notes.
/// 2. `validate` sends it to BeanLog's dry run: a full report, nothing written.
/// 3. Only after explicit confirmation `commit` imports it atomically. Re-running is
///    idempotent on the source ids (no duplicate history); imported beans create no bags and
///    imported brews no stock deductions (BeanLog import contract, `docs/sync.md` §7).
/// Cancelling at any point before step 3 leaves both sides unchanged.
enum BLHistoryImport {
    struct Backup: Encodable {
        let app = "BrewBench"
        let exportedAt: Date
        let beans: [BeanDTO]
        let brews: [BrewDTO]
        let favorites: [FavoriteDTO]
    }

    struct Summary: Equatable {
        var beans: Int
        var brews: Int
        var favorites: Int
    }

    @MainActor
    static func makeExport(from legacy: ModelContext, now: Date = Date()) throws -> (Data, Summary) {
        let beans = try legacy.fetch(FetchDescriptor<Bean>()).filter { $0.deletedAt == nil }.map { $0.toDTO() }
        let brews = try legacy.fetch(FetchDescriptor<Brew>()).filter { $0.deletedAt == nil }.map { $0.toDTO() }
        let favs = try legacy.fetch(FetchDescriptor<FavoriteRecipe>()).filter { $0.isFavorite }.map { $0.toDTO() }
        let encoder = BrewJSON.makeEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Backup(exportedAt: now, beans: beans, brews: brews, favorites: favs))
        return (data, Summary(beans: beans.count, brews: brews.count, favorites: favs.count))
    }

    static func requestBody(export: Data, skipInvalid: Bool = false) throws -> Data {
        let exportJSON = try JSONDecoder().decode(JSONValue.self, from: export)
        let body: JSONValue = .object(["export": exportJSON, "options": .object(["skip_invalid": .bool(skipInvalid)])])
        return try BLJSON.encode(body)
    }

    struct Report: Equatable {
        var status: String
        var counts: [String: Int]
        var errors: [String]
        var warnings: [String]
        var canCommit: Bool

        init(_ json: JSONValue) {
            status = json["status"]?.stringValue ?? ""
            var c: [String: Int] = [:]
            if case .object(let o)? = json["counts"] { for (k, v) in o { c[k] = v.intValue ?? 0 } }
            counts = c
            func lines(_ key: String) -> [String] {
                guard case .array(let a)? = json[key] else { return [] }
                return a.map { "\($0["code"]?.stringValue ?? ""): \($0["detail"]?.stringValue ?? "")" }
            }
            errors = lines("errors")
            warnings = lines("warnings")
            if case .bool(let b)? = json["can_commit"] { canCommit = b } else { canCommit = errors.isEmpty }
        }
    }
}
