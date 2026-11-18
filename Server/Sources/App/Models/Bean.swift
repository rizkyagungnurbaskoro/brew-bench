import Vapor
import Fluent
import BrewShared

final class Bean: Model, @unchecked Sendable {
    static let schema = "beans"

    /// ID dibuat oleh klien supaya data offline bisa dibuat tanpa server.
    @ID(key: .id) var id: UUID?
    @Parent(key: "user_id") var user: User
    @Field(key: "name") var name: String
    @Field(key: "short") var short: String
    @Field(key: "roaster") var roaster: String
    @Field(key: "roast") var roast: String
    @OptionalField(key: "roast_date") var roastDate: String?
    @Field(key: "notes") var notes: [String]
    @Field(key: "about") var about: String
    @Field(key: "recipe_ids") var recipeIDs: [String]
    @Field(key: "tip") var tip: String
    /// Jam dari klien, dipakai untuk menentukan siapa yang menang saat konflik.
    @Field(key: "updated_at") var updatedAt: Date
    @OptionalField(key: "deleted_at") var deletedAt: Date?
    /// Jam server, dipakai untuk menentukan perubahan apa yang harus dikirim ke klien.
    @Field(key: "server_updated_at") var serverUpdatedAt: Date

    init() {}

    init(userID: UUID, dto: BeanDTO, serverTime: Date) {
        self.id = dto.id
        self.$user.id = userID
        self.serverUpdatedAt = serverTime
        apply(dto)
    }

    func apply(_ dto: BeanDTO) {
        let d = Validation.bean(dto)
        name = d.name
        short = d.short
        roaster = d.roaster
        roast = d.roast
        roastDate = d.roastDate
        notes = d.notes
        about = d.about
        recipeIDs = d.recipeIDs
        tip = d.tip
        updatedAt = d.updatedAt
        deletedAt = d.deletedAt
    }

    func toDTO() throws -> BeanDTO {
        BeanDTO(id: try requireID(), name: name, short: short, roaster: roaster, roast: roast, roastDate: roastDate,
                notes: notes, about: about, recipeIDs: recipeIDs, tip: tip, updatedAt: updatedAt, deletedAt: deletedAt)
    }
}
