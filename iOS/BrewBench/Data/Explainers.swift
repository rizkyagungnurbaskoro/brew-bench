import Foundation

/// Penjelasan singkat untuk pemula. Dipakai di Belajar dan sebagai tautan "Apa artinya?" di saran dial-in.
enum ExplainerTopic: String, CaseIterable, Identifiable, Hashable {
    case extraction, ratio, time, channeling, immersion

    var id: String { rawValue }

    var title: String {
        switch self {
        case .extraction: return "Apa itu ekstraksi"
        case .ratio: return "Rasio: kopi dan air"
        case .time: return "Kenapa waktu penting"
        case .channeling: return "Channeling"
        case .immersion: return "Rendam dan katup Switch"
        }
    }

    var icon: String {
        switch self {
        case .extraction: return "drop.fill"
        case .ratio: return "scalemass.fill"
        case .time: return "timer"
        case .channeling: return "bolt.fill"
        case .immersion: return "arrow.left.arrow.right"
        }
    }

    var summary: String {
        switch self {
        case .extraction: return "Seberapa banyak rasa yang larut dari bubuk ke air."
        case .ratio: return "Berapa gram air (atau hasil espresso) untuk tiap gram kopi."
        case .time: return "Waktu adalah petunjuk cepat seberapa jauh ekstraksi berjalan."
        case .channeling: return "Air menerobos lewat satu jalur, jadi bubuk tidak terekstrak rata."
        case .immersion: return "Di Switch, kopi direndam dulu, baru dialirkan saat katup dibuka."
        }
    }

    var paragraphs: [String] {
        switch self {
        case .extraction:
            return ["Saat air menyentuh bubuk, rasa larut berurutan: asam keluar duluan, lalu manis, lalu pahit dan sepat.",
                    "Kurang terekstrak rasanya asam, tipis, atau kosong. Terlalu terekstrak rasanya pahit, kering, atau datar.",
                    "Untuk menambah ekstraksi: giling lebih halus, air lebih panas, atau kontak lebih lama. Untuk mengurangi: kebalikannya. Ubah satu hal saja per seduhan."]
        case .ratio:
            return ["Untuk V60, rasio 1:16 artinya 16 g air untuk 1 g kopi. Angka lebih besar membuat cangkir lebih ringan.",
                    "Untuk espresso, rasio dihitung dari hasil di cangkir: 18 g kopi dengan rasio 1:2 berarti sekitar 36 g espresso.",
                    "Rasio mengatur kekuatan rasa. Kalau terasa encer, rasio lebih pekat membantu; kalau terlalu kuat, tambah air atau hasil."]
        case .time:
            return ["Air yang lebih lama melewati bubuk menarik lebih banyak rasa. Waktu total jadi cara mudah melihat apakah gilingan pas.",
                    "Terlalu cepat biasanya berarti gilingan terlalu kasar; terlalu lama biasanya terlalu halus.",
                    "Waktu adalah petunjuk, bukan tujuan. Kalau rasanya sudah enak, waktu sedikit di luar target tidak masalah."]
        case .channeling:
            return ["Air selalu mencari jalan paling mudah. Kalau bubuk tidak rata, air menerobos lewat celah dan sebagian bubuk tidak tersentuh.",
                    "Hasilnya aneh: shot bisa cepat tapi pahit, atau asam dan pahit sekaligus. Kadang terlihat semburan atau aliran miring.",
                    "Cara mencegah: aduk bubuk di basket (WDT) supaya tidak menggumpal, ratakan, lalu tamp lurus dan rata."]
        case .immersion:
            return ["Saat katup tertutup, semua air dan kopi bercampur seperti di French press. Ekstraksi berjalan merata dan mudah diulang.",
                    "Rendam lebih lama berarti ekstraksi lebih banyak. Membuka katup lebih cepat membuat rasa lebih ringan dan bersih.",
                    "Setelah katup dibuka, kopi mengalir melewati bubuk seperti pour over, jadi gilingan tetap memengaruhi waktu drawdown."]
        }
    }
}
