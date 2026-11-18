import Foundation

// Bentuk JSON dari engine.js. Kontraknya dites di engine/test.js dan EngineTests.

enum Roast: String, CaseIterable, Codable {
    case light, medium
    var title: String { self == .light ? "Light" : "Medium" }
}

enum Strength: String, CaseIterable, Codable {
    case ringan, pas, kuat
    var title: String {
        switch self {
        case .ringan: return "Ringan"
        case .pas: return "Pas"
        case .kuat: return "Kuat"
        }
    }
    /// Pergeseran rasio dari nilai dasar resep, sama dengan versi web.
    var ratioShift: Double {
        switch self {
        case .ringan: return 1
        case .pas: return 0
        case .kuat: return -1
        }
    }
}

struct RecipeSummary: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let meta: String
    let group: String
    let kind: String
    let dripper: String
    let exp: Bool
    let fixedRatio: Bool
    let baseRatio: Double

    var isEspresso: Bool { kind == "espresso" }
    var isIced: Bool { group == "iced" }

    enum CodingKeys: String, CodingKey { case id, name, meta, group, kind, dripper, exp, fixedRatio, baseRatio }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        meta = try c.decodeIfPresent(String.self, forKey: .meta) ?? ""
        group = try c.decodeIfPresent(String.self, forKey: .group) ?? "hot"
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "filter"
        dripper = try c.decodeIfPresent(String.self, forKey: .dripper) ?? ""
        exp = try c.decodeIfPresent(Bool.self, forKey: .exp) ?? false
        fixedRatio = try c.decodeIfPresent(Bool.self, forKey: .fixedRatio) ?? false
        baseRatio = try c.decodeIfPresent(Double.self, forKey: .baseRatio) ?? 16
    }
}

struct Step: Decodable, Hashable {
    let kind: String          // "pour", "action", "wait"
    let t: Double             // detik sejak mulai
    let to: Double?           // target berat total di timbangan (pour)
    let tech: String?         // kunci teknik tuang
    let title: String
    let note: String
    let dur: Double?
    let amt: Double?          // jumlah air tuangan ini
    let sw: String?           // "tutup" atau "buka" untuk Hario Switch
    let temp: Double?

    var isPour: Bool { kind == "pour" }
}

struct Spec: Decodable, Hashable {
    let k: String
    let v: String
    let u: String?
    var display: String { v + (u ?? "") }
}

struct Band: Decodable, Hashable {
    let from: Double
    let to: Double
    let label: String
}

/// Pasangan [skor, teks] dalam JSON.
struct Rated: Decodable, Hashable {
    let score: Int
    let text: String

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        score = try c.decode(Int.self)
        text = try c.decode(String.self)
    }
}

struct Profile: Decodable, Hashable {
    let purpose: String
    let body: Rated
    let acid: Rated
    let sweet: Rated
    let clear: Rated
}

struct BrewModel: Decodable, Hashable {
    let id: String
    let name: String
    let group: String
    let dripper: String
    let mode: String
    let exp: Bool
    let tagline: String
    let temp: Double
    let hot: Double
    let finish: Double
    let finishText: String
    let clicks: Int
    let bands: [Band]
    let steps: [Step]
    let specs: [Spec]
    let prep: [String]
    let extraDial: [[String]]
    let dialin: [[String]]
    let about: String
    let flavor: [String]
    let best: String
    let why: [String]
    let profile: Profile?
    let hypo: String
    let watch: [String]
    let compare: String

    var isEspresso: Bool { mode == "espresso" }
    var isIced: Bool { group == "iced" }

    /// Total air (ml atau g) yang tertera di spek, kalau ada.
    func spec(_ key: String) -> String? { specs.first(where: { $0.k == key })?.display }

    enum CodingKeys: String, CodingKey {
        case id, name, group, dripper, mode, exp, tagline, temp, hot, finish, finishText, clicks, bands, steps, specs, prep
        case extraDial, dialin, about, flavor, best, why, profile, hypo, watch, compare
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        group = try c.decodeIfPresent(String.self, forKey: .group) ?? "hot"
        dripper = try c.decodeIfPresent(String.self, forKey: .dripper) ?? ""
        mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? "filter"
        exp = try c.decodeIfPresent(Bool.self, forKey: .exp) ?? false
        tagline = try c.decodeIfPresent(String.self, forKey: .tagline) ?? ""
        temp = try c.decodeIfPresent(Double.self, forKey: .temp) ?? 0
        hot = try c.decodeIfPresent(Double.self, forKey: .hot) ?? 0
        finish = try c.decodeIfPresent(Double.self, forKey: .finish) ?? 0
        finishText = try c.decodeIfPresent(String.self, forKey: .finishText) ?? ""
        clicks = try c.decodeIfPresent(Int.self, forKey: .clicks) ?? 0
        bands = try c.decodeIfPresent([Band].self, forKey: .bands) ?? []
        steps = try c.decodeIfPresent([Step].self, forKey: .steps) ?? []
        specs = try c.decodeIfPresent([Spec].self, forKey: .specs) ?? []
        prep = try c.decodeIfPresent([String].self, forKey: .prep) ?? []
        extraDial = try c.decodeIfPresent([[String]].self, forKey: .extraDial) ?? []
        dialin = try c.decodeIfPresent([[String]].self, forKey: .dialin) ?? []
        about = try c.decodeIfPresent(String.self, forKey: .about) ?? ""
        flavor = try c.decodeIfPresent([String].self, forKey: .flavor) ?? []
        best = try c.decodeIfPresent(String.self, forKey: .best) ?? ""
        why = try c.decodeIfPresent([String].self, forKey: .why) ?? []
        profile = try c.decodeIfPresent(Profile.self, forKey: .profile)
        hypo = try c.decodeIfPresent(String.self, forKey: .hypo) ?? ""
        watch = try c.decodeIfPresent([String].self, forKey: .watch) ?? []
        compare = try c.decodeIfPresent(String.self, forKey: .compare) ?? ""
    }
}

// MARK: - Konten belajar

struct TechItem: Decodable, Hashable {
    let name: String
    let how: String
}

struct RatioItem: Decodable, Hashable {
    let r: Double
    let name: String
    let d: String
    let use: String?
}

struct KnobItem: Decodable, Hashable {
    let k: String
    let a: [String]
    let b: [String]
    let tip: String
}

struct DiagItem: Decodable, Hashable {
    let id: String
    let label: String
    let diag: String
    let causes: [String]
    let fixes: [String]
}

struct LearnContent: Decodable {
    let tech: [String: TechItem]
    let techOrder: [String]
    let ratioV60: [RatioItem]
    let ratioEsp: [RatioItem]
    let knobs: [String: [KnobItem]]
    let diag: [String: [DiagItem]]
    let habits: [String: [String]]
}

// MARK: - Format

func fmtRatio(_ r: Double) -> String {
    "1:" + String(format: "%g", (r * 10).rounded() / 10)
}

func fmtClock(_ seconds: Double) -> String {
    let s = max(0, Int(seconds.rounded()))
    return "\(s / 60):" + String(format: "%02d", s % 60)
}
