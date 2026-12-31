import Vapor
import Fluent
import Crypto
import BrewShared

extension CatalogVersionDTO: Content {}
extension CustomCatalogSyncRequest: Content {}
extension CustomCatalogSyncResponse: Content {}

/// Konfigurasi katalog yang dipasang saat configure (dan bisa diganti di tes).
struct CatalogServices: Sendable {
    var seed: CatalogSeedDTO
    var providers: [any CatalogProvider]
    var rateLimit: Int = 120
    var rateWindow: TimeInterval = 60

    var activeProviders: [any CatalogProvider] { providers.filter { $0.isEnabled } }
}

struct CatalogServicesKey: StorageKey { typealias Value = CatalogServices }

extension Application {
    var catalog: CatalogServices {
        get {
            guard let c = storage[CatalogServicesKey.self] else { fatalError("Katalog belum dikonfigurasi") }
            return c
        }
        set { storage[CatalogServicesKey.self] = newValue }
    }
}

/// /v1/catalog: gear dan bean dari beberapa penyedia, dengan paginasi, ETag, dan pembatas laju.
struct CatalogController: RouteCollection {
    static let maxCustomItems = 500

    func boot(routes: RoutesBuilder) throws {
        let catalog = routes.grouped("catalog").grouped(CatalogRateLimitMiddleware())
        let open = catalog.grouped(OptionalBearerMiddleware())
        open.get("version", use: version)
        open.get("gear", use: gear)
        open.get("beans", use: beans)
        catalog.grouped(BearerMiddleware()).post("custom", "sync", use: syncCustom)
    }

    @Sendable
    func version(req: Request) async throws -> Response {
        let c = req.application.catalog
        let dto = CatalogVersionDTO(version: c.seed.version, updatedAt: c.seed.updatedAt, gearCount: c.seed.gear.count,
                                    beanCount: c.seed.beans.count, providers: c.activeProviders.map(\.name))
        return try respond(req, dto, isPrivate: false)
    }

    @Sendable
    func gear(req: Request) async throws -> Response {
        let kindRaw = req.query[String.self, at: "type"]
        var kind: CatalogKind?
        if let kindRaw, !kindRaw.isEmpty {
            guard let k = CatalogKind(rawValue: kindRaw), k != .bean else {
                throw Abort(.badRequest, reason: "type harus salah satu: grinder, dripper, switch, scale, kettle, machine")
            }
            kind = k
        }
        let query = GearQuery(kind: kind, q: req.query[String.self, at: "q"])
        let ctx = context(req)
        var lists: [[GearCatalogEntryDTO]] = []
        for p in req.application.catalog.activeProviders { lists.append(await p.gear(query, ctx: ctx)) }
        let merged = CatalogMerge.gear(lists)
        return try respond(req, paginate(merged, req: req, attributions: []), isPrivate: ctx.userID != nil)
    }

    @Sendable
    func beans(req: Request) async throws -> Response {
        let query = BeanQuery(q: req.query[String.self, at: "q"], origin: req.query[String.self, at: "origin"],
                              process: req.query[String.self, at: "process"], roast: req.query[String.self, at: "roast"])
        let ctx = context(req)
        var lists: [[BeanCatalogEntryDTO]] = []
        var attributions: [String] = []
        for p in req.application.catalog.activeProviders {
            let found = await p.beans(query, ctx: ctx)
            if !found.isEmpty, let a = p.attribution { attributions.append(a) }
            lists.append(found)
        }
        let merged = CatalogMerge.beans(lists)
        return try respond(req, paginate(merged, req: req, attributions: attributions), isPrivate: ctx.userID != nil)
    }

    /// Sync entri buatan pengguna. Last-write-wins per `updatedAt`, hapus = soft delete.
    @Sendable
    func syncCustom(req: Request) async throws -> CustomCatalogSyncResponse {
        let user = try req.auth.require(User.self)
        let uid = try user.requireID()
        let input = try req.content.decode(CustomCatalogSyncRequest.self)
        guard input.items.count <= Self.maxCustomItems else {
            throw Abort(.payloadTooLarge, reason: "Terlalu banyak entri dalam satu sync")
        }
        let now = Date().roundedToMillis
        for dto in input.items {
            guard (dto.kind == .bean) == (dto.bean != nil), (dto.kind == .bean) || dto.gear != nil else {
                throw Abort(.badRequest, reason: "Isi entri tidak cocok dengan jenisnya")
            }
            if let existing = try await CustomCatalogItem.find(dto.id, on: req.db) {
                guard existing.$user.id == uid else { continue }
                if dto.updatedAt > existing.updatedAt {
                    try existing.apply(dto)
                    existing.serverUpdatedAt = now
                    try await existing.save(on: req.db)
                }
            } else {
                try await CustomCatalogItem(userID: uid, dto: dto, serverTime: now).create(on: req.db)
            }
        }
        var q = CustomCatalogItem.query(on: req.db).filter(\.$user.$id == uid)
        if let since = input.since { q = q.filter(\.$serverUpdatedAt >= since) }
        return CustomCatalogSyncResponse(serverTime: now, items: try await q.all().map { try $0.toDTO() })
    }

    // MARK: Helper

    private func context(_ req: Request) -> CatalogContext {
        CatalogContext(db: req.db, client: req.client, logger: req.logger, userID: req.auth.get(User.self)?.id)
    }

    private func paginate<T: Codable & Sendable>(_ all: [T], req: Request, attributions: [String]) -> CatalogPage<T> {
        let per = min(100, max(1, req.query[Int.self, at: "per"] ?? 50))
        let page = max(1, req.query[Int.self, at: "page"] ?? 1)
        let start = min(all.count, (page - 1) * per)
        let end = min(all.count, start + per)
        return CatalogPage(items: Array(all[start..<end]), page: page, per: per, total: all.count,
                           hasMore: end < all.count, attributions: attributions)
    }

    /// Respons JSON dengan ETag. Kalau If-None-Match cocok, balas 304 tanpa isi.
    private func respond<T: Encodable>(_ req: Request, _ value: T, isPrivate: Bool) throws -> Response {
        // Kunci diurutkan supaya isi yang sama selalu menghasilkan ETag yang sama.
        let encoder = BrewJSON.makeEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(value)
        let etag = "\"" + SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined() + "\""
        var headers = HTTPHeaders()
        headers.replaceOrAdd(name: .eTag, value: etag)
        headers.replaceOrAdd(name: .cacheControl, value: isPrivate ? "private, max-age=60" : "public, max-age=3600")
        if let match = req.headers.first(name: .ifNoneMatch), match == etag {
            return Response(status: .notModified, headers: headers)
        }
        headers.contentType = .json
        return Response(status: .ok, headers: headers, body: .init(data: data))
    }
}

/// Seperti BearerMiddleware, tapi permintaan tanpa token tetap boleh lewat sebagai anonim.
struct OptionalBearerMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: AsyncResponder) async throws -> Response {
        if let bearer = request.headers.bearerAuthorization {
            let hash = TokenTools.hash(bearer.token)
            if let token = try await UserToken.query(on: request.db).filter(\.$tokenHash == hash).first(),
               token.expiresAt > Date(),
               let user = try await User.find(token.$user.id, on: request.db) {
                request.auth.login(user)
            }
        }
        return try await next.respond(to: request)
    }
}

/// Pembatas laju per alamat IP untuk /v1/catalog (di memori, cukup untuk satu instance).
struct CatalogRateLimitMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: AsyncResponder) async throws -> Response {
        let c = request.application.catalog
        let key = request.headers.first(name: "X-Forwarded-For")?.split(separator: ",").first.map(String.init)
            ?? request.remoteAddress?.ipAddress ?? "unknown"
        let wait = await CatalogRateLimiter.shared.hit(key, limit: c.rateLimit, window: c.rateWindow)
        if let wait {
            var headers = HTTPHeaders()
            headers.replaceOrAdd(name: .retryAfter, value: String(Int(wait.rounded(.up))))
            throw Abort(.tooManyRequests, headers: headers, reason: "Terlalu banyak permintaan katalog, coba lagi sebentar")
        }
        return try await next.respond(to: request)
    }
}

actor CatalogRateLimiter {
    static let shared = CatalogRateLimiter()
    private var hits: [String: [Date]] = [:]

    /// nil kalau boleh lewat; kalau tidak, jumlah detik sampai boleh lagi.
    func hit(_ key: String, limit: Int, window: TimeInterval) -> TimeInterval? {
        let now = Date()
        var list = (hits[key] ?? []).filter { now.timeIntervalSince($0) < window }
        if list.count >= limit {
            hits[key] = list
            return window - now.timeIntervalSince(list[0])
        }
        list.append(now)
        hits[key] = list
        if hits.count > 10_000 { hits = hits.filter { !$0.value.isEmpty } }
        return nil
    }

    func reset() { hits.removeAll() }
}
