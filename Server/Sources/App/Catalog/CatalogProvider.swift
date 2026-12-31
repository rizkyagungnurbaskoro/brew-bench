import Vapor
import Fluent
import BrewShared

struct GearQuery: Sendable {
    var kind: CatalogKind?
    var q: String?
}

struct BeanQuery: Sendable {
    var q: String?
    var origin: String?
    var process: String?
    var roast: String?
}

/// Konteks satu permintaan katalog. `userID` hanya ada kalau pengguna login.
struct CatalogContext: Sendable {
    let db: Database
    let client: Client
    let logger: Logger
    let userID: UUID?
}

/// Satu sumber data katalog. Penyedia yang gagal tidak boleh menggagalkan permintaan:
/// kembalikan data cache terakhir atau array kosong, lalu catat di log.
protocol CatalogProvider: Sendable {
    var name: String { get }
    var isEnabled: Bool { get }
    func gear(_ query: GearQuery, ctx: CatalogContext) async -> [GearCatalogEntryDTO]
    func beans(_ query: BeanQuery, ctx: CatalogContext) async -> [BeanCatalogEntryDTO]
    /// Atribusi yang wajib tampil kalau data penyedia ini dipakai.
    var attribution: String? { get }
}

extension CatalogProvider {
    var attribution: String? { nil }
}

/// Aturan gabung: id sama hanya muncul sekali, entri pengguna menang atas kurasi, kurasi menang atas komunitas.
/// Urutan hasil: punya pengguna dulu, lalu verified, lalu community; di dalamnya urut nama.
enum CatalogMerge {
    static func rank(_ s: CatalogSource) -> Int {
        switch s {
        case .user: return 0
        case .verified: return 1
        case .community: return 2
        }
    }

    static func gear(_ lists: [[GearCatalogEntryDTO]]) -> [GearCatalogEntryDTO] {
        var best: [String: GearCatalogEntryDTO] = [:]
        for e in lists.flatMap({ $0 }) {
            if let cur = best[e.id], rank(cur.source) <= rank(e.source) { continue }
            best[e.id] = e
        }
        return best.values.sorted {
            rank($0.source) != rank($1.source) ? rank($0.source) < rank($1.source)
                : $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    static func beans(_ lists: [[BeanCatalogEntryDTO]]) -> [BeanCatalogEntryDTO] {
        var best: [String: BeanCatalogEntryDTO] = [:]
        for e in lists.flatMap({ $0 }) {
            if let cur = best[e.id], rank(cur.source) <= rank(e.source) { continue }
            best[e.id] = e
        }
        return best.values.sorted {
            rank($0.source) != rank($1.source) ? rank($0.source) < rank($1.source)
                : ($0.roaster + $0.name).localizedCaseInsensitiveCompare($1.roaster + $1.name) == .orderedAscending
        }
    }
}

enum CatalogFilter {
    static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
    }

    static func contains(_ haystack: String?, _ needle: String?) -> Bool {
        guard let needle, !normalize(needle).isEmpty else { return true }
        guard let haystack else { return false }
        return normalize(haystack).contains(normalize(needle))
    }

    static func matches(_ e: GearCatalogEntryDTO, _ q: GearQuery) -> Bool {
        if let k = q.kind, e.kind != k { return false }
        return contains(e.brand + " " + e.model, q.q)
    }

    static func matches(_ e: BeanCatalogEntryDTO, _ q: BeanQuery) -> Bool {
        let text = [e.roaster, e.name, e.variety ?? "", e.tastingNotes.joined(separator: " ")].joined(separator: " ")
        guard contains(text, q.q) else { return false }
        guard contains([e.country, e.region].compactMap { $0 }.joined(separator: " "), q.origin) else { return false }
        guard contains(e.process, q.process) else { return false }
        if let r = q.roast, !normalize(r).isEmpty {
            guard let level = e.roastLevel, normalize(level) == normalize(r) else { return false }
        }
        return true
    }
}
