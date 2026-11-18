import Foundation
import BrewShared

/// Format tanggal roast di server: yyyy-MM-dd tanpa zona waktu.
enum DateOnly {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func string(_ d: Date?) -> String? { d.map { formatter.string(from: $0) } }
    static func date(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return formatter.date(from: s)
    }
}

extension Bean {
    func toDTO() -> BeanDTO {
        BeanDTO(id: id, name: name, short: short, roaster: roaster, roast: roast, roastDate: DateOnly.string(roastDate),
                notes: notes, about: about, recipeIDs: recipeIDs, tip: tip, updatedAt: updatedAt, deletedAt: deletedAt)
    }

    func apply(_ dto: BeanDTO) {
        name = dto.name
        short = dto.short
        roaster = dto.roaster
        roast = dto.roast
        roastDate = DateOnly.date(dto.roastDate)
        notes = dto.notes
        about = dto.about
        recipeIDs = dto.recipeIDs
        tip = dto.tip
        updatedAt = dto.updatedAt
        deletedAt = dto.deletedAt
        needsSync = false
    }

    convenience init(dto: BeanDTO) {
        self.init(id: dto.id, name: dto.name)
        apply(dto)
    }
}

extension Brew {
    func toDTO() -> BrewDTO {
        BrewDTO(id: id, recipeID: recipeID, recipeName: recipeName, dose: dose, roast: roast, ratio: ratio, clicks: clicks,
                seconds: seconds, beanID: beanID, beanName: beanName, rating: rating, tags: tags, note: note,
                brewedAt: brewedAt, updatedAt: updatedAt, deletedAt: deletedAt)
    }

    func apply(_ dto: BrewDTO) {
        recipeID = dto.recipeID
        recipeName = dto.recipeName
        dose = dto.dose
        roast = dto.roast
        ratio = dto.ratio
        clicks = dto.clicks
        seconds = dto.seconds
        beanID = dto.beanID
        beanName = dto.beanName
        rating = dto.rating
        tags = dto.tags
        note = dto.note
        brewedAt = dto.brewedAt
        updatedAt = dto.updatedAt
        deletedAt = dto.deletedAt
        needsSync = false
    }

    convenience init(dto: BrewDTO) {
        self.init(id: dto.id, recipeID: dto.recipeID, recipeName: dto.recipeName, dose: dto.dose, roast: dto.roast,
                  ratio: dto.ratio, clicks: dto.clicks, seconds: dto.seconds)
        apply(dto)
    }
}

extension FavoriteRecipe {
    func toDTO() -> FavoriteDTO {
        FavoriteDTO(recipeID: recipeID, isFavorite: isFavorite, updatedAt: updatedAt)
    }
}
