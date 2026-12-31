import Foundation
import SwiftData

/// Bean awal dari lineup lo. Hanya dibuat sekali di instalasi pertama.
enum SeedData {
    private static let flag = "seeded.beans.v1"

    static func seedBeansIfNeeded(_ context: ModelContext) {
        guard !BetaConfig.isBeta else { return }   // a beta install starts empty: no personal lineup
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: flag) else { return }
        let existing = (try? context.fetchCount(FetchDescriptor<Bean>())) ?? 0
        if existing == 0 {
            for b in defaultBeans() { context.insert(b) }
            try? context.save()
        }
        defaults.set(true, forKey: flag)
    }

    /// ID tetap supaya perangkat kedua tidak membuat salinan ganda saat sinkron.
    private static func seedID(_ s: String) -> UUID { UUID(uuidString: s) ?? UUID() }

    /// Waktu edit lama supaya perubahan lo di perangkat lain selalu menang saat konflik.
    private static let seedEpoch = Date(timeIntervalSince1970: 1_700_000_000)

    static func defaultBeans() -> [Bean] {
        let list: [Bean] = [
            Bean(id: seedID("6F1D2B10-0001-4A10-9C01-000000000001"), name: "Ethiopia Bura Baturo (Kebele)", short: "Bura Baturo", roaster: "Herd Coffee Roaster", roast: "light",
                 notes: ["anaerobic natural", "mandarin", "kaffir lime", "geranium"],
                 about: "Natural anaerobik dengan notes jeruk mandarin, daun jeruk purut, dan geranium. Label menandainya cerah (bright), jadi lebih enak kalau kecerahannya dijaga.",
                 recipeIDs: ["japanese", "hoffmann", "tonic", "espModern", "espTonic"],
                 tip: "Kalau terasa terlalu tajam, coba rasio 1:17 atau turunkan suhu 1 sampai 2°C. Untuk espresso mulai dari 1:2,5."),
            Bean(id: seedID("6F1D2B10-0002-4A10-9C01-000000000002"), name: "The Black Sheep", short: "Black Sheep", roaster: "Herd Coffee Roaster", roast: "light",
                 notes: ["oolong", "cherry", "caramel"],
                 about: "Notes oolong, cherry, dan karamel. Lebih manis dan lembut dibanding beans cerah, aroma teh-nya cocok untuk seduh rendam.",
                 recipeIDs: ["switchIced", "classic", "fourSix", "espClassic", "espMilk"],
                 tip: "Karamelnya muncul lebih jelas di rasio agak rapat (1:15) dan di susu."),
            Bean(id: seedID("6F1D2B10-0003-4A10-9C01-000000000003"), name: "Yirgacheffe Koke Violet", short: "Koke Violet", roaster: "TTKR Roasting Co.", roast: "light",
                 notes: ["Ethiopia", "single origin"],
                 about: "Single origin Ethiopia dari Yirgacheffe, kemasan 100 g. Notes rasa dan proses tidak terbaca di foto. Yirgacheffe umumnya floral dan sitrus.",
                 recipeIDs: ["hoffmann", "wbrc", "japanese", "espModern"],
                 tip: "Mulai dari Hoffmann atau WBrC dengan suhu 94 sampai 96°C untuk light roast, lalu sesuaikan dengan rasa."),
            Bean(id: seedID("6F1D2B10-0004-4A10-9C01-000000000004"), name: "Colombia Quebraditas Lot 329", short: "Quebraditas 329", roaster: "Selective Coffee Roasters", roast: "light",
                 notes: ["Ombligon", "anaerobic natural", "1800 m", "cherry", "stone fruit", "chocolate"],
                 about: "Varietas Ombligon, anaerobic natural di 1800 m. Notes cherry, buah batu, dan cokelat. Anaerobic natural biasanya pekat dan manis, dengan sedikit sisi fermentasi.",
                 recipeIDs: ["switchIced", "classic", "fourSix", "espClassic", "espIcedLatte"],
                 tip: "Kalau terasa terlalu funky atau berat, kasarin 2 klik atau turunkan suhu 1 sampai 2°C."),
            Bean(id: seedID("6F1D2B10-0005-4A10-9C01-000000000005"), name: "Kodu Lot 04-02", short: "Kodu 04-02", roaster: "Kodu", roast: "light",
                 notes: ["apricot", "sugarcane", "raisin"],
                 about: "Notes yang terbaca: apricot, sugarcane, dan raisin. Detail origin dan proses kurang jelas di foto.",
                 recipeIDs: ["fourSix", "classic", "switchIced", "espClassic"],
                 tip: "Pakai 4:6 dan geser pour 1 lebih kecil kalau mau lebih manis."),
            Bean(id: seedID("6F1D2B10-0006-4A10-9C01-000000000006"), name: "Tropi Frutty", short: "Tropi Frutty", roaster: "Two Hands Full", roast: "light",
                 notes: ["100% Ethiopia natural", "peach", "tropical fruits", "orange blossom"],
                 about: "Label menulis 100% Ethiopia natural dengan notes peach, buah tropis, dan orange blossom. Ada tulisan kecil espresso di atas label.",
                 recipeIDs: ["espModern", "espTonic", "japanese", "espIcedAmericano"],
                 tip: "Natural buah tropis seperti ini enak di espresso tonic dan Japanese Iced.")
        ]
        for b in list { b.updatedAt = seedEpoch }
        return list
    }
}
