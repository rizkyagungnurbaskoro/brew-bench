import SwiftUI
import SwiftData
import BrewShared

@MainActor
struct JournalView: View {
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var app: AppState
    @Query(filter: #Predicate<Brew> { $0.deletedAt == nil }, sort: \Brew.brewedAt, order: .reverse) private var allBrews: [Brew]
    @Query(filter: #Predicate<Bean> { $0.deletedAt == nil }, sort: \Bean.name) private var beans: [Bean]

    /// Seduhan sesuai filter bean (dari tab Beans atau chip di atas daftar).
    private var brews: [Brew] {
        guard let id = router.journalBeanID else { return allBrews }
        return allBrews.filter { $0.beanID == id }
    }

    /// Bean yang punya seduhan, untuk chip filter.
    private var brewedBeans: [Bean] {
        let ids = Set(allBrews.compactMap(\.beanID))
        return beans.filter { ids.contains($0.id) }
    }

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

    @EnvironmentObject private var beanlog: BeanLogConnection
    @State private var showLocal = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NBSpace.section) {
                    if beanlog.isConnected {
                        NBSegment(options: [(false, L10n.BeanLog.title), (true, "Jurnal lokal")], selection: $showLocal)
                            .accessibilityIdentifier("journal.mode")
                    }
                    if beanlog.isConnected && !showLocal {
                        ConnectedJournalView()
                    } else {
                        localJournal
                    }
                }
                .nbPage()
            }
            .nbScreen()
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    @ViewBuilder
    private var localJournal: some View {
                    NBHeader(kicker: "\(brews.count) seduhan", title: "Jurnal")
                    if !brewedBeans.isEmpty { beanFilter }
                    if brews.isEmpty {
                        NBEmptyState(art: .droplet, title: "Belum ada catatan",
                                     message: "Seduh, tekan Selesai, lalu ketuk rasanya. Setelah beberapa seduhan, pola rasa lo mulai kelihatan.") {
                            Button { router.startBrew(app.lastRecipeID ?? "hoffmann") } label: {
                                Label("Seduh cangkir pertama", systemImage: "play.fill")
                            }
                            .buttonStyle(NBButtonStyle(fill: NB.lime))
                        }
                    } else {
                        // Nama resep bisa panjang, jadi "Paling sering" dapat baris sendiri dan boleh membungkus.
                        VStack(spacing: NBSpace.s) {
                            HStack(spacing: NBSpace.s) {
                                stat("Total", "\(brews.count)", NB.blue, "number")
                                stat("Rata-rata", average, NB.lime, "star.fill")
                            }
                            stat("Paling sering", topRecipe, NB.yellow, "trophy.fill")
                        }
                        ForEach(brews) { b in BrewCard(brew: b, showActions: true) }
                    }
    }

    private var beanFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: NBSpace.xs) {
                NBChip(title: "Semua bean", selected: router.journalBeanID == nil, fill: NB.lime) { router.journalBeanID = nil }
                ForEach(brewedBeans) { b in
                    NBChip(title: b.short.isEmpty ? b.name : b.short, selected: router.journalBeanID == b.id, fill: NB.green,
                           systemImage: "leaf.fill") { router.journalBeanID = router.journalBeanID == b.id ? nil : b.id }
                }
            }
            .padding(.vertical, NBSpace.xxs)
        }
    }

    private func stat(_ title: String, _ value: String, _ fill: Color, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: NBSpace.xxs) {
            HStack(spacing: NBSpace.xxs) {
                Image(systemName: icon).font(.nbLabel)
                NBLabel(title)
            }
            Text(value).font(.nbMonoValue)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(NB.ink)
        .padding(.horizontal, NBSpace.m)
        .padding(.vertical, NBSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nbBox(fill, radius: NBRadius.md)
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
    @EnvironmentObject private var gearStore: GearStore
    @State private var confirmDelete = false

    var body: some View {
        NBCard {
            HStack(alignment: .top, spacing: NBSpace.s) {
                NBMethodBadge(method: method, size: 40)
                VStack(alignment: .leading, spacing: NBSpace.xxs) {
                    Text(brew.recipeName).font(.nbH3).foregroundStyle(NB.ink)
                    Text(brew.brewedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                        .font(.nbMonoSmall).foregroundStyle(NB.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if brew.rating > 0 {
                    HStack(spacing: 0) {
                        ForEach(0..<brew.rating, id: \.self) { _ in Image(systemName: "star.fill") }
                    }
                    .font(.nbLabel).foregroundStyle(NB.ink)
                    .accessibilityElement()
                    .accessibilityLabel("\(brew.rating) bintang")
                }
            }
            Text(numbers).font(.nbMonoBody).foregroundStyle(NB.ink)
            let gear = [brew.grinderName, brew.dripperName].compactMap { $0 }
            if !gear.isEmpty {
                Label(gear.joined(separator: " · "), systemImage: "wrench.and.screwdriver.fill").font(.nbSmall).foregroundStyle(NB.muted)
            }
            if !brew.beanName.isEmpty { NBTag(text: brew.beanName, fill: NB.green, systemImage: "leaf.fill") }
            if !brew.tags.isEmpty {
                FlowLayout(spacing: NBSpace.xs) { ForEach(brew.tags, id: \.self) { NBTag(text: $0, fill: NB.lime) } }
            }
            if !brew.note.isEmpty { Text(brew.note).font(.nbBody).foregroundStyle(NB.muted) }
            if showActions {
                FlowLayout(spacing: NBSpace.item) {
                    Button { rebrew() } label: { Label("Seduh lagi", systemImage: "arrow.counterclockwise") }
                        .buttonStyle(NBButtonStyle(fill: NB.lime, radius: NBRadius.md, minHeight: 44))
                    if confirmDelete {
                        Button { remove() } label: { Label("Ya, hapus", systemImage: "trash.fill") }
                            .buttonStyle(NBButtonStyle(fill: NB.pink, radius: NBRadius.md, minHeight: 44))
                        Button { confirmDelete = false } label: { Label("Batal", systemImage: "xmark") }
                            .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 44))
                    } else {
                        Button { confirmDelete = true } label: { Label("Hapus", systemImage: "trash") }
                            .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 44))
                    }
                }
            }
        }
    }

    private var method: BrewMethod {
        engineStore.engine.recipe(brew.recipeID).map(BrewMethod.init) ?? .v60
    }

    /// Setelan giling seduhan ini. Diterjemahkan ke grinder default hanya kalau seduhan memakai grinder itu;
    /// selain itu tampil apa adanya dalam klik R3 (angka yang disimpan).
    private var clicksText: String {
        let current = GearShelf.defaultItem(.grinder, in: context)
        if brew.grinderID == nil || brew.grinderID == current?.id {
            return gearStore.gear.grinder.settingText(engineClicks: brew.clicks, espresso: method == .espresso)
        }
        return "\(brew.clicks) klik R3"
    }

    private var numbers: String {
        var parts = ["\(Int(brew.dose)) g", fmtRatio(brew.ratio), "\(clicksText)"]
        if brew.seconds > 0 { parts.append(fmtClock(Double(brew.seconds))) }
        return parts.joined(separator: " · ")
    }

    /// Memuat ulang pengaturan seduhan ini: dosis, roast, rasio, dan geseran klik.
    /// Muat ulang setelan seduhan ini lalu langsung buka timer.
    private func rebrew() {
        guard engineStore.engine.recipe(brew.recipeID) != nil else { return }
        Rebrew.load(brew, app: app, engine: engineStore.engine)
        if let id = brew.beanID { app.todayBeanID = id.uuidString }
        router.startBrew(brew.recipeID, highlight: "Setelan dari \(brew.brewedAt.formatted(.dateTime.day().month(.abbreviated)))")
    }

    private func remove() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        brew.deletedAt = Date().roundedToMillis
        brew.touch()
        try? context.save()
        sync.scheduleSync()
    }
}
