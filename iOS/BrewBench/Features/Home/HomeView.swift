import SwiftUI
import SwiftData

@MainActor
struct HomeView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var engineStore: EngineStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var sync: SyncService
    @Query(filter: #Predicate<Bean> { $0.deletedAt == nil }, sort: \Bean.name) private var beans: [Bean]
    @Query(filter: #Predicate<Brew> { $0.deletedAt == nil }, sort: \Brew.brewedAt, order: .reverse) private var brews: [Brew]
    @Query(filter: #Predicate<FavoriteRecipe> { $0.isFavorite == true }) private var favorites: [FavoriteRecipe]
    @State private var showAccount = false

    private var todayBean: Bean? {
        guard let id = app.todayBeanID else { return nil }
        return beans.first(where: { $0.id.uuidString == id })
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case ..<11: return "Selamat pagi"
        case 11..<15: return "Selamat siang"
        case 15..<18: return "Selamat sore"
        default: return "Selamat malam"
        }
    }

    private var suggestedIDs: [String] {
        let engine = engineStore.engine
        let raw = todayBean?.recipeIDs ?? []
        let valid = raw.filter { engine.recipe($0) != nil }
        let list = valid.isEmpty ? ["japanese", "hoffmann", "espModern"] : valid
        return Array(list.prefix(3))
    }

    private var tip: String? {
        guard let l = engineStore.learn else { return nil }
        let all = (l.habits["v60"] ?? []) + (l.habits["esp"] ?? [])
        guard !all.isEmpty else { return nil }
        let day = Int(Date().timeIntervalSince1970 / 86400)
        return all[day % all.count]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    todayCard
                    favoritesSection
                    lastBrewsSection
                    if let tip { tipCard(tip) }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .nbScreen()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showAccount) { AccountView() }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)).uppercased())
                    .font(.nbLabel)
                    .tracking(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(NB.lime))
                    .overlay(Capsule().stroke(NB.ink, lineWidth: 2))
                    .padding(.bottom, 8)
                Text("\(greeting),")
                    .font(.system(size: 42, weight: .heavy, design: .rounded))
                Text("\(app.displayName).")
                    .font(.system(size: 42, weight: .heavy, design: .rounded))
                    .padding(.horizontal, 4)
                    .background(alignment: .bottom) { NB.lime.frame(height: 14).offset(y: -4) }
            }
            .foregroundStyle(NB.ink)
            Spacer()
            Button { showAccount = true } label: {
                Image(systemName: sync.isSyncing ? "arrow.triangle.2.circlepath" : "person.crop.circle")
                    .font(.system(size: 20, weight: .bold))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(NBButtonStyle(fill: NB.surface, radius: 24, minHeight: 48))
            .accessibilityLabel("Akun dan sinkron")
        }
    }

    private var todayCard: some View {
        NBCard(fill: NB.purple) {
            NBLabel("Bean hari ini")
            if beans.isEmpty {
                Text("Belum ada bean. Tambah di tab Beans.").font(.nbBody).foregroundStyle(NB.ink)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(beans) { bean in
                            let on = app.todayBeanID == bean.id.uuidString
                            Button { selectBean(bean, app: app) } label: {
                                Text(bean.short.isEmpty ? bean.name : bean.short)
                                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                                    .lineLimit(1)
                            }
                            .buttonStyle(NBButtonStyle(fill: on ? NB.lime : NB.surface, radius: 14, minHeight: 48))
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.trailing, 6)
                }
            }
            if let b = todayBean {
                Text(b.name + (b.ageNote.map { " · " + $0 } ?? "")).font(.nbSmall).foregroundStyle(NB.ink)
            }
            DoseControls()
            NBLabel("Saran resep")
            VStack(spacing: 10) {
                ForEach(suggestedIDs, id: \.self) { id in
                    if let r = engineStore.engine.recipe(id) { RecipeRow(recipe: r) }
                }
            }
        }
    }

    @ViewBuilder
    private var favoritesSection: some View {
        let ids = favorites.map(\.recipeID).sorted()
        if !ids.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Favorit").font(.nbH2).foregroundStyle(NB.ink)
                ForEach(ids.prefix(4), id: \.self) { id in
                    if let r = engineStore.engine.recipe(id) { RecipeRow(recipe: r) }
                }
            }
        }
    }

    @ViewBuilder
    private var lastBrewsSection: some View {
        if !brews.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Terakhir diseduh").font(.nbH2).foregroundStyle(NB.ink)
                    Spacer()
                    Button("Semua") { router.tab = .journal }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(NB.ink)
                }
                ForEach(brews.prefix(3)) { b in BrewCard(brew: b, showActions: false) }
            }
        }
    }

    private func tipCard(_ text: String) -> some View {
        NBCard(fill: NB.green) {
            NBLabel("Tip hari ini")
            Text(text).font(.nbBody).foregroundStyle(NB.ink)
        }
    }
}
