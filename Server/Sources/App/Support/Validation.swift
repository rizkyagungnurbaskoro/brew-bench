import Foundation
import BrewShared

/// Membersihkan data dari klien sebelum disimpan: batas panjang, rentang angka, nilai yang boleh.
enum Validation {
    static func clip(_ s: String, _ n: Int) -> String { String(s.prefix(n)) }
    static func clipList(_ a: [String], count: Int, each: Int) -> [String] { a.prefix(count).map { clip($0, each) } }
    static func roast(_ s: String) -> String { s == "medium" ? "medium" : "light" }

    static func bean(_ b: BeanDTO) -> BeanDTO {
        var d = b
        d.name = clip(b.name, 120)
        d.short = clip(b.short, 40)
        d.roaster = clip(b.roaster, 120)
        d.roast = roast(b.roast)
        d.roastDate = b.roastDate.map { clip($0, 10) }
        d.notes = clipList(b.notes, count: 12, each: 60)
        d.about = clip(b.about, 1000)
        d.recipeIDs = clipList(b.recipeIDs, count: 24, each: 40)
        d.tip = clip(b.tip, 500)
        return d
    }

    static func brew(_ b: BrewDTO) -> BrewDTO {
        var d = b
        d.recipeID = clip(b.recipeID, 40)
        d.recipeName = clip(b.recipeName, 120)
        d.dose = min(60, max(5, b.dose.isFinite ? b.dose : 20))
        d.roast = roast(b.roast)
        d.ratio = min(30, max(0.5, b.ratio.isFinite ? b.ratio : 16))
        d.clicks = min(400, max(0, b.clicks))
        d.seconds = min(7200, max(0, b.seconds))
        d.beanName = clip(b.beanName, 120)
        d.rating = min(5, max(0, b.rating))
        d.tags = clipList(b.tags, count: 12, each: 30)
        d.note = clip(b.note, 2000)
        return d
    }

    static func email(_ raw: String) -> String? {
        let e = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard e.count >= 5, e.count <= 254, e.contains("@"), !e.contains(" ") else { return nil }
        let parts = e.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !parts[1].hasPrefix("."), !parts[1].hasSuffix(".") else { return nil }
        return e
    }
}
