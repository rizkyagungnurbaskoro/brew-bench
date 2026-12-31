import Foundation
import SwiftData
import BrewShared

/// Bean di rak lo. Penghapusan memakai `deletedAt` supaya ikut tersinkron.
@Model
final class Bean {
    @Attribute(.unique) var id: UUID
    var name: String
    var short: String
    var roaster: String
    var roast: String
    var roastDate: Date?
    var notes: [String]
    var about: String
    var recipeIDs: [String]
    var tip: String
    var updatedAt: Date
    var deletedAt: Date?
    var needsSync: Bool

    // Detail katalog (tambahan, opsional supaya migrasi SwiftData aman). Tidak ikut BeanDTO;
    // disinkronkan lewat entri katalog pribadi (/v1/catalog/custom) dengan id yang sama.
    var catalogID: String? = nil
    var origin: String? = nil
    var region: String? = nil
    var process: String? = nil
    var variety: String? = nil
    var altitudeM: Int? = nil
    /// light, medium-light, medium, medium-dark, dark. `roast` tetap light/medium untuk engine.
    var roastLevel: String? = nil
    var certifications: [String]? = nil
    var detailsUpdatedAt: Date? = nil
    var detailsNeedSync: Bool = false

    init(id: UUID = UUID(), name: String, short: String = "", roaster: String = "", roast: String = "light",
         roastDate: Date? = nil, notes: [String] = [], about: String = "", recipeIDs: [String] = [], tip: String = "") {
        self.id = id
        self.name = name
        self.short = short.isEmpty ? String(name.prefix(18)) : short
        self.roaster = roaster
        self.roast = roast
        self.roastDate = roastDate
        self.notes = notes
        self.about = about
        self.recipeIDs = recipeIDs
        self.tip = tip
        self.updatedAt = Date().roundedToMillis
        self.deletedAt = nil
        self.needsSync = true
    }

    var roastKind: Roast { Roast(rawValue: roast) ?? .light }

    /// Umur sejak roast dalam hari, nil kalau tanggal roast tidak diisi.
    var ageDays: Int? {
        guard let d = roastDate else { return nil }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: d), to: Calendar.current.startOfDay(for: Date())).day ?? 0
        return days < 0 ? nil : days
    }

    var ageNote: String? {
        guard let a = ageDays else { return nil }
        let phase: String
        switch a {
        case ..<5: phase = "masih banyak gas, tunggu beberapa hari"
        case 5..<10: phase = "mulai enak"
        case 10...35: phase = "masa enak"
        default: phase = "mulai menurun"
        }
        return "\(a) hari setelah roast, \(phase)"
    }

    func touch() {
        updatedAt = Date().roundedToMillis
        needsSync = true
    }
}

@Model
final class Brew {
    @Attribute(.unique) var id: UUID
    var recipeID: String
    var recipeName: String
    var dose: Double
    var roast: String
    var ratio: Double
    var clicks: Int
    var seconds: Int
    var beanID: UUID?
    var beanName: String
    var rating: Int
    var tags: [String]
    var note: String
    var brewedAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var needsSync: Bool

    // Alat yang dipakai (tambahan, opsional). Tersimpan di HP ini saja; belum ikut BrewDTO.
    var grinderID: UUID? = nil
    var grinderName: String? = nil
    var dripperID: UUID? = nil
    var dripperName: String? = nil
    /// Dial-in: perubahan yang diterapkan untuk seduhan ini, suhu air, dan hasil espresso sebenarnya.
    var changeSummary: String? = nil
    var waterTempC: Double? = nil
    var actualYieldG: Double? = nil

    init(id: UUID = UUID(), recipeID: String, recipeName: String, dose: Double, roast: String, ratio: Double,
         clicks: Int, seconds: Int, beanID: UUID? = nil, beanName: String = "", rating: Int = 0,
         tags: [String] = [], note: String = "", brewedAt: Date = Date()) {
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
        self.brewedAt = brewedAt.roundedToMillis
        self.updatedAt = Date().roundedToMillis
        self.deletedAt = nil
        self.needsSync = true
    }

    func touch() {
        updatedAt = Date().roundedToMillis
        needsSync = true
    }
}

@Model
final class FavoriteRecipe {
    @Attribute(.unique) var recipeID: String
    var isFavorite: Bool
    var updatedAt: Date
    var needsSync: Bool

    init(recipeID: String, isFavorite: Bool) {
        self.recipeID = recipeID
        self.isFavorite = isFavorite
        self.updatedAt = Date().roundedToMillis
        self.needsSync = true
    }

    func touch() {
        updatedAt = Date().roundedToMillis
        needsSync = true
    }
}
