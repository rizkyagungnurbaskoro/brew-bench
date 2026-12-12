import Foundation
import SwiftData
import BrewShared

/// Cache katalog di SwiftData. Seed bawaan app selalu ada sebagai cadangan; data server dan
/// entri pengguna ditambahkan di atasnya.
@Model
final class CatalogCacheEntry {
    @Attribute(.unique) var id: String = ""
    var kind: String = ""
    var source: String = CatalogSource.verified.rawValue
    /// "seed", "server", atau "user".
    var origin: String = "seed"
    var searchText: String = ""
    var payload: Data = Data()
    var lastUpdated: Date = Date()

    init(id: String, kind: String, source: String, origin: String, searchText: String, payload: Data, lastUpdated: Date) {
        self.id = id
        self.kind = kind
        self.source = source
        self.origin = origin
        self.searchText = searchText
        self.payload = payload
        self.lastUpdated = lastUpdated
    }
}

@MainActor
final class CatalogService: ObservableObject {
    @Published private(set) var isRefreshing = false
    /// true kalau percobaan terakhir ke server gagal (katalog tetap jalan dari cache dan seed).
    @Published private(set) var isOffline = false
    @Published private(set) var lastRefresh: Date?
    /// Ditambah setiap isi cache berubah supaya picker memuat ulang.
    @Published private(set) var revision = 0

    private var context: ModelContext?
    private weak var app: AppState?
    private weak var gearStore: GearStore?
    private let defaults = UserDefaults.standard

    private static let seedVersionKey = "catalog.seedVersion"
    private static let serverVersionKey = "catalog.serverVersion"
    private static let customSinceKey = "catalog.customSince"

    func attach(context: ModelContext, app: AppState, gearStore: GearStore) {
        self.context = context
        self.app = app
        self.gearStore = gearStore
        bootstrapSeed()
        GearShelf.bootstrapIfEmpty(context: context, store: gearStore, catalog: gear(kind: nil, query: ""))
        GearShelf.applyDefaults(context: context, store: gearStore)
    }

    // MARK: Seed bawaan

    static func bundledSeed() -> CatalogSeedDTO? {
        guard let url = Bundle.main.url(forResource: "catalog_seed", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? BrewJSON.makeDecoder().decode(CatalogSeedDTO.self, from: data)
    }

    private func bootstrapSeed() {
        guard let context, let seed = Self.bundledSeed() else { return }
        guard defaults.integer(forKey: Self.seedVersionKey) < seed.version || count(context) == 0 else { return }
        for e in seed.gear { upsert(gear: e, origin: "seed", in: context) }
        for b in seed.beans { upsert(bean: b, origin: "seed", in: context) }
        try? context.save()
        defaults.set(seed.version, forKey: Self.seedVersionKey)
        revision += 1
    }

    private func count(_ context: ModelContext) -> Int {
        (try? context.fetchCount(FetchDescriptor<CatalogCacheEntry>())) ?? 0
    }

    // MARK: Simpan ke cache

    func upsert(gear e: GearCatalogEntryDTO, origin: String, in context: ModelContext) {
        guard let data = try? BrewJSON.makeEncoder().encode(e) else { return }
        let text = [e.brand, e.model, e.kind.rawValue].joined(separator: " ")
        store(id: e.id, kind: e.kind.rawValue, source: e.source.rawValue, origin: origin, text: text, data: data, updated: e.lastUpdated, in: context)
    }

    func upsert(bean b: BeanCatalogEntryDTO, origin: String, in context: ModelContext) {
        guard let data = try? BrewJSON.makeEncoder().encode(b) else { return }
        let text = [b.roaster, b.name, b.country ?? "", b.region ?? "", b.process ?? "", b.variety ?? "",
                    b.roastLevel ?? "", b.tastingNotes.joined(separator: " ")].joined(separator: " ")
        store(id: b.id, kind: CatalogKind.bean.rawValue, source: b.source.rawValue, origin: origin, text: text, data: data, updated: b.lastUpdated, in: context)
    }

    private func store(id: String, kind: String, source: String, origin: String, text: String, data: Data, updated: Date, in context: ModelContext) {
        let key = id
        let existing = try? context.fetch(FetchDescriptor<CatalogCacheEntry>(predicate: #Predicate { $0.id == key })).first
        let normalized = Self.normalize(text)
        if let existing {
            // Seed tidak menimpa data server yang lebih baru.
            if origin == "seed" && existing.origin != "seed" && existing.lastUpdated >= updated { return }
            existing.kind = kind; existing.source = source; existing.origin = origin
            existing.searchText = normalized; existing.payload = data; existing.lastUpdated = updated
        } else {
            context.insert(CatalogCacheEntry(id: id, kind: kind, source: source, origin: origin, searchText: normalized,
                                             payload: data, lastUpdated: updated))
        }
    }

    static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    // MARK: Baca

    static func rank(_ s: CatalogSource) -> Int {
        switch s {
        case .user: return 0
        case .verified: return 1
        case .community: return 2
        }
    }

    func gear(kind: CatalogKind?, query: String) -> [GearCatalogEntryDTO] {
        guard let context else { return [] }
        let all = (try? context.fetch(FetchDescriptor<CatalogCacheEntry>())) ?? []
        let q = Self.normalize(query.trimmingCharacters(in: .whitespaces))
        return all.filter { $0.kind != CatalogKind.bean.rawValue && (kind == nil || $0.kind == kind?.rawValue) && (q.isEmpty || $0.searchText.contains(q)) }
            .compactMap { try? BrewJSON.makeDecoder().decode(GearCatalogEntryDTO.self, from: $0.payload) }
            .sorted { Self.rank($0.source) != Self.rank($1.source) ? Self.rank($0.source) < Self.rank($1.source)
                : $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    func cachedBeans(query: String, origin: String, process: String, roast: String) -> [BeanCatalogEntryDTO] {
        guard let context else { return [] }
        let all = (try? context.fetch(FetchDescriptor<CatalogCacheEntry>(predicate: #Predicate { $0.kind == "bean" }))) ?? []
        return all.compactMap { try? BrewJSON.makeDecoder().decode(BeanCatalogEntryDTO.self, from: $0.payload) }
            .filter { Self.matches($0, query: query, origin: origin, process: process, roast: roast) }
    }

    static func matches(_ b: BeanCatalogEntryDTO, query: String, origin: String, process: String, roast: String) -> Bool {
        func has(_ hay: String, _ needle: String) -> Bool {
            let n = normalize(needle.trimmingCharacters(in: .whitespaces))
            return n.isEmpty || normalize(hay).contains(n)
        }
        let text = [b.roaster, b.name, b.variety ?? "", b.tastingNotes.joined(separator: " ")].joined(separator: " ")
        return has(text, query) && has([b.country ?? "", b.region ?? ""].joined(separator: " "), origin)
            && has(b.process ?? "", process) && (roast.isEmpty || normalize(b.roastLevel ?? "") == normalize(roast))
    }

    /// Cari bean: cache lokal selalu dipakai; server ditanya kalau bisa. Tidak pernah memblokir.
    func searchBeans(query: String, origin: String, process: String, roast: String) async -> (items: [BeanCatalogEntryDTO], attributions: [String]) {
        var attributions: [String] = []
        if let app, let context {
            var params = [URLQueryItem(name: "per", value: "50")]
            for (k, v) in [("q", query), ("origin", origin), ("process", process), ("roast", roast)] where !v.isEmpty {
                params.append(URLQueryItem(name: k, value: v))
            }
            var comps = URLComponents()
            comps.queryItems = params
            let client = APIClient(baseURL: app.serverURL, token: app.token)
            do {
                let page: CatalogPage<BeanCatalogEntryDTO> = try await client.get("catalog/beans" + (comps.percentEncodedQuery.map { "?" + $0 } ?? ""))
                for b in page.items { upsert(bean: b, origin: b.source == .user ? "user" : "server", in: context) }
                try? context.save()
                attributions = page.attributions
                isOffline = false
            } catch {
                isOffline = true
            }
        }
        let items = cachedBeans(query: query, origin: origin, process: process, roast: roast)
            .sorted { Self.rank($0.source) != Self.rank($1.source) ? Self.rank($0.source) < Self.rank($1.source)
                : ($0.roaster + $0.name).localizedCaseInsensitiveCompare($1.roaster + $1.name) == .orderedAscending }
        if items.contains(where: { $0.attribution != nil }) {
            attributions = Array(Set(attributions + items.compactMap(\.attribution))).sorted()
        }
        return (items, attributions)
    }

    // MARK: Segarkan dari server

    /// Ambil versi katalog; kalau lebih baru dari yang tersimpan, unduh semua gear (berhalaman).
    /// Gagal jaringan tidak menghapus apa pun: seed dan cache terakhir tetap dipakai.
    func refresh() async {
        guard !BetaConfig.isBeta, let app, let context, !isRefreshing else { return }   // no local-server calls in a beta build
        isRefreshing = true
        defer { isRefreshing = false }
        let client = APIClient(baseURL: app.serverURL, token: app.token)
        do {
            let v: CatalogVersionDTO = try await client.get("catalog/version")
            if v.version > defaults.integer(forKey: Self.serverVersionKey) || app.isLoggedIn {
                var page = 1
                while page <= 20 {
                    let p: CatalogPage<GearCatalogEntryDTO> = try await client.get("catalog/gear?per=100&page=\(page)")
                    for e in p.items { upsert(gear: e, origin: e.source == .user ? "user" : "server", in: context) }
                    if !p.hasMore { break }
                    page += 1
                }
                try? context.save()
                defaults.set(v.version, forKey: Self.serverVersionKey)
            }
            await syncCustom()
            isOffline = false
            lastRefresh = Date()
            revision += 1
        } catch {
            isOffline = true
        }
    }

    // MARK: Entri buatan pengguna

    /// Kirim alat dan detail bean buatan sendiri ke akun, lalu terapkan yang datang dari perangkat lain.
    func syncCustom() async {
        guard let app, let context, let gearStore, let token = app.token else { return }
        let client = APIClient(baseURL: app.serverURL, token: token)
        let dirtyGear = ((try? context.fetch(FetchDescriptor<GearItem>(predicate: #Predicate { $0.isCustom && $0.needsSync }))) ?? [])
        let dirtyBeans = ((try? context.fetch(FetchDescriptor<Bean>(predicate: #Predicate { $0.detailsNeedSync }))) ?? [])
        var items: [CustomCatalogItemDTO] = dirtyGear.compactMap { g in
            guard let e = g.entry else { return nil }
            return CustomCatalogItemDTO(id: g.id, kind: g.kindValue, gear: e, updatedAt: g.updatedAt, deletedAt: g.deletedAt)
        }
        items += dirtyBeans.map { b in
            CustomCatalogItemDTO(id: b.id, kind: .bean, bean: b.catalogEntry(source: .user),
                                 updatedAt: b.detailsUpdatedAt ?? b.updatedAt, deletedAt: b.deletedAt)
        }
        let since = defaults.object(forKey: Self.customSinceKey) as? Date
        do {
            let res: CustomCatalogSyncResponse = try await client.post("catalog/custom/sync", body: CustomCatalogSyncRequest(since: since, items: items))
            let sent = Dictionary(items.map { ($0.id, $0.updatedAt) }, uniquingKeysWith: { a, _ in a })
            for g in dirtyGear where sent[g.id] == g.updatedAt { g.needsSync = false }
            for b in dirtyBeans where sent[b.id] == (b.detailsUpdatedAt ?? b.updatedAt) { b.detailsNeedSync = false }
            apply(res.items, in: context)
            try? context.save()
            defaults.set(res.serverTime, forKey: Self.customSinceKey)
            GearShelf.applyDefaults(context: context, store: gearStore)
            revision += 1
        } catch {
            // Coba lagi di sync berikutnya; data lokal tetap utuh.
        }
    }

    func apply(_ remote: [CustomCatalogItemDTO], in context: ModelContext) {
        for item in remote {
            if item.kind == .bean, let detail = item.bean {
                let id = item.id
                if let bean = try? context.fetch(FetchDescriptor<Bean>(predicate: #Predicate { $0.id == id })).first,
                   item.updatedAt > (bean.detailsUpdatedAt ?? .distantPast), !bean.detailsNeedSync {
                    bean.applyCatalog(detail)
                    bean.detailsUpdatedAt = item.updatedAt
                }
                var cached = detail
                cached.id = "custom.\(id.uuidString.lowercased())"
                cached.source = .user
                if item.deletedAt == nil { upsert(bean: cached, origin: "user", in: context) }
            } else if let e = item.gear {
                let id = item.id
                let existing = try? context.fetch(FetchDescriptor<GearItem>(predicate: #Predicate { $0.id == id })).first
                if let existing {
                    guard item.updatedAt > existing.updatedAt, !existing.needsSync else { continue }
                    existing.brand = e.brand
                    existing.model = e.model
                    existing.spec = try? BrewJSON.makeEncoder().encode(e)
                    existing.deletedAt = item.deletedAt
                    existing.updatedAt = item.updatedAt
                } else if item.deletedAt == nil {
                    let g = GearItem(entry: e, isCustom: true)
                    g.id = item.id
                    g.updatedAt = item.updatedAt
                    g.needsSync = false
                    context.insert(g)
                }
            }
        }
    }
}

extension Bean {
    /// Detail bean dalam bentuk entri katalog.
    func catalogEntry(source: CatalogSource) -> BeanCatalogEntryDTO {
        BeanCatalogEntryDTO(id: catalogID ?? "custom.\(id.uuidString.lowercased())", roaster: roaster, name: name,
                            country: origin, region: region, process: process, variety: variety, altitudeM: altitudeM,
                            roastLevel: roastLevel, tastingNotes: notes, certifications: certifications ?? [],
                            source: source, lastUpdated: detailsUpdatedAt ?? updatedAt)
    }

    /// Isi detail dari entri katalog (tanpa mengubah nama dan catatan yang sudah diisi pengguna).
    func applyCatalog(_ e: BeanCatalogEntryDTO) {
        if e.source != .user { catalogID = e.id }
        origin = e.country
        region = e.region
        process = e.process
        variety = e.variety
        altitudeM = e.altitudeM
        roastLevel = e.roastLevel
        certifications = e.certifications.isEmpty ? nil : e.certifications
        if let r = BeanRules.engineRoast(for: e.roastLevel) { roast = r }
    }

    /// Tandai detail berubah supaya ikut sync entri pribadi.
    func touchDetails() {
        detailsUpdatedAt = Date().roundedToMillis
        detailsNeedSync = true
    }
}
