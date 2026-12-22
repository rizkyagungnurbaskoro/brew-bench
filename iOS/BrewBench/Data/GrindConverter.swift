import Foundation
import BrewShared

/// Menerjemahkan klik engine (MHW-3BOMBER R3, dihitung dari titik nol) ke setelan grinder pengguna.
///
/// Urutan dasar hitung, dari yang paling bisa dipercaya:
/// 1. Kalibrasi pengguna (dua titik acuan) kalau diisi.
/// 2. Mikron per langkah: klik R3 × 16 µm ÷ mikron per langkah grinder. Ini perkiraan, karena titik nol tiap grinder beda.
/// 3. Rentang per metode dari katalog: posisi relatif di rentang engine dipetakan ke rentang grinder.
/// 4. Tidak bisa diterjemahkan: kembalikan nil, layar menampilkan angka R3 apa adanya.
enum GrindConverter {
    enum Method: Equatable { case filter, espresso }

    enum Basis: Equatable { case calibration, microns, range }

    struct Setting: Equatable {
        let value: Double
        let basis: Basis
        var approximate: Bool { basis != .calibration }
    }

    static let r3MicronsPerClick = 16.0
    static let engineFilterRange = CatalogRange(min: 90, max: 130)
    static let engineEspressoRange = CatalogRange(min: 20, max: 40)

    static func method(espresso: Bool) -> Method { espresso ? .espresso : .filter }

    static func convert(engineClicks: Int, method: Method, grinder g: Grinder) -> Setting? {
        if g.isCalibrated {
            return Setting(value: g.calibrated(fromEngine: engineClicks), basis: .calibration)
        }
        if let um = g.micronsPerStep, um > 0 {
            return Setting(value: Double(engineClicks) * r3MicronsPerClick / um, basis: .microns)
        }
        let engineRange = method == .espresso ? engineEspressoRange : engineFilterRange
        if let target = method == .espresso ? g.rangeEspresso : g.rangeFilter {
            let t = (Double(engineClicks) - engineRange.min) / (engineRange.max - engineRange.min)
            return Setting(value: target.min + t * (target.max - target.min), basis: .range)
        }
        return nil
    }

    /// Berapa klik engine untuk satu langkah grinder pengguna (dipakai tombol plus/minus).
    static func engineClicksPerStep(_ g: Grinder) -> Int {
        if g.isCalibrated {
            let de = Double(g.filterAnchor.engine - g.espressoAnchor.engine)
            let dm = Double(g.filterAnchor.mine - g.espressoAnchor.mine)
            guard de != 0, dm != 0 else { return 1 }
            return max(1, Int((abs(de / dm)).rounded()))
        }
        guard let um = g.micronsPerStep, um > 0 else { return 1 }
        return max(1, Int((um / r3MicronsPerClick).rounded()))
    }

    /// Teks setelan sesuai cara grinder disetel: "108 klik", "setelan 24", atau "sekitar 3,5".
    static func text(_ s: Setting?, engineClicks: Int, grinder g: Grinder) -> String {
        guard let s else { return "\(engineClicks) klik R3" }
        switch g.adjustment {
        case .numbered: return "setelan \(Int(s.value.rounded()))"
        case .stepless: return "sekitar " + String(format: "%.1f", s.value).replacingOccurrences(of: ".", with: ",")
        case .clicks, .none: return "\(Int(s.value.rounded())) klik"
        }
    }

    /// Penjelasan satu baris tentang dari mana angka setelan berasal.
    static func basisNote(_ s: Setting?, grinder g: Grinder) -> String {
        guard let s else { return "Spesifikasi \(g.label) belum cukup untuk menerjemahkan angka. Isi kalibrasi di rak alat." }
        switch s.basis {
        case .calibration: return "Dari kalibrasi lo."
        case .microns:
            if g.micronsPerStep == r3MicronsPerClick { return "Angka engine, sama dengan R3." }
            return "Perkiraan dari \(fmt(g.micronsPerStep ?? 0)) µm per langkah. Titik nol tiap grinder beda, jadi cek rasanya."
        case .range: return "Perkiraan dari rentang setelan \(g.label). Cek rasanya."
        }
    }

    /// Menerjemahkan koreksi engine ("2 klik lebih halus") ke grinder pengguna.
    static func changeText(engineDelta: Int, fromEngine: Int, method: Method, grinder g: Grinder) -> String {
        let dir = engineDelta < 0 ? "lebih halus" : "lebih kasar"
        guard engineDelta != 0 else { return "tanpa perubahan" }
        let from = convert(engineClicks: fromEngine, method: method, grinder: g)
        let to = convert(engineClicks: fromEngine + engineDelta, method: method, grinder: g)
        guard let from, let to else { return "\(abs(engineDelta)) klik R3 \(dir)" }
        switch g.adjustment {
        case .numbered:
            let a = Int(from.value.rounded()), b = Int(to.value.rounded())
            return a == b ? "geser sedikit \(dir) (kurang dari satu angka)" : "setelan \(a) ke \(b)"
        case .stepless:
            let um = Double(abs(engineDelta)) * r3MicronsPerClick
            return "putar sedikit \(dir) (sekitar \(Int(um)) µm)"
        case .clicks, .none:
            let steps = max(1, Int(abs(to.value - from.value).rounded()))
            return "\(steps) klik \(dir)"
        }
    }

    /// Peringatan kalau metode di luar kemampuan atau rentang grinder.
    static func warnings(engineClicks: Int, method: Method, grinder g: Grinder) -> [String] {
        var out: [String] = []
        if method == .espresso && g.canEspresso == false {
            out.append("\(g.label) tidak dirancang untuk espresso. Gilingan kemungkinan tidak bisa cukup halus.")
            return out
        }
        guard let s = convert(engineClicks: engineClicks, method: method, grinder: g) else { return out }
        let range = method == .espresso ? g.rangeEspresso : g.rangeFilter
        if let range, !range.contains(s.value.rounded()) {
            let name = method == .espresso ? "espresso" : "filter"
            out.append("Setelan ini di luar rentang \(name) \(g.label) (\(fmt(range.min))–\(fmt(range.max))). Cek ulang titik nol atau kalibrasi.")
        }
        if let total = g.totalSteps, s.value > Double(total) || s.value < 0 {
            out.append("Setelan melewati skala \(g.label) (1–\(total)).")
        }
        return out
    }

    private static func fmt(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
    }
}

extension Grinder {
    /// Setelan untuk klik engine dalam satuan grinder ini: "100 klik", "setelan 24", atau "sekitar 3,5".
    func settingText(engineClicks: Int, espresso: Bool) -> String {
        let method = GrindConverter.method(espresso: espresso)
        return GrindConverter.text(GrindConverter.convert(engineClicks: engineClicks, method: method, grinder: self),
                                   engineClicks: engineClicks, grinder: self)
    }
}
