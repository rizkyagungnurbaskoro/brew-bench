import Vapor
import Fluent
import BrewShared

final class Brew: Model, @unchecked Sendable {
    static let schema = "brews"

    @ID(key: .id) var id: UUID?
    @Parent(key: "user_id") var user: User
    @Field(key: "recipe_id") var recipeID: String
    @Field(key: "recipe_name") var recipeName: String
    @Field(key: "dose") var dose: Double
    @Field(key: "roast") var roast: String
    @Field(key: "ratio") var ratio: Double
    @Field(key: "clicks") var clicks: Int
    @Field(key: "seconds") var seconds: Int
    @OptionalField(key: "bean_id") var beanID: UUID?
    @Field(key: "bean_name") var beanName: String
    @Field(key: "rating") var rating: Int
    @Field(key: "tags") var tags: [String]
    @Field(key: "note") var note: String
    @Field(key: "brewed_at") var brewedAt: Date
    @Field(key: "updated_at") var updatedAt: Date
    @OptionalField(key: "deleted_at") var deletedAt: Date?
    @Field(key: "server_updated_at") var serverUpdatedAt: Date

    init() {}

    init(userID: UUID, dto: BrewDTO, serverTime: Date) {
        self.id = dto.id
        self.$user.id = userID
        self.serverUpdatedAt = serverTime
        apply(dto)
    }

    func apply(_ dto: BrewDTO) {
        let d = Validation.brew(dto)
        recipeID = d.recipeID
        recipeName = d.recipeName
        dose = d.dose
        roast = d.roast
        ratio = d.ratio
        clicks = d.clicks
        seconds = d.seconds
        beanID = d.beanID
        beanName = d.beanName
        rating = d.rating
        tags = d.tags
        note = d.note
        brewedAt = d.brewedAt
        updatedAt = d.updatedAt
        deletedAt = d.deletedAt
    }

    func toDTO() throws -> BrewDTO {
        BrewDTO(id: try requireID(), recipeID: recipeID, recipeName: recipeName, dose: dose, roast: roast, ratio: ratio,
                clicks: clicks, seconds: seconds, beanID: beanID, beanName: beanName, rating: rating, tags: tags,
                note: note, brewedAt: brewedAt, updatedAt: updatedAt, deletedAt: deletedAt)
    }
}
