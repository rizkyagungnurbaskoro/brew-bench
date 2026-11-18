import SwiftUI
import SwiftData

/// Dosis kopi dan roast. Dipakai di Pagi, daftar resep, dan detail resep.
@MainActor
struct DoseControls: View {
    @EnvironmentObject private var app: AppState
    var espresso: Bool = false

    private var chips: [Int] { espresso ? [15, 16, 18, 20, 22] : [12, 15, 18, 20, 25] }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    NBLabel("Dosis kopi")
                    Text("\(app.dose) g")
                        .font(.nbMono(48, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(NB.ink)
                }
                Spacer()
                NBRoundButton(systemName: "minus", label: "Kurangi 1 gram") { app.dose = max(10, app.dose - 1) }
                NBRoundButton(systemName: "plus", label: "Tambah 1 gram") { app.dose = min(30, app.dose + 1) }
            }
            HStack(spacing: 6) {
                ForEach(chips, id: \.self) { c in
                    NBChip(title: "\(c) g", selected: app.dose == c) { app.dose = c }
                        .frame(maxWidth: .infinity)
                }
            }
            RoastPicker()
        }
    }
}

@MainActor
struct RoastPicker: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NBLabel("Roast")
            NBSegment(options: [(value: Roast.light, title: "Light"), (value: Roast.medium, title: "Medium")], selection: $app.roast)
        }
    }
}

/// Kekuatan dan rasio untuk satu resep.
@MainActor
struct RatioControls: View {
    @EnvironmentObject private var app: AppState
    let recipe: RecipeSummary

    var body: some View {
        let manual = app.ratioOverride(for: recipe) != nil
        let eff = app.effectiveRatio(for: recipe)
        VStack(alignment: .leading, spacing: 14) {
            if !recipe.isEspresso {
                VStack(alignment: .leading, spacing: 8) {
                    NBLabel("Kekuatan")
                    NBSegment(options: [(value: Strength.ringan, title: "Ringan"), (value: Strength.pas, title: "Pas"), (value: Strength.kuat, title: "Kuat")],
                              selection: $app.strength,
                              disabled: manual || recipe.fixedRatio)
                }
            }
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    NBLabel(recipe.isEspresso ? "Rasio hasil" : "Rasio total")
                    Text(recipe.fixedRatio ? "Tetap \(fmtRatio(recipe.baseRatio))" : fmtRatio(eff))
                        .font(.nbMono(28))
                        .foregroundStyle(NB.ink)
                    Text(hint(manual: manual, eff: eff))
                        .font(.nbSmall)
                        .foregroundStyle(NB.ink)
                }
                Spacer(minLength: 0)
                if !recipe.fixedRatio {
                    NBRoundButton(systemName: "minus", label: "Rasio lebih pekat") { step(-0.5, eff: eff) }
                    NBRoundButton(systemName: "plus", label: "Rasio lebih encer") { step(0.5, eff: eff) }
                    NBChip(title: "Auto", selected: !manual) { app.setRatio(nil, for: recipe) }
                }
            }
            .padding(14)
            .nbBox(NB.blue, radius: 16, shadow: 3)
            .padding(.trailing, 3)
        }
    }

    private func hint(manual: Bool, eff: Double) -> String {
        if recipe.fixedRatio { return "Resep konsentrat. Atur kekuatan lewat tombol Kekuatan." }
        let total = Int((Double(app.dose) * eff).rounded())
        return (recipe.isEspresso ? "Hasil " : "Total ") + "\(total) g" + (manual ? ". Diatur manual." : ". Auto.")
    }

    private func step(_ delta: Double, eff: Double) {
        let lo = recipe.isEspresso ? 1.0 : 13.0
        let hi = recipe.isEspresso ? 3.5 : 18.0
        let next = ((eff + delta) * 2).rounded() / 2
        app.setRatio(min(hi, max(lo, next)), for: recipe)
    }
}

/// Baris resep yang bisa diketuk (dipakai di Pagi).
@MainActor
struct RecipeRow: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var engineStore: EngineStore
    @EnvironmentObject private var router: Router
    let recipe: RecipeSummary
    var fill: Color = NB.surface

    var body: some View {
        Button {
            router.openRecipe(recipe.id)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(recipe.name).font(.nbH3).foregroundStyle(NB.ink)
                    Text(numbers).font(.nbMono(12, weight: .regular)).foregroundStyle(NB.muted)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundStyle(NB.ink)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(NB.yellow))
                    .overlay(Circle().stroke(NB.ink, lineWidth: 2))
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 64)
            .nbBox(fill, radius: 16, shadow: 3)
            .padding(.trailing, 3)
            .padding(.bottom, 3)
        }
        .buttonStyle(.plain)
    }

    private var numbers: String {
        let ratio = app.ratioOverride(for: recipe)
        guard let m = engineStore.engine.build(id: recipe.id, dose: Double(app.dose), roast: app.roast, strength: app.strength, ratio: ratio) else { return "" }
        return "\(app.dose) g · \(fmtRatio(app.effectiveRatio(for: recipe))) · \(m.finishText)"
    }
}

/// Memilih beans yang sedang dipakai dan mengatur roast otomatis.
@MainActor
func selectBean(_ bean: Bean, app: AppState) {
    if app.todayBeanID == bean.id.uuidString {
        app.todayBeanID = nil
    } else {
        app.todayBeanID = bean.id.uuidString
        app.roast = bean.roastKind
    }
}

func recipeAccent(_ r: RecipeSummary) -> Color {
    if r.exp { return NB.lime }
    if r.isEspresso { return NB.pink }
    return r.isIced ? NB.blue : NB.orange
}
