import Foundation

/// Aturan kecil yang menyesuaikan titik awal resep dengan bean. Setiap penyesuaian punya satu baris penjelasan.
/// Engine sudah membedakan roast light dan medium; aturan ini hanya menambah yang belum ditangani engine:
/// roast di luar dua kelompok itu, kepadatan (ketinggian), proses, dan umur sejak roast.
enum BeanRules {
    struct Input: Equatable {
        var roastLevel: String?
        var process: String?
        var altitudeM: Int?
        var daysOffRoast: Int?
        var espresso: Bool
    }

    struct Adjustment: Equatable {
        /// Perubahan suhu air dalam °C.
        var tempDeltaC: Int = 0
        /// Perubahan giling dalam klik engine (R3). Negatif = lebih halus.
        var grindClicks: Int = 0
        /// Perubahan lama bloom dalam detik (hanya filter).
        var bloomDeltaSec: Int = 0
        /// Penjelasan satu baris per aturan yang aktif.
        var lines: [String] = []

        var isEmpty: Bool { tempDeltaC == 0 && grindClicks == 0 && bloomDeltaSec == 0 && lines.isEmpty }
    }

    static let tempLimit = -3...2
    static let grindLimit = -4...4

    /// Kelompok roast engine untuk tingkat roast katalog.
    static func engineRoast(for level: String?) -> String? {
        switch normalized(level) {
        case "light", "medium-light", "omni": return "light"
        case "medium", "medium-dark", "dark": return "medium"
        default: return nil
        }
    }

    static func adjust(_ i: Input) -> Adjustment {
        var a = Adjustment()
        switch normalized(i.roastLevel) {
        case "medium-dark":
            a.tempDeltaC -= 1; a.grindClicks += 2
            a.lines.append("Roast medium-dark lebih mudah larut: suhu 1°C lebih rendah, giling 2 klik lebih kasar.")
        case "dark":
            a.tempDeltaC -= 2; a.grindClicks += 3
            a.lines.append("Roast dark cepat terekstrak dan mudah pahit: suhu 2°C lebih rendah, giling 3 klik lebih kasar.")
        default: break
        }

        if let alt = i.altitudeM, alt >= 1800 {
            a.tempDeltaC += 1; a.grindClicks -= 1
            a.lines.append("Ditanam di \(alt) m, biasanya lebih padat: suhu 1°C lebih tinggi, giling 1 klik lebih halus.")
        }

        let p = normalized(i.process)
        if p.contains("anaerob") {
            a.tempDeltaC -= 1; a.grindClicks += 2
            a.lines.append("Proses anaerobik cepat mengeluarkan rasa fermentasi: kontak lebih singkat, suhu 1°C lebih rendah, giling 2 klik lebih kasar.")
        } else if p.contains("natural") {
            a.grindClicks += 1
            a.lines.append("Proses natural mudah terasa berat: giling 1 klik lebih kasar supaya kontak lebih singkat.")
        }

        if let d = i.daysOffRoast {
            if i.espresso {
                if d < 7 {
                    a.lines.append("Baru \(d) hari setelah roast: shot espresso cenderung berbusa dan tidak stabil. Idealnya tunggu 7–21 hari.")
                } else if d > 45 {
                    a.grindClicks -= 1
                    a.lines.append("Sudah \(d) hari setelah roast: shot mengalir lebih cepat dan crema tipis, giling 1 klik lebih halus.")
                }
            } else {
                if d < 4 {
                    a.bloomDeltaSec += 15
                    a.lines.append("Baru \(d) hari setelah roast, masih banyak CO2: bloom 15 detik lebih lama.")
                } else if d > 30 {
                    a.bloomDeltaSec -= 10; a.grindClicks -= 1
                    a.lines.append("Sudah \(d) hari setelah roast: bloom 10 detik lebih singkat, giling 1 klik lebih halus.")
                }
            }
        }

        a.tempDeltaC = min(tempLimit.upperBound, max(tempLimit.lowerBound, a.tempDeltaC))
        a.grindClicks = min(grindLimit.upperBound, max(grindLimit.lowerBound, a.grindClicks))
        if i.espresso { a.bloomDeltaSec = 0 }
        return a
    }

    private static func normalized(_ s: String?) -> String {
        (s ?? "").lowercased().trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "-")
    }
}

extension Bean {
    func ruleInput(espresso: Bool) -> BeanRules.Input {
        BeanRules.Input(roastLevel: roastLevel, process: process, altitudeM: altitudeM, daysOffRoast: ageDays, espresso: espresso)
    }
}
