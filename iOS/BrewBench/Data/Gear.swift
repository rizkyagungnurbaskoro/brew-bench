import Foundation
import BrewShared

/// Peralatan seduh milik pengguna. Disimpan hanya di perangkat ini (UserDefaults), tidak ikut sinkron.
/// Semua field punya nilai bawaan dan didekode dengan `decodeIfPresent`, jadi menambah field baru
/// tidak merusak data lama.
struct Gear: Codable, Equatable {
    var grinder = Grinder()
    var v60Size: V60Size = .s02
    var v60Material: DripperMaterial = .plastic
    var hasSwitch = true
    var switchSize: SwitchSize = .s03
    var scaleHasTimer = true
    var scaleResolution: ScaleResolution = .tenth
    var kettleGooseneck = true
    var kettleTempControl = true
    var hasEspressoMachine = false
    var espressoMachine = ""
    /// Ukuran basket portafilter dalam gram.
    var basketSize = 18
    /// Kapasitas Switch default dalam mL (dari katalog), nil kalau tidak diketahui.
    var switchCapacityML: Int? = nil
    /// Batas dosis V60 default (dari katalog), nil kalau tidak diketahui.
    var v60MaxDoseG: Int? = nil
    /// true setelah setup awal selesai atau dilewati.
    var onboarded = false

    static let basketSizes = [7, 14, 15, 18, 20, 22]

    init() {}

    enum CodingKeys: String, CodingKey {
        case grinder, v60Size, v60Material, hasSwitch, switchSize, scaleHasTimer, scaleResolution
        case kettleGooseneck, kettleTempControl, hasEspressoMachine, espressoMachine, basketSize, onboarded
        case switchCapacityML, v60MaxDoseG
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Gear()
        grinder = try c.decodeIfPresent(Grinder.self, forKey: .grinder) ?? d.grinder
        v60Size = try c.decodeIfPresent(V60Size.self, forKey: .v60Size) ?? d.v60Size
        v60Material = try c.decodeIfPresent(DripperMaterial.self, forKey: .v60Material) ?? d.v60Material
        hasSwitch = try c.decodeIfPresent(Bool.self, forKey: .hasSwitch) ?? d.hasSwitch
        switchSize = try c.decodeIfPresent(SwitchSize.self, forKey: .switchSize) ?? d.switchSize
        scaleHasTimer = try c.decodeIfPresent(Bool.self, forKey: .scaleHasTimer) ?? d.scaleHasTimer
        scaleResolution = try c.decodeIfPresent(ScaleResolution.self, forKey: .scaleResolution) ?? d.scaleResolution
        kettleGooseneck = try c.decodeIfPresent(Bool.self, forKey: .kettleGooseneck) ?? d.kettleGooseneck
        kettleTempControl = try c.decodeIfPresent(Bool.self, forKey: .kettleTempControl) ?? d.kettleTempControl
        hasEspressoMachine = try c.decodeIfPresent(Bool.self, forKey: .hasEspressoMachine) ?? d.hasEspressoMachine
        espressoMachine = try c.decodeIfPresent(String.self, forKey: .espressoMachine) ?? d.espressoMachine
        basketSize = try c.decodeIfPresent(Int.self, forKey: .basketSize) ?? d.basketSize
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? d.onboarded
        switchCapacityML = try c.decodeIfPresent(Int.self, forKey: .switchCapacityML)
        v60MaxDoseG = try c.decodeIfPresent(Int.self, forKey: .v60MaxDoseG)
    }
}

enum V60Size: String, Codable, CaseIterable { case s01 = "01", s02 = "02", s03 = "03" }
enum SwitchSize: String, Codable, CaseIterable { case s02 = "02", s03 = "03" }

enum DripperMaterial: String, Codable, CaseIterable {
    case plastic, ceramic, glass, metal
    var title: String {
        switch self {
        case .plastic: return "Plastik"
        case .ceramic: return "Keramik"
        case .glass: return "Kaca"
        case .metal: return "Logam"
        }
    }
}

enum ScaleResolution: String, Codable, CaseIterable {
    case tenth, gram
    var title: String { self == .tenth ? "0,1 g" : "1 g" }
}

/// Grinder dan kalibrasinya. Engine menghitung dalam klik MHW-3BOMBER R3 dari titik nol;
/// dua titik acuan (V60 dan espresso) memetakan angka itu ke setelan grinder pengguna secara linear.
/// Data seduhan tetap disimpan dalam klik engine supaya sinkron dan "Seduh lagi" konsisten.
struct Grinder: Codable, Equatable {
    var name = "MHW-3BOMBER R3 Pro"
    var shortName = "R3 Pro"
    var clicksPerRotation = 60
    var filterAnchor = Anchor(engine: 108, mine: 108)
    var espressoAnchor = Anchor(engine: 30, mine: 30)
    // Spesifikasi dari katalog (opsional). Dipakai GrindConverter untuk menerjemahkan klik engine.
    var catalogID: String? = "grinder.mhw3bomber.blade-r3"
    var adjustment: GrinderAdjustment? = .clicks
    var micronsPerStep: Double? = 16
    var totalSteps: Int? = nil
    var rangeFilter: CatalogRange? = CatalogRange(min: 90, max: 130)
    var rangeEspresso: CatalogRange? = CatalogRange(min: 20, max: 40)
    var canEspresso: Bool? = true

    struct Anchor: Codable, Equatable {
        var engine: Int
        var mine: Int
    }

    init() {}

    enum CodingKeys: String, CodingKey {
        case name, shortName, clicksPerRotation, filterAnchor, espressoAnchor
        case catalogID, adjustment, micronsPerStep, totalSteps, rangeFilter, rangeEspresso, canEspresso
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Grinder()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? d.name
        shortName = try c.decodeIfPresent(String.self, forKey: .shortName) ?? d.shortName
        clicksPerRotation = try c.decodeIfPresent(Int.self, forKey: .clicksPerRotation) ?? d.clicksPerRotation
        filterAnchor = try c.decodeIfPresent(Anchor.self, forKey: .filterAnchor) ?? d.filterAnchor
        espressoAnchor = try c.decodeIfPresent(Anchor.self, forKey: .espressoAnchor) ?? d.espressoAnchor
        // Data lama (fase 1) tidak punya spesifikasi: anggap R3 seperti bawaan.
        let hasSpec = c.contains(.adjustment) || c.contains(.catalogID)
        catalogID = hasSpec ? try c.decodeIfPresent(String.self, forKey: .catalogID) : d.catalogID
        adjustment = hasSpec ? try c.decodeIfPresent(GrinderAdjustment.self, forKey: .adjustment) : d.adjustment
        micronsPerStep = hasSpec ? try c.decodeIfPresent(Double.self, forKey: .micronsPerStep) : d.micronsPerStep
        totalSteps = try c.decodeIfPresent(Int.self, forKey: .totalSteps)
        rangeFilter = hasSpec ? try c.decodeIfPresent(CatalogRange.self, forKey: .rangeFilter) : d.rangeFilter
        rangeEspresso = hasSpec ? try c.decodeIfPresent(CatalogRange.self, forKey: .rangeEspresso) : d.rangeEspresso
        canEspresso = hasSpec ? try c.decodeIfPresent(Bool.self, forKey: .canEspresso) : d.canEspresso
    }

    /// Label pendek untuk dipakai di layar ("R3 Pro"); jatuh ke nama lengkap kalau kosong.
    var label: String {
        let s = shortName.trimmingCharacters(in: .whitespaces)
        if !s.isEmpty { return s }
        let n = name.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "grinder" : n
    }

    /// true kalau angka grinder sama persis dengan angka engine.
    var isIdentity: Bool {
        filterAnchor.engine == filterAnchor.mine && espressoAnchor.engine == espressoAnchor.mine
    }

    /// true kalau pengguna mengisi kalibrasi sendiri (titik acuan tidak sama dengan angka engine).
    var isCalibrated: Bool { !isIdentity }

    /// Ambil spesifikasi dari entri katalog. Kalibrasi lama dibuang kalau grindernya ganti.
    mutating func adopt(_ e: GearCatalogEntryDTO) {
        if catalogID != e.id {
            filterAnchor = Anchor(engine: 108, mine: 108)
            espressoAnchor = Anchor(engine: 30, mine: 30)
        }
        catalogID = e.id
        name = e.displayName
        shortName = e.model
        let spec = e.grinder ?? GrinderSpec()
        adjustment = spec.adjustment
        clicksPerRotation = spec.stepsPerRotation ?? clicksPerRotation
        micronsPerStep = spec.micronsPerStep
        totalSteps = spec.totalSteps
        rangeFilter = spec.rangeFilter
        rangeEspresso = spec.rangeEspresso
        canEspresso = spec.canEspresso
    }

    private var slope: Double {
        let de = Double(filterAnchor.engine - espressoAnchor.engine)
        guard de != 0 else { return 1 }
        return Double(filterAnchor.mine - espressoAnchor.mine) / de
    }

    /// Klik engine ke setelan grinder pengguna lewat kalibrasi dua titik.
    func calibrated(fromEngine clicks: Int) -> Double {
        max(0, Double(espressoAnchor.mine) + slope * Double(clicks - espressoAnchor.engine))
    }

    /// Klik engine ke setelan grinder pengguna (dibulatkan). Lihat GrindConverter untuk teks dan dasar hitungnya.
    func mine(fromEngine clicks: Int) -> Int {
        let v = GrindConverter.convert(engineClicks: clicks, method: clicks <= 60 ? .espresso : .filter, grinder: self)?.value
            ?? calibrated(fromEngine: clicks)
        return max(0, Int(v.rounded()))
    }

    /// "1 putaran + 48 klik" untuk setelan grinder pengguna.
    func rotationText(_ mine: Int) -> String {
        let per = max(1, clicksPerRotation)
        return mine >= per ? "\(mine / per) putaran + \(mine % per) klik" : "\(mine) klik"
    }
}

@MainActor
final class GearStore: ObservableObject {
    private let defaults: UserDefaults
    private static let key = "gear.v1"

    @Published var gear: Gear { didSet { save() } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key), let g = try? JSONDecoder().decode(Gear.self, from: data) {
            gear = g
        } else {
            gear = Gear()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(gear) { defaults.set(data, forKey: Self.key) }
    }
}

/// Angka berat dibulatkan ke yang bisa dibaca timbangan pengguna.
enum ScaleFormat {
    static func grams(_ v: Double, resolution: ScaleResolution) -> String {
        switch resolution {
        case .gram: return String(Int(v.rounded()))
        case .tenth:
            let r = (v * 10).rounded() / 10
            return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r).replacingOccurrences(of: ".", with: ",")
        }
    }
}
