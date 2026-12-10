import Vapor
import BrewShared

/// Adapter bean dari coffeeDB (https://www.coffeedb.pro/api). MATI secara default.
///
/// Syarat dari halaman API coffeeDB (dibaca 18 Nov 2026), yang harus dipenuhi sebelum diaktifkan:
/// - Gratis hanya untuk proyek non-komersial; pemakaian komersial butuh perjanjian.
/// - Wajib kredit: di mana pun pengguna melihat datanya, sebut coffeeDB dan tautkan coffeedb.pro.
/// - Boleh cache dan simpan; segarkan paling tidak tiap 30 hari dan hapus record yang sudah tidak ada.
/// - Dilarang menerbitkan ulang, menjual, atau membagikan dataset, atau membuat indeks pesaing.
/// - Gambar milik roaster: jangan di-host ulang secara publik (adapter ini tidak memakai gambar).
/// Kunci API dibaca dari env COFFEEDB_API_KEY dan tidak pernah dikirim ke app.
struct CoffeeDBProvider: CatalogProvider {
    struct Config: Sendable {
        var enabled: Bool
        var apiKey: String
        var baseURL: String = "https://www.coffeedb.pro/api"
        /// Batas umur cache sesuai syarat coffeeDB (maks 30 hari); dipakai 24 jam.
        var cacheTTL: TimeInterval = 60 * 60 * 24

        static func fromEnvironment() -> Config {
            let flag = (Environment.get("COFFEEDB_ENABLED") ?? "").lowercased()
            let key = Environment.get("COFFEEDB_API_KEY") ?? ""
            return Config(enabled: (flag == "1" || flag == "true") && !key.isEmpty, apiKey: key)
        }
    }

    static let attributionText = "Data bean dari coffeeDB (coffeedb.pro)"

    let config: Config
    let cache = CoffeeDBCache()

    var name: String { "coffeedb" }
    var isEnabled: Bool { config.enabled }
    var attribution: String? { Self.attributionText }

    func gear(_ query: GearQuery, ctx: CatalogContext) async -> [GearCatalogEntryDTO] { [] }

    func beans(_ query: BeanQuery, ctx: CatalogContext) async -> [BeanCatalogEntryDTO] {
        guard isEnabled else { return [] }
        // coffeeDB butuh minimal 2 huruf untuk pencarian; tanpa filter apa pun tidak perlu memanggil API.
        let q = query.q?.trimmingCharacters(in: .whitespaces) ?? ""
        if q.count < 2 && (query.origin ?? "").isEmpty && (query.process ?? "").isEmpty && (query.roast ?? "").isEmpty { return [] }

        let key = [q, query.origin ?? "", query.process ?? "", query.roast ?? ""].joined(separator: "|").lowercased()
        if let hit = await cache.get(key, ttl: config.cacheTTL) { return hit }

        do {
            var params: [String] = ["limit=50", "fields=" + Self.fields]
            if q.count >= 2 { params.append("search=" + Self.escape(q)) }
            if let o = query.origin?.trimmingCharacters(in: .whitespaces), o.count == 2 { params.append("country=" + o.lowercased()) }
            if let r = query.roast, !r.isEmpty { params.append("roast_level=" + Self.escape(r.lowercased())) }
            let processes = await processNames(ctx: ctx)
            if let p = query.process, !p.isEmpty,
               let id = processes.first(where: { CatalogFilter.contains($0.value, p) })?.key {
                params.append("process=" + Self.escape(id))
            }
            let res = try await ctx.client.get(URI(string: config.baseURL + "/v1/coffee-lots?" + params.joined(separator: "&"))) { req in
                req.headers.add(name: "X-API-Key", value: config.apiKey)
            }
            guard res.status == .ok else {
                ctx.logger.warning("coffeeDB membalas \(res.status.code)")
                return await cache.stale(key) ?? []
            }
            let page = try res.content.decode(LotPage.self, using: JSONDecoder())
            let now = Date().roundedToMillis
            let mapped = page.data.map { $0.toEntry(processes: processes, now: now) }
            await cache.put(key, mapped)
            return mapped
        } catch {
            ctx.logger.warning("coffeeDB gagal: \(error)")
            return await cache.stale(key) ?? []
        }
    }

    private func processNames(ctx: CatalogContext) async -> [String: String] {
        if let names = await cache.processes(ttl: config.cacheTTL) { return names }
        do {
            let res = try await ctx.client.get(URI(string: config.baseURL + "/v1/processing-methods?limit=200")) { req in
                req.headers.add(name: "X-API-Key", value: config.apiKey)
            }
            guard res.status == .ok else { return [:] }
            let list = try res.content.decode(RefPage.self, using: JSONDecoder())
            let map = Dictionary(list.data.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            await cache.putProcesses(map)
            return map
        } catch {
            ctx.logger.warning("coffeeDB processing-methods gagal: \(error)")
            return [:]
        }
    }

    private static let fields = "id,name,roaster_name,country_code,region,altitude_masl,process_id,roast_level,tasting_notes,coffeedb_url,updated_at"

    private static func escape(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+"))) ?? s
    }

    struct LotPage: Decodable { let data: [Lot] }
    struct RefPage: Decodable { let data: [Ref] }
    struct Ref: Decodable { let id: String; let name: String }

    struct Lot: Decodable {
        let id: String
        let name: String
        let roaster_name: String?
        let country_code: String?
        let region: String?
        let altitude_masl: Int?
        let process_id: String?
        let roast_level: String?
        let tasting_notes: [String]?
        let coffeedb_url: String?

        func toEntry(processes: [String: String], now: Date) -> BeanCatalogEntryDTO {
            BeanCatalogEntryDTO(id: "coffeedb.\(id)", roaster: roaster_name ?? "", name: name,
                                country: country_code?.uppercased(), region: region,
                                process: process_id.flatMap { processes[$0] }, altitudeM: altitude_masl,
                                roastLevel: roast_level, tastingNotes: tasting_notes ?? [],
                                source: .community, sourceURL: coffeedb_url ?? "https://www.coffeedb.pro",
                                attribution: CoffeeDBProvider.attributionText,
                                license: "coffeeDB API terms: non-commercial use with credit; no redistribution of the dataset",
                                lastUpdated: now)
        }
    }
}

/// Cache di memori. Menyimpan hasil terakhir yang berhasil supaya kegagalan provider tidak mengosongkan picker.
actor CoffeeDBCache {
    private var entries: [String: (Date, [BeanCatalogEntryDTO])] = [:]
    private var processMap: (Date, [String: String])?

    func get(_ key: String, ttl: TimeInterval) -> [BeanCatalogEntryDTO]? {
        guard let (at, items) = entries[key], Date().timeIntervalSince(at) < ttl else { return nil }
        return items
    }
    func stale(_ key: String) -> [BeanCatalogEntryDTO]? { entries[key]?.1 }
    func put(_ key: String, _ items: [BeanCatalogEntryDTO]) {
        if entries.count > 500 { entries.removeAll() }
        entries[key] = (Date(), items)
    }
    func processes(ttl: TimeInterval) -> [String: String]? {
        guard let (at, map) = processMap, Date().timeIntervalSince(at) < ttl else { return nil }
        return map
    }
    func putProcesses(_ map: [String: String]) { processMap = (Date(), map) }
}
