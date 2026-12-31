import Vapor
import Fluent
import BrewShared

/// Entri buatan pengguna. Hanya dikembalikan untuk pemiliknya (permintaan yang login).
struct UserCatalogProvider: CatalogProvider {
    var name: String { "user" }
    var isEnabled: Bool { true }

    private func items(ctx: CatalogContext) async -> [CustomCatalogItemDTO] {
        guard let uid = ctx.userID else { return [] }
        do {
            return try await CustomCatalogItem.query(on: ctx.db)
                .filter(\.$user.$id == uid)
                .filter(\.$deletedAt == nil)
                .all()
                .compactMap { try? $0.toDTO() }
        } catch {
            ctx.logger.warning("Katalog pengguna gagal dibaca: \(error)")
            return []
        }
    }

    func gear(_ query: GearQuery, ctx: CatalogContext) async -> [GearCatalogEntryDTO] {
        await items(ctx: ctx).compactMap { item -> GearCatalogEntryDTO? in
            guard var g = item.gear else { return nil }
            g.id = "custom.\(item.id.uuidString.lowercased())"
            g.source = .user
            return g
        }
        .filter { CatalogFilter.matches($0, query) }
    }

    func beans(_ query: BeanQuery, ctx: CatalogContext) async -> [BeanCatalogEntryDTO] {
        await items(ctx: ctx).compactMap { item -> BeanCatalogEntryDTO? in
            guard var b = item.bean else { return nil }
            b.id = "custom.\(item.id.uuidString.lowercased())"
            b.source = .user
            return b
        }
        .filter { CatalogFilter.matches($0, query) }
    }
}
