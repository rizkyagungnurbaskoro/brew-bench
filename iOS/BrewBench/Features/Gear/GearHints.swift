import Foundation

/// Catatan persiapan yang menyesuaikan dengan peralatan pengguna. Fungsi murni supaya mudah dites.
enum GearHints {
    static func isSwitch(_ m: BrewModel) -> Bool { m.dripper.lowercased().contains("switch") }

    /// Total air panas dari spesifikasi resep ("Air" atau "Air panas"), dalam ml.
    static func hotWater(_ m: BrewModel) -> Int? {
        guard let spec = m.specs.first(where: { $0.k.lowercased().hasPrefix("air") }) else { return nil }
        return Int(spec.v.filter(\.isNumber))
    }

    static func prep(for m: BrewModel, dose: Int, gear: Gear) -> [String] {
        var out: [String] = []
        if m.isEspresso {
            if abs(dose - gear.basketSize) > 1 {
                out.append("Dosis \(dose) g, basket lo \(gear.basketSize) g. Idealnya dosis dalam 1 g dari ukuran basket supaya puck pas dengan shower screen.")
            }
            if !gear.hasEspressoMachine {
                out.append("Belum ada mesin espresso di peralatan lo. Resep ini tetap bisa dibaca sebagai bahan belajar.")
            }
            return out
        }

        if isSwitch(m) && !gear.hasSwitch {
            out.append("Resep ini butuh Hario Switch. Di V60 biasa, langkah tutup dan buka katup tidak bisa diikuti.")
        }
        switch gear.v60Material {
        case .ceramic: out.append("Dripper keramik menyerap banyak panas. Bilas dengan air panas sampai dripper terasa hangat, baru masukkan kopi.")
        case .glass: out.append("Dripper kaca menyerap panas. Bilas dengan air panas dulu supaya suhu seduh tidak turun.")
        case .metal: out.append("Dripper logam cepat panas dan cepat dingin. Bilas sebentar tepat sebelum menyeduh.")
        case .plastic: break
        }
        if !isSwitch(m), let max = gear.v60MaxDoseG, dose > max {
            out.append("\(dose) g melewati batas \(max) g untuk V60 lo. Kurangi dosis atau pakai ukuran lebih besar.")
        } else if !isSwitch(m) && gear.v60Size == .s01 && dose > 20 {
            out.append("\(dose) g cukup penuh untuk V60 01. Tuang lebih pelan supaya air tidak meluap.")
        }
        if isSwitch(m), let cap = gear.switchCapacityML, let water = hotWater(m), water > cap {
            out.append("Total air panas \(water) ml melebihi kapasitas Switch \(gear.switchSize.rawValue) (\(cap) mL). Air tidak muat sekaligus saat katup tertutup: pakai Switch 03 atau kurangi dosis.")
        }
        out.append(gear.scaleHasTimer
                   ? "Nolkan timbangan setelah kopi masuk. Tekan Mulai di app bersamaan dengan timer timbangan."
                   : "Timbangan tanpa timer: pakai timer app ini, tekan Mulai tepat saat tuangan pertama.")
        if !gear.kettleTempControl && m.temp > 0 {
            out.append("Kettle tanpa pengatur suhu: setelah mendidih, tunggu sebentar sampai kira-kira \(Int(m.temp))°C. Makin lama didiamkan, makin turun suhunya.")
        }
        if !gear.kettleGooseneck {
            out.append("Tanpa leher angsa, tuang pelan dari bibir kettle dan jaga alirannya tetap kecil.")
        }
        return out
    }
}
