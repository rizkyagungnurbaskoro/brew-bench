import Vapor
import Fluent
import BrewShared

/// Alat atau bean buatan pengguna, privat per akun. Isinya disimpan sebagai JSON DTO
/// supaya field spesifikasi baru tidak butuh migrasi tabel.
final class CustomCatalogItem: Model, @unchecked Sendable {
    static let schema = "custom_catalog_items"

    @ID(custom: "id", generatedBy: .user) var id: UUID?
    @Parent(key: "user_id") var user: User
    @Field(key: "kind") var kind: String
    @Field(key: "payload") var payload: String
    @Field(key: "updated_at") var updatedAt: Date
    @OptionalField(key: "deleted_at") var deletedAt: Date?
    @Field(key: "server_updated_at") var serverUpdatedAt: Date

    init() {}

    init(userID: UUID, dto: CustomCatalogItemDTO, serverTime: Date) throws {
        id = dto.id
        $user.id = userID
        serverUpdatedAt = serverTime
        try apply(dto)
    }

    func apply(_ dto: CustomCatalogItemDTO) throws {
        kind = dto.kind.rawValue
        let data = try BrewJSON.makeEncoder().encode(Payload(gear: dto.gear, bean: dto.bean))
        payload = String(decoding: data, as: UTF8.self)
        updatedAt = dto.updatedAt.roundedToMillis
        deletedAt = dto.deletedAt?.roundedToMillis
    }

    func toDTO() throws -> CustomCatalogItemDTO {
        let p = try BrewJSON.makeDecoder().decode(Payload.self, from: Data(payload.utf8))
        return CustomCatalogItemDTO(id: try requireID(), kind: CatalogKind(rawValue: kind) ?? .grinder,
                                    gear: p.gear, bean: p.bean, updatedAt: updatedAt, deletedAt: deletedAt)
    }

    struct Payload: Codable {
        var gear: GearCatalogEntryDTO?
        var bean: BeanCatalogEntryDTO?
    }
}

struct CreateCustomCatalogItem: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema("custom_catalog_items")
            .field("id", .uuid, .identifier(auto: false))
            .field("user_id", .uuid, .required, .references("users", "id", onDelete: .cascade))
            .field("kind", .string, .required)
            .field("payload", .string, .required)
            .field("updated_at", .datetime, .required)
            .field("deleted_at", .datetime)
            .field("server_updated_at", .datetime, .required)
            .create()
    }
    func revert(on db: Database) async throws { try await db.schema("custom_catalog_items").delete() }
}
