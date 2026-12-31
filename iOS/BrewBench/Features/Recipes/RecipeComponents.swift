import SwiftUI
import SwiftData

/// Dosis kopi dan roast. Dipakai di Pagi, daftar resep, dan detail resep.
@MainActor
struct DoseControls: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var gearStore: GearStore
    var espresso: Bool = false

    private var dose: Int { app.dose(espresso: espresso) }

    private var chips: [Int] {
        guard espresso else { return [12, 15, 18, 20, 25] }
        let b = gearStore.gear.basketSize
        return [b - 2, b - 1, b, b + 1, b + 2].filter { AppState.espDoseRange.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NBSpace.m) {
            HStack(spacing: NBSpace.item) {
                VStack(alignment: .leading, spacing: NBSpace.xxs) {
                    NBLabel(espresso ? "Dosis espresso" : "Dosis kopi")
                    HStack(alignment: .firstTextBaseline, spacing: NBSpace.xxs) {
                        Text("\(dose)").font(.nbWeight).monospacedDigit()
                        Text("g").font(.nbMonoBody)
                    }
                    .foregroundStyle(NB.ink)
                }
                Spacer(minLength: 0)
                NBRoundButton(systemName: "minus", label: "Kurangi 1 gram") { app.setDose(dose - 1, espresso: espresso) }
                NBRoundButton(systemName: "plus", label: "Tambah 1 gram") { app.setDose(dose + 1, espresso: espresso) }
            }
            // Satu baris rata kalau muat; kalau teks besar, chip membungkus ke baris berikutnya.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: NBSpace.xs) {
                    ForEach(chips, id: \.self) { c in doseChip(c).frame(maxWidth: .infinity) }
                }
                FlowLayout(spacing: NBSpace.xs) {
                    ForEach(chips, id: \.self) { c in doseChip(c) }
                }
            }
            RoastPicker()
        }
        .sensoryFeedback(.selection, trigger: dose)
    }

    private func doseChip(_ c: Int) -> some View {
        NBChip(title: "\(c) g", selected: dose == c, compact: true) { app.setDose(c, espresso: espresso) }
    }
}

@MainActor
struct RoastPicker: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: NBSpace.xs) {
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
        VStack(alignment: .leading, spacing: NBSpace.m) {
            if !recipe.isEspresso {
                VStack(alignment: .leading, spacing: NBSpace.xs) {
                    NBLabel("Kekuatan")
                    NBSegment(options: [(value: Strength.ringan, title: "Ringan"), (value: Strength.pas, title: "Pas"), (value: Strength.kuat, title: "Kuat")],
                              selection: $app.strength,
                              disabled: manual || recipe.fixedRatio)
                }
            }
            VStack(alignment: .leading, spacing: NBSpace.s) {
                VStack(alignment: .leading, spacing: NBSpace.xxs) {
                    NBLabel(recipe.isEspresso ? "Rasio hasil" : "Rasio total")
                    Text(recipe.fixedRatio ? "Tetap \(fmtRatio(recipe.baseRatio))" : fmtRatio(eff))
                        .font(.nbMonoLarge)
                        .foregroundStyle(NB.ink)
                    Text(hint(manual: manual, eff: eff))
                        .font(.nbSmall)
                        .foregroundStyle(NB.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !recipe.fixedRatio {
                    HStack(spacing: NBSpace.item) {
                        NBRoundButton(systemName: "minus", label: "Rasio lebih pekat") { step(-0.5, eff: eff) }
                        NBRoundButton(systemName: "plus", label: "Rasio lebih encer") { step(0.5, eff: eff) }
                        Spacer(minLength: 0)
                        NBChip(title: "Auto", selected: !manual) { app.setRatio(nil, for: recipe) }
                    }
                }
            }
            .padding(NBSpace.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nbBox(NB.blue, radius: NBRadius.md)
        }
    }

    private func hint(manual: Bool, eff: Double) -> String {
        if recipe.fixedRatio { return "Resep konsentrat. Atur kekuatan lewat tombol Kekuatan." }
        let total = Int((Double(app.dose(for: recipe)) * eff).rounded())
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
            HStack(spacing: NBSpace.s) {
                NBMethodBadge(method: BrewMethod(recipe), size: 40)
                VStack(alignment: .leading, spacing: NBSpace.xxs) {
                    Text(recipe.name).font(.nbH3).foregroundStyle(NB.ink)
                    Text(numbers).font(.nbMonoSmall).foregroundStyle(NB.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(.footnote, weight: .bold))
                    .foregroundStyle(NB.ink)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(NB.yellow))
                    .overlay(Circle().stroke(NB.ink, lineWidth: NB.border))
            }
            .padding(.horizontal, NBSpace.m)
            .padding(.vertical, NBSpace.m)
            .frame(maxWidth: .infinity, minHeight: 64)
            .nbBox(fill, radius: NBRadius.md)
        }
        .buttonStyle(.nbPress)
    }

    private var numbers: String {
        let ratio = app.ratioOverride(for: recipe)
        let dose = app.dose(for: recipe)
        guard let m = engineStore.engine.build(id: recipe.id, dose: Double(dose), roast: app.roast, strength: app.strength, ratio: ratio) else { return "" }
        return "\(dose) g · \(fmtRatio(app.effectiveRatio(for: recipe))) · \(m.finishText)"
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

func recipeAccent(_ r: RecipeSummary) -> Color { BrewMethod(r).color }
