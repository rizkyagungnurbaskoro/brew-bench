import Vapor
import Fluent
import BrewShared

final class Favorite: Model, @unchecked Sendable {
    static let schema = "favorites"

    @ID(key: .id) var id: UUID?
    @Parent(key: "user_id") var user: User
    @Field(key: "recipe_id") var recipeID: String
    @Field(key: "is_favorite") var isFavorite: Bool
    @Field(key: "updated_at") var updatedAt: Date
    @Field(key: "server_updated_at") var serverUpdatedAt: Date

    init() {}

    init(userID: UUID, dto: FavoriteDTO, serverTime: Date) {
        self.$user.id = userID
        self.recipeID = String(dto.recipeID.prefix(64))
        self.isFavorite = dto.isFavorite
        self.updatedAt = dto.updatedAt
        self.serverUpdatedAt = serverTime
    }

    func toDTO() -> FavoriteDTO {
        FavoriteDTO(recipeID: recipeID, isFavorite: isFavorite, updatedAt: updatedAt)
    }
}
