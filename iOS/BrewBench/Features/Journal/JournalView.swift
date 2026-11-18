import SwiftUI
import SwiftData
import BrewShared

@MainActor
struct JournalView: View {
    @Query(filter: #Predicate<Brew> { $0.deletedAt == nil }, sort: \Brew.brewedAt, order: .reverse) private var brews: [Brew]

    private var rated: [Brew] { brews.filter { $0.rating > 0 } }

    private var average: String {
        guard !rated.isEmpty else { return "-" }
        let avg = Double(rated.map(\.rating).reduce(0, +)) / Double(rated.count)
        return String(format: "%.1f", avg)
    }

    private var topRecipe: String {
        let counts = Dictionary(grouping: brews, by: \.recipeName).mapValues(\.count)
        return counts.max(by: { $0.value < $1.value })?.key ?? "-"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    NBHeader(kicker: "\(brews.count) seduhan", title: "Jurnal")
                    if brews.isEmpty {
                        NBCard(fill: NB.yellow) {
                            Text("Belum ada catatan").font(.nbH3).foregroundStyle(NB.ink)
                            Text("Selesai brew, tekan Selesai, catat lalu simpan. Setelah beberapa seduhan, pola rasa lo mulai kelihatan.")
                                .font(.nbBody).foregroundStyle(NB.ink)
                        }
                    } else {
                        HStack(spacing: 10) {
                            stat("Total", "\(brews.count)", NB.blue)
                            stat("Rata-rata", average, NB.lime)
                            stat("Paling sering", topRecipe, NB.pink)
                        }
                        ForEach(brews) { b in BrewCard(brew: b, showActions: true) }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .nbScreen()
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func stat(_ title: String, _ value: String, _ fill: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased()).font(.system(size: 10, weight: .semibold, design: .monospaced))
            Text(value).font(.nbMono(18)).lineLimit(1).minimumScaleFactor(0.5)
        }
        .foregroundStyle(NB.ink)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nbBox(fill, radius: 14, shadow: 3)
        .padding(.trailing, 3)
        .padding(.bottom, 3)
    }
}

@MainActor
struct BrewCard: View {
    let brew: Brew
    var showActions: Bool = true

    @Environment(\.modelContext) private var context
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var engineStore: EngineStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var sync: SyncService
    @State private var confirmDelete = false

    var body: some View {
        NBCard {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(brew.recipeName).font(.nbH3).foregroundStyle(NB.ink)
                    Text(brew.brewedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                        .font(.nbMono(12, weight: .regular)).foregroundStyle(NB.muted)
                }
                Spacer()
                if brew.rating > 0 {
                    Text(String(repeating: "★", count: brew.rating))
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(NB.ink)
                }
            }
            Text(numbers).font(.nbMono(13, weight: .regular)).foregroundStyle(NB.ink)
            if !brew.beanName.isEmpty { NBTag(text: brew.beanName, fill: NB.purple) }
            if !brew.tags.isEmpty {
                FlowLayout(spacing: 6) { ForEach(brew.tags, id: \.self) { NBTag(text: $0, fill: NB.lime) } }
            }
            if !brew.note.isEmpty { Text(brew.note).font(.nbBody).foregroundStyle(NB.muted) }
            if showActions {
                HStack(spacing: 10) {
                    Button("Seduh lagi") { rebrew() }
                        .buttonStyle(NBButtonStyle(fill: NB.lime, radius: 12, minHeight: 44))
                    if confirmDelete {
                        Button("Ya, hapus") { remove() }
                            .buttonStyle(NBButtonStyle(fill: NB.pink, radius: 12, minHeight: 44))
                        Button("Batal") { confirmDelete = false }
                            .buttonStyle(NBButtonStyle(fill: NB.surface, radius: 12, minHeight: 44))
                    } else {
                        Button("Hapus") { confirmDelete = true }
                            .buttonStyle(NBButtonStyle(fill: NB.surface, radius: 12, minHeight: 44))
                    }
                }
            }
        }
    }

    private var numbers: String {
        var parts = ["\(Int(brew.dose)) g", fmtRatio(brew.ratio), "\(brew.clicks) klik"]
        if brew.seconds > 0 { parts.append(fmtClock(Double(brew.seconds))) }
        return parts.joined(separator: " · ")
    }

    /// Memuat ulang pengaturan seduhan ini: dosis, roast, rasio, dan geseran klik.
    private func rebrew() {
        guard let recipe = engineStore.engine.recipe(brew.recipeID) else { return }
        app.dose = min(30, max(10, Int(brew.dose.rounded())))
        app.roast = Roast(rawValue: brew.roast) ?? .light
        app.setRatio(recipe.fixedRatio ? nil : brew.ratio, for: recipe)
        if let base = engineStore.engine.build(id: recipe.id, dose: Double(app.dose), roast: app.roast,
                                               strength: app.strength, ratio: app.ratioOverride(for: recipe)) {
            app.setClickOffset(brew.clicks - base.clicks, for: recipe.id)
        }
        router.openRecipe(recipe.id)
    }

    private func remove() {
        brew.deletedAt = Date().roundedToMillis
        brew.touch()
        try? context.save()
        sync.scheduleSync()
    }
}
