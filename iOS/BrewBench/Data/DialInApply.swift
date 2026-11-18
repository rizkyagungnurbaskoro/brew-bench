import Foundation

/// Menghubungkan aturan DialIn dengan state app: membuat konteks, teks judul dalam satuan grinder pengguna,
/// dan menerapkan perubahan ke resep (giling, suhu, rasio, dosis, rendam, hasil).
@MainActor
enum DialInApply {
    static func clicksNow(_ m: BrewModel, app: AppState) -> Int { max(0, m.clicks + app.clickOffset(for: m.id)) }

    static func tempNow(_ m: BrewModel, app: AppState) -> Int { Int(m.temp) + app.tempOffset(for: m.id) }

    static func context(recipe: RecipeSummary, model m: BrewModel, tastes: Set<Taste>, rating: Int, dose: Double, ratio: Double,
                        tempC: Double, seconds: Double?, yieldG: Double?) -> DialIn.Context {
        let steep = m.steepSeconds.map { $0 }
        return DialIn.Context(method: DialIn.Method(BrewMethod(recipe)), tastes: tastes, rating: rating, dose: dose, ratio: ratio,
                              tempC: tempC, fixedRatio: recipe.fixedRatio, totalSeconds: (seconds ?? 0) > 0 ? seconds : nil,
                              window: m.timeWindow, steepSeconds: steep, yieldG: yieldG,
                              targetYieldG: recipe.isEspresso ? dose * ratio : nil)
    }

    /// Konteks dari seduhan tersimpan. Model dibangun ulang dengan dosis, roast, dan rasio seduhan itu.
    static func context(for brew: Brew, engine: RecipeEngine, app: AppState) -> (DialIn.Context, RecipeSummary, BrewModel)? {
        guard let recipe = engine.recipe(brew.recipeID),
              let model = engine.build(id: recipe.id, dose: brew.dose, roast: Roast(rawValue: brew.roast) ?? .light,
                                       strength: app.strength, ratio: recipe.fixedRatio ? nil : brew.ratio) else { return nil }
        let tastes = Set(brew.tags.compactMap(Taste.init(tag:)))
        let ctx = context(recipe: recipe, model: model, tastes: tastes, rating: brew.rating, dose: brew.dose, ratio: brew.ratio,
                          tempC: brew.waterTempC ?? model.temp, seconds: Double(brew.seconds), yieldG: brew.actualYieldG)
        return (ctx, recipe, model)
    }

    /// Judul singkat perubahan, dalam satuan grinder dan dengan angka hasil akhirnya.
    static func headline(_ s: DialIn.Suggestion, recipe: RecipeSummary, model m: BrewModel, app: AppState, grinder: Grinder) -> String {
        switch s.change {
        case .keep:
            return "Ulangi setelan yang sama"
        case .grind(let d):
            return "Giling " + GrindConverter.changeText(engineDelta: d, fromEngine: clicksNow(m, app: app),
                                                         method: GrindConverter.method(espresso: m.isEspresso), grinder: grinder)
        case .temp(let d):
            return "Suhu \(d > 0 ? "+" : "")\(d)°C, jadi \(tempNow(m, app: app) + d)°C"
        case .ratio(let d):
            let next = app.effectiveRatio(for: recipe) + d
            return "Rasio \(fmtRatio(next)) (\(d < 0 ? "lebih pekat" : "lebih encer"))"
        case .dose(let d):
            return "Dosis \(d > 0 ? "+" : "")\(d) g, jadi \(app.dose(for: recipe) + d) g"
        case .steep(let d):
            return "Buka katup \(abs(d)) detik lebih \(d > 0 ? "lambat" : "cepat")"
        case .yield(let d):
            let target = Double(app.dose(for: recipe)) * app.effectiveRatio(for: recipe)
            return "Hasil \(d > 0 ? "+" : "")\(Int(d)) g, jadi \(Int((target + d).rounded())) g"
        case .technique(let t):
            return t
        }
    }

    /// Terapkan perubahan ke resep. Teknik tidak mengubah angka.
    static func apply(_ s: DialIn.Suggestion, recipe: RecipeSummary, model m: BrewModel, app: AppState) {
        switch s.change {
        case .keep, .technique: break
        case .grind(let d): app.setClickOffset(app.clickOffset(for: m.id) + d, for: m.id)
        case .temp(let d): app.setTempOffset(app.tempOffset(for: m.id) + d, for: m.id)
        case .ratio(let d):
            let lo = recipe.isEspresso ? 1.0 : 13.0, hi = recipe.isEspresso ? 3.5 : 18.0
            app.setRatio(min(hi, max(lo, app.effectiveRatio(for: recipe) + d)), for: recipe)
        case .dose(let d): app.setDose(app.dose(for: recipe) + d, espresso: recipe.isEspresso)
        case .steep(let d): app.setSteepOffset(app.steepOffset(for: m.id) + d, for: m.id)
        case .yield(let d):
            let dose = Double(app.dose(for: recipe))
            guard dose > 0 else { return }
            let next = ((dose * app.effectiveRatio(for: recipe) + d) / dose * 10).rounded() / 10
            app.setRatio(min(3.5, max(1.0, next)), for: recipe)
        }
    }
}

extension Brew {
    var tastes: Set<Taste> { Set(tags.compactMap(Taste.init(tag:))) }
}
