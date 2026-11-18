import SwiftUI

/// Metode seduh. Satu sumber untuk warna, nama, ikon, dan ilustrasi per metode,
/// supaya kartu resep, layar brew, dan jurnal memakai kode warna yang sama.
enum BrewMethod: String, CaseIterable, Hashable {
    case v60, switchDripper, espresso

    init(dripper: String, espresso: Bool) {
        if espresso { self = .espresso }
        else if dripper.lowercased().contains("switch") { self = .switchDripper }
        else { self = .v60 }
    }

    init(_ r: RecipeSummary) { self.init(dripper: r.dripper, espresso: r.isEspresso) }
    init(_ m: BrewModel) { self.init(dripper: m.dripper, espresso: m.isEspresso) }

    var title: String {
        switch self {
        case .v60: return "V60"
        case .switchDripper: return "Switch"
        case .espresso: return "Espresso"
        }
    }

    var color: Color {
        switch self {
        case .v60: return NB.orange
        case .switchDripper: return NB.purple
        case .espresso: return NB.pink
        }
    }

    var art: NBArtKind {
        switch self {
        case .v60: return .v60()
        case .switchDripper: return .switchDripper(open: false)
        case .espresso: return .espressoCup
        }
    }
}
