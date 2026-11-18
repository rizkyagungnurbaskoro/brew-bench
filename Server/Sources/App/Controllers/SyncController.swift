import Vapor
import Fluent
import BrewShared

extension SyncRequest: Content {}
extension SyncResponse: Content {}

/// Sync dua arah. Aturannya last-write-wins berdasarkan `updatedAt` dari klien.
/// Penghapusan memakai soft delete (`deletedAt`) supaya sampai ke semua perangkat.
struct SyncController: RouteCollection {
    static let maxItems = 1000

    func boot(routes: RoutesBuilder) throws {
        let protected = routes.grouped(BearerMiddleware())
        protected.post("sync", use: sync)
        protected.get("export", use: export)
    }

    @Sendable
    func sync(req: Request) async throws -> SyncResponse {
        let user = try req.auth.require(User.self)
        let uid = try user.requireID()
        let input = try req.content.decode(SyncRequest.self)
        guard input.beans.count <= Self.maxItems, input.brews.count <= Self.maxItems, input.favorites.count <= Self.maxItems else {
            throw Abort(.payloadTooLarge, reason: "Terlalu banyak data dalam satu sync")
        }
        let now = Date().roundedToMillis
        let db = req.db

        for dto in input.beans {
            if let existing = try await Bean.find(dto.id, on: db) {
                guard existing.$user.id == uid else { continue }
                if dto.updatedAt > existing.updatedAt {
                    existing.apply(dto)
                    existing.serverUpdatedAt = now
                    try await existing.save(on: db)
                }
            } else {
                try await Bean(userID: uid, dto: dto, serverTime: now).create(on: db)
            }
        }

        for dto in input.brews {
            if let existing = try await Brew.find(dto.id, on: db) {
                guard existing.$user.id == uid else { continue }
                if dto.updatedAt > existing.updatedAt {
                    existing.apply(dto)
                    existing.serverUpdatedAt = now
                    try await existing.save(on: db)
                }
            } else {
                try await Brew(userID: uid, dto: dto, serverTime: now).create(on: db)
            }
        }

        for dto in input.favorites {
            let key = String(dto.recipeID.prefix(64))
            if let existing = try await Favorite.query(on: db).filter(\.$user.$id == uid).filter(\.$recipeID == key).first() {
                if dto.updatedAt > existing.updatedAt {
                    existing.isFavorite = dto.isFavorite
                    existing.updatedAt = dto.updatedAt
                    existing.serverUpdatedAt = now
                    try await existing.save(on: db)
                }
            } else {
                try await Favorite(userID: uid, dto: dto, serverTime: now).create(on: db)
            }
        }

        return try await collect(userID: uid, since: input.since, serverTime: now, on: db)
    }

    /// Ekspor semua data (untuk backup dan pindah perangkat).
    @Sendable
    func export(req: Request) async throws -> SyncResponse {
        let user = try req.auth.require(User.self)
        return try await collect(userID: try user.requireID(), since: nil, serverTime: Date().roundedToMillis, on: req.db)
    }

    private func collect(userID: UUID, since: Date?, serverTime: Date, on db: Database) async throws -> SyncResponse {
        var beanQuery = Bean.query(on: db).filter(\.$user.$id == userID)
        var brewQuery = Brew.query(on: db).filter(\.$user.$id == userID)
        var favQuery = Favorite.query(on: db).filter(\.$user.$id == userID)
        if let since {
            beanQuery = beanQuery.filter(\.$serverUpdatedAt >= since)
            brewQuery = brewQuery.filter(\.$serverUpdatedAt >= since)
            favQuery = favQuery.filter(\.$serverUpdatedAt >= since)
        }
        let beans = try await beanQuery.all().map { try $0.toDTO() }
        let brews = try await brewQuery.all().map { try $0.toDTO() }
        let favs = try await favQuery.all().map { $0.toDTO() }
        return SyncResponse(serverTime: serverTime, beans: beans, brews: brews, favorites: favs)
    }
}
