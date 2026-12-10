import Foundation

/// Rasa yang bisa diketuk setelah menyeduh. Disimpan di `Brew.tags` (ikut sync) dengan judul Indonesianya.
enum Taste: String, CaseIterable, Codable, Hashable {
    case sour, bitter, weak, harsh, hollow, flat, balanced, sweet

    var title: String {
        switch self {
        case .sour: return "Asam"
        case .bitter: return "Pahit"
        case .weak: return "Encer"
        case .harsh: return "Sepat"
        case .hollow: return "Kosong"
        case .flat: return "Datar"
        case .balanced: return "Seimbang"
        case .sweet: return "Manis"
        }
    }

    var icon: String {
        switch self {
        case .sour: return "drop.triangle.fill"
        case .bitter: return "flame.fill"
        case .weak: return "drop"
        case .harsh: return "bolt.fill"
        case .hollow: return "circle.dashed"
        case .flat: return "minus"
        case .balanced: return "scalemass.fill"
        case .sweet: return "heart.fill"
        }
    }

    var isPositive: Bool { self == .balanced || self == .sweet }

    /// Dari tag yang tersimpan, termasuk tag lama (Tipis = encer, Kering = sepat).
    init?(tag: String) {
        let t = tag.lowercased()
        if let match = Taste.allCases.first(where: { $0.title.lowercased() == t }) { self = match; return }
        switch t {
        case "tipis": self = .weak
        case "kering": self = .harsh
        default: return nil
        }
    }
}

/// Rentang waktu target dalam detik, dibaca dari `finishText` engine ("3:00 – 3:30" atau "28 – 36 dtk").
struct TimeWindow: Equatable {
    var min: Double
    var max: Double

    func contains(_ t: Double) -> Bool { t >= min && t <= max }
    var mid: Double { (min + max) / 2 }

    static func parse(_ text: String) -> TimeWindow? {
        let tokens = text.split(whereSeparator: { !($0.isNumber || $0 == ":") }).map(String.init).filter { !$0.isEmpty }
        let secs: [Double] = tokens.compactMap { tok in
            let parts = tok.split(separator: ":").compactMap { Double($0) }
            switch parts.count {
            case 1: return parts[0]
            case 2: return parts[0] * 60 + parts[1]
            default: return nil
            }
        }
        guard secs.count >= 2, secs[1] >= secs[0] else { return nil }
        return TimeWindow(min: secs[0], max: secs[1])
    }
}

/// Asisten dial-in: dari satu seduhan, sarankan SATU perubahan kecil untuk cangkir berikutnya, dengan satu baris alasan.
/// Semua aturan ada di sini supaya bisa dites dan tidak tersebar di view.
enum DialIn {
    enum Method: Equatable { case v60, switchDripper, espresso }

    struct Context: Equatable {
        var method: Method
        var tastes: Set<Taste>
        var rating: Int
        var dose: Double
        var ratio: Double
        var tempC: Double
        var fixedRatio: Bool = false
        /// Waktu total sebenarnya (detik) dari timer; nil kalau tidak dicatat.
        var totalSeconds: Double?
        /// Target waktu total resep.
        var window: TimeWindow?
        // Switch
        var steepSeconds: Double? = nil
        // Espresso
        var yieldG: Double? = nil
        var targetYieldG: Double? = nil
    }

    enum Change: Equatable {
        case keep
        /// Klik engine (R3). Negatif = lebih halus.
        case grind(Int)
        case temp(Int)
        /// Perubahan angka rasio (air per gram kopi untuk filter).
        case ratio(Double)
        case dose(Int)
        /// Lama rendam Switch (detik); katup dibuka lebih lambat/cepat.
        case steep(Int)
        /// Hasil espresso (gram).
        case yield(Double)
        /// Perbaikan teknik tanpa angka.
        case technique(String)
    }

    struct Suggestion: Equatable {
        var change: Change
        /// Satu baris alasan.
        var why: String
        /// Penjelasan konsep yang relevan (dipakai terutama di mode belajar espresso).
        var explainer: ExplainerTopic?
    }

    static let maxTempC = 100

    static func suggest(_ c: Context) -> Suggestion {
        switch c.method {
        case .v60: return filter(c, isSwitch: false)
        case .switchDripper: return filter(c, isSwitch: true)
        case .espresso: return espresso(c)
        }
    }

    // MARK: V60 dan Switch

    private static func timeNote(_ c: Context) -> (fast: Bool, slow: Bool, text: String) {
        guard let t = c.totalSeconds, t > 0, let w = c.window else { return (false, false, "") }
        if t < w.min { return (true, false, "selesai \(clock(t)), lebih cepat dari target \(clock(w.min))") }
        if t > w.max { return (false, true, "selesai \(clock(t)), lebih lama dari target \(clock(w.max))") }
        return (false, false, "waktu \(clock(t)) sudah di target")
    }

    private static func filter(_ c: Context, isSwitch: Bool) -> Suggestion {
        let t = c.tastes
        let time = timeNote(c)
        let canSteep = isSwitch && c.steepSeconds != nil
        let canHotter = Int(c.tempC) + 2 <= maxTempC

        if t.contains(.sour) && t.contains(.bitter) {
            return Suggestion(change: .technique(isSwitch ? "Aduk rata semua bubuk sebelum katup dibuka" : "Tuang lebih rata dan swirl pelan setelah bloom"),
                              why: "Asam dan pahit sekaligus biasanya tanda ekstraksi tidak rata. Perbaiki tuangan dulu, angka lain tetap.",
                              explainer: .extraction)
        }
        if !t.isEmpty && t.allSatisfy(\.isPositive) && c.rating >= 4 {
            return Suggestion(change: .keep, why: "Rasanya sudah enak. Ulangi setelan yang sama supaya bisa dipastikan konsisten.", explainer: nil)
        }
        if t.contains(.sour) {
            if time.fast { return Suggestion(change: .grind(-2), why: "Asam dan \(time.text): giling lebih halus memperlambat aliran dan menambah ekstraksi.", explainer: .extraction) }
            if canSteep { return Suggestion(change: .steep(20), why: "Asam berarti kurang terekstrak: rendam 20 detik lebih lama sebelum membuka katup.", explainer: .extraction) }
            if canHotter && c.tempC < 96 { return Suggestion(change: .temp(2), why: "Asam padahal \(time.text.isEmpty ? "waktunya wajar" : time.text): air 2°C lebih panas menarik lebih banyak rasa manis.", explainer: .extraction) }
            return Suggestion(change: .grind(-1), why: "Masih asam: giling sedikit lebih halus supaya ekstraksi naik.", explainer: .extraction)
        }
        if t.contains(.bitter) {
            if time.slow { return Suggestion(change: .grind(2), why: "Pahit dan \(time.text): giling lebih kasar supaya air turun lebih cepat.", explainer: .extraction) }
            if canSteep { return Suggestion(change: .steep(-20), why: "Pahit berarti terlalu terekstrak: buka katup 20 detik lebih cepat.", explainer: .extraction) }
            if c.tempC > 90 { return Suggestion(change: .temp(-2), why: "Pahit padahal waktunya pas: air 2°C lebih dingin mengurangi rasa pahit di akhir.", explainer: .extraction) }
            return Suggestion(change: .grind(1), why: "Masih pahit: giling sedikit lebih kasar.", explainer: .extraction)
        }
        if t.contains(.harsh) {
            if time.slow { return Suggestion(change: .grind(2), why: "Sepat dan \(time.text): drawdown terlalu lama menarik rasa kering, giling lebih kasar.", explainer: .time) }
            if canSteep { return Suggestion(change: .steep(-15), why: "Sepat: kontak terlalu lama, buka katup 15 detik lebih cepat.", explainer: .time) }
            return Suggestion(change: .grind(1), why: "Sepat biasanya dari partikel halus yang lama terendam: giling sedikit lebih kasar.", explainer: .extraction)
        }
        if t.contains(.weak) {
            if time.fast { return Suggestion(change: .grind(-2), why: "Encer dan \(time.text): giling lebih halus supaya kopi lebih lama kontak dengan air.", explainer: .ratio) }
            if !c.fixedRatio { return Suggestion(change: .ratio(-1), why: "Encer padahal waktunya pas: kurangi air (rasio lebih pekat) supaya body lebih terasa.", explainer: .ratio) }
            return Suggestion(change: .dose(1), why: "Encer pada resep rasio tetap: tambah 1 g kopi.", explainer: .ratio)
        }
        if t.contains(.hollow) {
            if canSteep { return Suggestion(change: .steep(15), why: "Rasa kosong di tengah: rendam 15 detik lebih lama supaya manis keluar.", explainer: .extraction) }
            if canHotter && c.tempC < 96 { return Suggestion(change: .temp(1), why: "Rasa kosong biasanya kurang ekstrak: naikkan suhu 1°C.", explainer: .extraction) }
            return Suggestion(change: .grind(-1), why: "Rasa kosong biasanya kurang ekstrak: giling sedikit lebih halus.", explainer: .extraction)
        }
        if t.contains(.flat) {
            return Suggestion(change: .grind(1), why: "Rasa datar sering tanda ekstraksi berlebih yang meredam asam segar: giling sedikit lebih kasar.", explainer: .extraction)
        }
        // Tanpa catatan rasa negatif: pakai waktu saja.
        if time.fast { return Suggestion(change: .grind(-1), why: "Belum ada catatan rasa, tapi \(time.text): giling sedikit lebih halus.", explainer: .time) }
        if time.slow { return Suggestion(change: .grind(1), why: "Belum ada catatan rasa, tapi \(time.text): giling sedikit lebih kasar.", explainer: .time) }
        if t.isEmpty {
            return Suggestion(change: .keep, why: "Tandai rasanya (asam, pahit, encer, dan seterusnya) supaya sarannya tepat. Untuk sekarang ulangi setelan ini.", explainer: nil)
        }
        return Suggestion(change: .keep, why: "Rasanya seimbang. Ulangi setelan ini; ubah satu hal saja kalau mau eksplor.", explainer: nil)
    }

    // MARK: Espresso (mode belajar)

    private static func espresso(_ c: Context) -> Suggestion {
        let t = c.tastes
        let w = c.window
        let secs = c.totalSeconds
        let fast = secs.map { s in w.map { s < $0.min } ?? false } ?? false
        let slow = secs.map { s in w.map { s > $0.max } ?? false } ?? false
        let timeText = secs.map { "\(Int($0.rounded())) detik" } ?? ""

        if let y = c.yieldG, let ty = c.targetYieldG, abs(y - ty) > 3 {
            return Suggestion(change: .technique("Hentikan shot di \(Int(ty.rounded())) g"),
                              why: "Hasil \(Int(y.rounded())) g, jauh dari target \(Int(ty.rounded())) g. Samakan dulu hasilnya, baru nilai waktu dan rasa.",
                              explainer: .ratio)
        }
        if !t.isEmpty && t.allSatisfy(\.isPositive) && c.rating >= 4 && !fast && !slow {
            return Suggestion(change: .keep, why: "Shot ini sudah enak dan waktunya di target. Ulangi persis sama.", explainer: nil)
        }
        if fast {
            if t.contains(.bitter) || t.contains(.harsh) {
                return Suggestion(change: .technique("Ratakan bubuk (WDT) dan tamp rata"),
                                  why: "Cepat (\(timeText)) tapi pahit atau sepat biasanya channeling: air menerobos lewat celah, sebagian bubuk terekstrak berlebih.",
                                  explainer: .channeling)
            }
            return Suggestion(change: .grind(-1), why: "Shot \(timeText), lebih cepat dari target: giling 1 klik lebih halus supaya air tertahan lebih lama.", explainer: .time)
        }
        if slow {
            if t.contains(.sour) {
                return Suggestion(change: .technique("Cek distribusi bubuk dan tamp rata"),
                                  why: "Lambat tapi asam bisa tanda channeling atau gilingan terlalu halus yang menyumbat sebagian puck.",
                                  explainer: .channeling)
            }
            return Suggestion(change: .grind(1), why: "Shot \(timeText), lebih lama dari target: giling 1 klik lebih kasar.", explainer: .time)
        }
        if t.contains(.harsh) {
            return Suggestion(change: .technique("Ratakan bubuk (WDT) dan tamp rata"),
                              why: "Sepat padahal waktunya pas sering tanda channeling kecil.", explainer: .channeling)
        }
        if t.contains(.sour) || t.contains(.hollow) {
            return Suggestion(change: .yield(2), why: "Waktu sudah di target tapi \(t.contains(.sour) ? "asam" : "kosong"): biarkan shot mengalir 2 g lebih banyak supaya ekstraksi naik.", explainer: .ratio)
        }
        if t.contains(.bitter) || t.contains(.flat) {
            return Suggestion(change: .yield(-2), why: "Waktu sudah di target tapi \(t.contains(.bitter) ? "pahit" : "datar"): hentikan shot 2 g lebih awal.", explainer: .ratio)
        }
        if t.contains(.weak) {
            return Suggestion(change: .yield(-2), why: "Encer: hasil 2 g lebih sedikit membuat shot lebih pekat.", explainer: .ratio)
        }
        if t.isEmpty {
            return Suggestion(change: .keep, why: "Waktu sudah di target. Tandai rasanya supaya langkah berikutnya jelas.", explainer: .time)
        }
        return Suggestion(change: .keep, why: "Shot ini seimbang. Ulangi untuk memastikan konsisten.", explainer: nil)
    }

    static func clock(_ s: Double) -> String { fmtClock(s) }
}

extension DialIn.Method {
    init(_ m: BrewMethod) {
        switch m {
        case .v60: self = .v60
        case .switchDripper: self = .switchDripper
        case .espresso: self = .espresso
        }
    }
}

extension BrewModel {
    /// Target waktu total dari teks engine.
    var timeWindow: TimeWindow? { TimeWindow.parse(finishText) }

    /// Detik saat katup Switch dibuka, kalau resep punya langkah buka katup.
    var valveOpenAt: Double? { steps.first(where: { $0.sw == "buka" })?.t }

    /// Lama rendam: dari langkah pertama sampai katup dibuka.
    var steepSeconds: Double? { valveOpenAt }

    /// Target hasil espresso (gram) dari langkah ekstraksi.
    var targetYield: Double? { isEspresso ? steps.compactMap(\.to).last : nil }
}

/// Menggeser langkah setelah katup dibuka (Switch) supaya rendam lebih lama atau lebih singkat.
enum StepAdjust {
    static func shiftValve(_ steps: [Step], by delta: Double) -> [Step] {
        guard delta != 0, let open = steps.first(where: { $0.sw == "buka" })?.t else { return steps }
        let lastBefore = steps.filter { $0.t < open }.map(\.t).max() ?? 0
        let applied = max(delta, lastBefore + 5 - open)
        return steps.map { s in
            guard s.t >= open else { return s }
            return Step(kind: s.kind, t: s.t + applied, to: s.to, tech: s.tech, title: s.title, note: s.note,
                        dur: s.dur, amt: s.amt, sw: s.sw, temp: s.temp)
        }
    }
}
