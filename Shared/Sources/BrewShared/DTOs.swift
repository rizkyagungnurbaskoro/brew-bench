import Foundation

// MARK: - Auth

public struct AuthRequest: Codable, Sendable {
    public var email: String
    public var password: String
    public init(email: String, password: String) {
        self.email = email
        self.password = password
    }
}

public struct UserDTO: Codable, Sendable, Equatable {
    public var id: UUID
    public var email: String
    public init(id: UUID, email: String) {
        self.id = id
        self.email = email
    }
}

public struct AuthResponse: Codable, Sendable {
    public var token: String
    public var user: UserDTO
    public init(token: String, user: UserDTO) {
        self.token = token
        self.user = user
    }
}

// MARK: - Data yang disinkronkan

/// Bean. `deletedAt != nil` berarti sudah dihapus (soft delete) supaya perangkat lain ikut menghapus.
public struct BeanDTO: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var short: String
    public var roaster: String
    /// "light" atau "medium"
    public var roast: String
    /// Format yyyy-MM-dd, boleh kosong.
    public var roastDate: String?
    public var notes: [String]
    public var about: String
    public var recipeIDs: [String]
    public var tip: String
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(id: UUID = UUID(), name: String, short: String, roaster: String, roast: String, roastDate: String? = nil,
                notes: [String] = [], about: String = "", recipeIDs: [String] = [], tip: String = "",
                updatedAt: Date = Date(), deletedAt: Date? = nil) {
        self.id = id
        self.name = name
        self.short = short
        self.roaster = roaster
        self.roast = roast
        self.roastDate = roastDate
        self.notes = notes
        self.about = about
        self.recipeIDs = recipeIDs
        self.tip = tip
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}

/// Satu catatan brew di Jurnal.
public struct BrewDTO: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var recipeID: String
    public var recipeName: String
    public var dose: Double
    public var roast: String
    public var ratio: Double
    public var clicks: Int
    public var seconds: Int
    public var beanID: UUID?
    public var beanName: String
    /// 0 sampai 5, 0 artinya belum dinilai.
    public var rating: Int
    public var tags: [String]
    public var note: String
    public var brewedAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(id: UUID = UUID(), recipeID: String, recipeName: String, dose: Double, roast: String, ratio: Double,
                clicks: Int, seconds: Int, beanID: UUID? = nil, beanName: String = "", rating: Int = 0,
                tags: [String] = [], note: String = "", brewedAt: Date = Date(), updatedAt: Date = Date(), deletedAt: Date? = nil) {
        self.id = id
        self.recipeID = recipeID
        self.recipeName = recipeName
        self.dose = dose
        self.roast = roast
        self.ratio = ratio
        self.clicks = clicks
        self.seconds = seconds
        self.beanID = beanID
        self.beanName = beanName
        self.rating = rating
        self.tags = tags
        self.note = note
        self.brewedAt = brewedAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}

/// Status favorit satu resep. Kuncinya recipeID.
public struct FavoriteDTO: Codable, Sendable, Equatable {
    public var recipeID: String
    public var isFavorite: Bool
    public var updatedAt: Date
    public init(recipeID: String, isFavorite: Bool, updatedAt: Date = Date()) {
        self.recipeID = recipeID
        self.isFavorite = isFavorite
        self.updatedAt = updatedAt
    }
}

// MARK: - Sync

public struct SyncRequest: Codable, Sendable {
    /// `serverTime` dari sync sebelumnya. nil berarti ambil semuanya.
    public var since: Date?
    public var beans: [BeanDTO]
    public var brews: [BrewDTO]
    public var favorites: [FavoriteDTO]
    public init(since: Date?, beans: [BeanDTO], brews: [BrewDTO], favorites: [FavoriteDTO]) {
        self.since = since
        self.beans = beans
        self.brews = brews
        self.favorites = favorites
    }
}

public struct SyncResponse: Codable, Sendable {
    public var serverTime: Date
    public var beans: [BeanDTO]
    public var brews: [BrewDTO]
    public var favorites: [FavoriteDTO]
    public init(serverTime: Date, beans: [BeanDTO], brews: [BrewDTO], favorites: [FavoriteDTO]) {
        self.serverTime = serverTime
        self.beans = beans
        self.brews = brews
        self.favorites = favorites
    }
}

// MARK: - Engine resep

public struct EngineDTO: Codable, Sendable {
    public var version: Int
    public var script: String
    public init(version: Int, script: String) {
        self.version = version
        self.script = script
    }
}

public struct ErrorBody: Codable, Sendable {
    public var error: Bool
    public var reason: String
    public init(error: Bool, reason: String) {
        self.error = error
        self.reason = reason
    }
}
