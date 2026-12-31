import SwiftUI
import SwiftData

/// Garis waktu dial-in satu bean: seduhan 1, 2, 3... dengan perubahan yang dicoba dan nilainya.
/// Seduhan dengan nilai tertinggi ditandai "Dialed in" dan bisa jadi titik awal.
@MainActor
struct BeanTimelineView: View {
    let bean: Bean

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var engineStore: EngineStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var gearStore: GearStore
    @Query(filter: #Predicate<Brew> { $0.deletedAt == nil }, sort: \Brew.brewedAt) private var allBrews: [Brew]

    private var brews: [Brew] { allBrews.filter { $0.beanID == bean.id } }

    /// Nilai tertinggi; kalau sama, yang paling baru.
    static func best(_ brews: [Brew]) -> Brew? {
        brews.filter { $0.rating > 0 }.max { a, b in a.rating == b.rating ? a.brewedAt < b.brewedAt : a.rating < b.rating }
    }

    var body: some View {
        let list = brews
        let best = Self.best(list)
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.section) {
                HStack(alignment: .top, spacing: NBSpace.m) {
                    NBArtBadge(kind: .bean, fill: NB.surface, size: 56)
                    VStack(alignment: .leading, spacing: NBSpace.xxs) {
                        NBLabel("Dial-in")
                        Text(bean.name).font(.nbTitle).foregroundStyle(NB.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.nbStrong) }
                        .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.pill, minHeight: 44, hPadding: NBSpace.s))
                        .accessibilityLabel("Tutup")
                }
                if list.isEmpty {
                    NBEmptyState(art: .droplet, title: "Belum ada seduhan",
                                 message: "Pilih bean ini di resep, seduh, lalu catat rasanya. Setiap seduhan muncul di sini dengan perubahan yang dicoba.")
                }
                if let best { dialedIn(best) }
                ForEach(Array(list.enumerated()), id: \.element.id) { i, b in
                    node(index: i + 1, brew: b, isBest: b.id == best?.id, isLast: i == list.count - 1)
                }
            }
            .nbSheetPage()
        }
        .background(NB.bg.ignoresSafeArea())
        .nbTypeCap()
    }

    private func dialedIn(_ b: Brew) -> some View {
        NBCard(fill: NB.lime) {
            NBSectionHeader(title: "Dialed in", systemName: "checkmark.seal.fill", fill: NB.green, compact: true)
            Text("\(b.recipeName) · \(settings(b))").font(.nbMonoBody).foregroundStyle(NB.ink)
            Text("Seduhan terbaik dengan bean ini (\(b.rating) bintang). Mulai dari sini untuk cangkir berikutnya.")
                .font(.nbSmall).foregroundStyle(NB.ink)
            Button { startFrom(b) } label: { Label("Mulai dari setelan ini", systemImage: "play.fill").frame(maxWidth: .infinity) }
                .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 52))
        }
    }

    private func node(index: Int, brew b: Brew, isBest: Bool, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: NBSpace.s) {
            VStack(spacing: 0) {
                Text("\(index)").font(.nbMonoValue).foregroundStyle(NB.ink)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(isBest ? NB.lime : NB.surface))
                    .overlay(Circle().stroke(NB.ink, lineWidth: NB.border))
                if !isLast { Rectangle().fill(NB.ink).frame(width: NB.border).frame(maxHeight: .infinity) }
            }
            VStack(alignment: .leading, spacing: NBSpace.xxs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(b.recipeName).font(.nbH3).foregroundStyle(NB.ink)
                    Spacer(minLength: 0)
                    if b.rating > 0 {
                        HStack(spacing: 0) { ForEach(0..<b.rating, id: \.self) { _ in Image(systemName: "star.fill") } }
                            .font(.nbLabel).foregroundStyle(NB.ink)
                            .accessibilityElement().accessibilityLabel("\(b.rating) bintang")
                    }
                }
                Text(b.brewedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute())).font(.nbMonoSmall).foregroundStyle(NB.muted)
                Text(settings(b)).font(.nbMonoBody).foregroundStyle(NB.ink)
                if let change = b.changeSummary {
                    NBTag(text: change, fill: NB.yellow, systemImage: "wand.and.stars")
                }
                if !b.tastes.isEmpty {
                    FlowLayout(spacing: NBSpace.xxs) {
                        ForEach(Taste.allCases.filter { b.tastes.contains($0) }, id: \.self) { t in
                            NBTag(text: t.title, fill: t.isPositive ? NB.green : NB.pink, systemImage: t.icon)
                        }
                    }
                }
                if isBest { NBTag(text: "Dialed in", fill: NB.lime, systemImage: "checkmark.seal.fill") }
            }
            .padding(.bottom, NBSpace.m)
        }
        .accessibilityElement(children: .combine)
    }

    private func settings(_ b: Brew) -> String {
        let espresso = engineStore.engine.recipe(b.recipeID)?.isEspresso ?? false
        var parts = ["\(Int(b.dose)) g", fmtRatio(b.ratio), gearStore.gear.grinder.settingText(engineClicks: b.clicks, espresso: espresso)]
        if let t = b.waterTempC { parts.append("\(Int(t))°C") }
        if b.seconds > 0 { parts.append(fmtClock(Double(b.seconds))) }
        return parts.joined(separator: " · ")
    }

    /// Muat ulang setelan seduhan terbaik lalu langsung buka mode brew.
    private func startFrom(_ b: Brew) {
        let espresso = engineStore.engine.recipe(b.recipeID)?.isEspresso ?? false
        Rebrew.load(b, app: app, engine: engineStore.engine,
                    beanTempDelta: BeanRules.adjust(bean.ruleInput(espresso: espresso)).tempDeltaC)
        app.todayBeanID = bean.id.uuidString
        dismiss()
        router.startBrewAfterDismiss(b.recipeID, highlight: "Setelan dialed in")
    }
}

/// Memuat setelan seduhan lama ke state app: dosis, roast, rasio, geseran klik, dan suhu.
@MainActor
enum Rebrew {
    /// `beanTempDelta`: penyesuaian suhu dari bean yang sama, supaya tidak dihitung dua kali saat brew.
    static func load(_ b: Brew, app: AppState, engine: RecipeEngine, beanTempDelta: Int = 0) {
        guard let recipe = engine.recipe(b.recipeID) else { return }
        app.setDose(Int(b.dose.rounded()), espresso: recipe.isEspresso)
        app.roast = Roast(rawValue: b.roast) ?? .light
        app.setRatio(recipe.fixedRatio ? nil : b.ratio, for: recipe)
        if let base = engine.build(id: recipe.id, dose: Double(app.dose(for: recipe)), roast: app.roast,
                                   strength: app.strength, ratio: app.ratioOverride(for: recipe)) {
            app.setClickOffset(b.clicks - base.clicks, for: recipe.id)
            if let t = b.waterTempC { app.setTempOffset(Int(t.rounded()) - Int(base.temp) - beanTempDelta, for: recipe.id) }
        }
    }
}
