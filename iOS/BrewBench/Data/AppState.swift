import Foundation
import SwiftUI

enum AppTab: Hashable { case home, recipes, beans, learn, journal }

struct RecipeRoute: Hashable { let id: String }

struct ActiveBrew: Identifiable, Hashable {
    let id = UUID()
    let recipeID: String
    /// Perubahan yang baru diterapkan, disorot di layar brew.
    var highlight: String?
    /// Resep tersimpan BeanLog (id versi), bukan template adaptif. Hanya di mode BeanLog.
    var savedVersionID: String? = nil
    /// Interrupted session to continue (after the app was terminated).
    var resume: BrewSessionState? = nil
}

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
    /// Filter bean di Jurnal (id bean), nil = semua.
    @Published var journalBeanID: UUID?
    /// Mode brew yang sedang terbuka. Satu tempat untuk membuka timer dari Pagi, resep, dan dial-in.
    @Published var activeBrew: ActiveBrew?
    /// Mode belajar espresso.
    @Published var espressoLab: ActiveBrew?

    func startBrew(_ recipeID: String, highlight: String? = nil) {
        activeBrew = ActiveBrew(recipeID: recipeID, highlight: highlight)
    }

    /// Seduh resep tersimpan BeanLog (versi yang tidak berubah) dengan timer yang sama.
    func startSavedRecipe(versionID: String) {
        activeBrew = ActiveBrew(recipeID: "beanlog:\(versionID)", savedVersionID: versionID)
    }

    /// Tunggu sheet atau layar penuh yang sedang tertutup selesai beranimasi, lalu buka mode brew.
    func startBrewAfterDismiss(_ recipeID: String, highlight: String?) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.startBrew(recipeID, highlight: highlight)
        }
    }

    func openJournal(bean: UUID?) {
        journalBeanID = bean
        tab = .journal
    }

    func openRecipe(_ id: String) {
        recipePath = [RecipeRoute(id: id)]
        tab = .recipes
    }
}

/// Pilihan yang diingat antar sesi: dosis, roast, kekuatan, rasio, bean hari ini, dan akun.
@MainActor
final class AppState: ObservableObject {
    private let d = UserDefaults.standard

    /// Dosis untuk V60 dan Switch.
    @Published var dose: Int { didSet { d.set(dose, forKey: "dose") } }
    /// Dosis espresso, terpisah supaya dosis V60 tidak terbawa ke basket espresso.
    @Published var espDose: Int { didSet { d.set(espDose, forKey: "espDose") } }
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
        let espDose = d.integer(forKey: "espDose")
        self.espDose = Self.espDoseRange.contains(espDose) ? espDose : 18
        self.roast = Roast(rawValue: d.string(forKey: "roast") ?? "") ?? .light
        self.strength = Strength(rawValue: d.string(forKey: "strength") ?? "") ?? .pas
        let r = d.double(forKey: "ratio")
        self.ratio = (13...18).contains(r) ? r : nil
        let er = d.double(forKey: "espRatio")
        self.espRatio = (1...3.5).contains(er) ? er : nil
        self.todayBeanID = d.string(forKey: "todayBean")
        self.filter = RecipeFilter(rawValue: d.string(forKey: "filter") ?? "") ?? .all
        self.displayName = d.string(forKey: "displayName") ?? (BetaConfig.isBeta ? "" : "Kiigung")
        self.serverURL = d.string(forKey: "serverURL") ?? (BetaConfig.isBeta ? "" : "http://localhost:8080")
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

    // MARK: Dosis per metode

    static let filterDoseRange = 10...30
    static let espDoseRange = 7...25

    static func doseRange(espresso: Bool) -> ClosedRange<Int> { espresso ? espDoseRange : filterDoseRange }

    func dose(espresso: Bool) -> Int { espresso ? espDose : dose }
    func dose(for r: RecipeSummary) -> Int { dose(espresso: r.isEspresso) }

    func setDose(_ value: Int, espresso: Bool) {
        let v = min(Self.doseRange(espresso: espresso).upperBound, max(Self.doseRange(espresso: espresso).lowerBound, value))
        if espresso { espDose = v } else { dose = v }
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

    // MARK: Penyesuaian dial-in per resep

    func tempOffset(for id: String) -> Int { d.integer(forKey: "tempOffset.\(id)") }
    func setTempOffset(_ v: Int, for id: String) {
        objectWillChange.send()
        d.set(min(6, max(-8, v)), forKey: "tempOffset.\(id)")
    }

    /// Detik tambahan rendam Switch (katup dibuka lebih lambat kalau positif).
    func steepOffset(for id: String) -> Int { d.integer(forKey: "steepOffset.\(id)") }
    func setSteepOffset(_ v: Int, for id: String) {
        objectWillChange.send()
        d.set(min(180, max(-120, v)), forKey: "steepOffset.\(id)")
    }

    /// Resep yang terakhir diseduh, untuk "Seduh sekarang" di Pagi.
    var lastRecipeID: String? {
        get { d.string(forKey: "lastRecipeID") }
        set { objectWillChange.send(); d.set(newValue, forKey: "lastRecipeID") }
    }

    /// Metode yang dipilih saat onboarding. Kosong berarti semua.
    var methods: Set<String> {
        get { Set(d.stringArray(forKey: "methods") ?? []) }
        set { objectWillChange.send(); d.set(Array(newValue).sorted(), forKey: "methods") }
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
