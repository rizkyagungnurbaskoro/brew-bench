import Foundation
import SwiftUI

enum AppTab: Hashable { case home, recipes, beans, learn, journal }

struct RecipeRoute: Hashable { let id: String }

enum RecipeFilter: String, CaseIterable {
    case all, v60, esp, iced, exp, fav
    var title: String {
        switch self {
        case .all: return "Semua"
        case .v60: return "V60 dan Switch"
        case .esp: return "Espresso"
        case .iced: return "Dingin"
        case .exp: return "Eksperimen"
        case .fav: return "Favorit ★"
        }
    }
}

@MainActor
final class Router: ObservableObject {
    @Published var tab: AppTab = .home
    @Published var recipePath: [RecipeRoute] = []

    func openRecipe(_ id: String) {
        recipePath = [RecipeRoute(id: id)]
        tab = .recipes
    }
}

/// Pilihan yang diingat antar sesi: dosis, roast, kekuatan, rasio, bean hari ini, dan akun.
@MainActor
final class AppState: ObservableObject {
    private let d = UserDefaults.standard

    @Published var dose: Int { didSet { d.set(dose, forKey: "dose") } }
    @Published var roast: Roast { didSet { d.set(roast.rawValue, forKey: "roast") } }
    /// Mengubah kekuatan membatalkan rasio manual V60, sama seperti versi web.
    @Published var strength: Strength { didSet { d.set(strength.rawValue, forKey: "strength"); if strength != oldValue { ratio = nil } } }
    /// Override rasio untuk V60 dan Switch. nil berarti otomatis.
    @Published var ratio: Double? { didSet { d.set(ratio ?? 0, forKey: "ratio") } }
    /// Override rasio untuk espresso. nil berarti otomatis.
    @Published var espRatio: Double? { didSet { d.set(espRatio ?? 0, forKey: "espRatio") } }
    @Published var todayBeanID: String? { didSet { d.set(todayBeanID, forKey: "todayBean") } }
    @Published var filter: RecipeFilter { didSet { d.set(filter.rawValue, forKey: "filter") } }
    @Published var displayName: String { didSet { d.set(displayName, forKey: "displayName") } }
    @Published var serverURL: String { didSet { d.set(serverURL, forKey: "serverURL") } }
    @Published var userEmail: String? { didSet { d.set(userEmail, forKey: "userEmail") } }
    @Published var lastSync: Date? { didSet { d.set(lastSync, forKey: "lastSync") } }
    @Published private(set) var token: String?

    init() {
        let dose = d.integer(forKey: "dose")
        self.dose = (10...30).contains(dose) ? dose : 20
        self.roast = Roast(rawValue: d.string(forKey: "roast") ?? "") ?? .light
        self.strength = Strength(rawValue: d.string(forKey: "strength") ?? "") ?? .pas
        let r = d.double(forKey: "ratio")
        self.ratio = (13...18).contains(r) ? r : nil
        let er = d.double(forKey: "espRatio")
        self.espRatio = (1...3.5).contains(er) ? er : nil
        self.todayBeanID = d.string(forKey: "todayBean")
        self.filter = RecipeFilter(rawValue: d.string(forKey: "filter") ?? "") ?? .all
        self.displayName = d.string(forKey: "displayName") ?? "Kiigung"
        self.serverURL = d.string(forKey: "serverURL") ?? "http://localhost:8080"
        self.userEmail = d.string(forKey: "userEmail")
        self.lastSync = d.object(forKey: "lastSync") as? Date
        self.token = Keychain.get("token")
    }

    var isLoggedIn: Bool { token != nil }

    func setSession(token: String, email: String) {
        Keychain.set(token, for: "token")
        self.token = token
        self.userEmail = email
    }

    func clearSession() {
        Keychain.delete("token")
        token = nil
        userEmail = nil
        lastSync = nil
    }

    // MARK: Rasio

    func ratioOverride(for r: RecipeSummary) -> Double? {
        if r.isEspresso { return espRatio }
        if r.fixedRatio { return nil }
        return ratio
    }

    func effectiveRatio(for r: RecipeSummary) -> Double {
        if let o = ratioOverride(for: r) { return o }
        return r.isEspresso ? r.baseRatio : r.baseRatio + strength.ratioShift
    }

    func setRatio(_ value: Double?, for r: RecipeSummary) {
        if r.isEspresso { espRatio = value } else if !r.fixedRatio { ratio = value }
    }

    // MARK: Geseran klik per resep dan roast

    private func offsetKey(_ id: String) -> String { "clickOffset.\(id).\(roast.rawValue)" }

    func clickOffset(for id: String) -> Int { d.integer(forKey: offsetKey(id)) }

    func setClickOffset(_ value: Int, for id: String) {
        objectWillChange.send()
        d.set(value, forKey: offsetKey(id))
    }

    // MARK: Catatan per resep

    func note(for id: String) -> String { d.string(forKey: "note.\(id)") ?? "" }
    func setNote(_ text: String, for id: String) { d.set(text, forKey: "note.\(id)") }
}

// MARK: - Filter resep

extension RecipeFilter {
    func includes(_ r: RecipeSummary, favorites: Set<String>) -> Bool {
        switch self {
        case .all: return true
        case .fav: return favorites.contains(r.id)
        case .exp: return r.exp
        case .esp: return !r.exp && r.isEspresso
        case .v60: return !r.exp && !r.isEspresso
        case .iced: return !r.exp && r.isIced
        }
    }
}
