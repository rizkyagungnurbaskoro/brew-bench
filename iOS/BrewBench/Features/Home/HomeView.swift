import SwiftUI
import SwiftData

@MainActor
struct HomeView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var engineStore: EngineStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var sync: SyncService
    @EnvironmentObject private var gearStore: GearStore
    @Query(filter: #Predicate<Bean> { $0.deletedAt == nil }, sort: \Bean.name) private var beans: [Bean]
    @Query(filter: #Predicate<Brew> { $0.deletedAt == nil }, sort: \Brew.brewedAt, order: .reverse) private var brews: [Brew]
    @Query(filter: #Predicate<FavoriteRecipe> { $0.isFavorite == true }) private var favorites: [FavoriteRecipe]
    @State private var showAccount = false
    @State private var showShelf = false
    @State private var explainer: ExplainerTopic?
    @EnvironmentObject private var beanlog: BeanLogConnection

    /// Resep untuk "Seduh sekarang": terakhir diseduh, lalu saran bean hari ini.
    private var primaryRecipe: RecipeSummary? {
        let engine = engineStore.engine
        for id in [app.lastRecipeID, brews.first?.recipeID].compactMap({ $0 }) + suggestedIDs {
            if let r = engine.recipe(id) { return r }
        }
        return engine.recipes.first
    }

    private var todaysBrew: Brew? { brews.first { Calendar.current.isDateInToday($0.brewedAt) } }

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
                VStack(alignment: .leading, spacing: NBSpace.xl) {
                    header
                    if beanlog.isConnected {
                        ConnectedHomeCard(recipe: primaryRecipe)
                    } else if let r = primaryRecipe { brewNowCard(r) }
                    // Mode BeanLog: jurnal lokal tidak dicampur ke Pagi.
                    if !beanlog.isConnected, let b = todaysBrew { todaysCupCard(b) }
                    quickAccess
                    favoritesSection
                    if let tip { tipCard(tip) }
                }
                .nbPage()
            }
            .nbScreen()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showAccount) { AccountView() }
            .sheet(isPresented: $showShelf) { GearShelfView() }
            .sheet(item: $explainer) { ExplainerSheet(topic: $0) }
            .onAppear {
                if ScreenshotRoute.is(.account) { showAccount = true }
                if ScreenshotRoute.is(.shelf, .gearpicker, .geardetail) { showShelf = true }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: NBSpace.s) {
            VStack(alignment: .leading, spacing: NBSpace.xxs) {
                NBKicker(text: Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .padding(.bottom, NBSpace.xs)
                // A beta install has no name yet: greet without a blank highlighted slot.
                let name = app.displayName.trimmingCharacters(in: .whitespaces)
                Text(name.isEmpty ? "\(greeting)." : "\(greeting),")
                    .font(.nbTitle)
                if !name.isEmpty {
                    Text("\(name).")
                        .font(.nbTitle)
                        .padding(.horizontal, NBSpace.xxs)
                        .background(alignment: .bottom) { NB.lime.frame(height: 10).offset(y: -5) }
                }
            }
            .foregroundStyle(NB.ink)
            Spacer(minLength: 0)
            Button { showShelf = true } label: {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.system(.title3, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(NBButtonStyle(fill: NB.yellow, radius: NBRadius.pill, minHeight: 48))
            .accessibilityLabel("Rak alat")
            Button { showAccount = true } label: {
                Image(systemName: sync.isSyncing ? "arrow.triangle.2.circlepath" : "person.crop.circle")
                    .font(.system(.title3, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.pill, minHeight: 48))
            .accessibilityLabel("Akun dan sinkron")
        }
    }

    // MARK: Aksi utama

    /// Satu aksi utama: seduh resep terakhir dengan bean dan alat sekarang. Dua ketukan sampai timer jalan.
    private func brewNowCard(_ r: RecipeSummary) -> some View {
        let method = BrewMethod(r)
        let model = engineStore.engine.build(id: r.id, dose: Double(app.dose(for: r)), roast: app.roast,
                                             strength: app.strength, ratio: app.ratioOverride(for: r))
        return NBCard(fill: method.color) {
            NBLabel("Seduh sekarang")
            HStack(alignment: .center, spacing: NBSpace.m) {
                NBArtBadge(kind: method.art, fill: NB.surface, size: 64)
                VStack(alignment: .leading, spacing: NBSpace.xxs) {
                    Text(r.name).font(.nbH2).foregroundStyle(NB.ink)
                    if let m = model {
                        Text(["\(app.dose(for: r)) g", fmtRatio(app.effectiveRatio(for: r)),
                              gearStore.gear.grinder.settingText(engineClicks: DialInApply.clicksNow(m, app: app), espresso: m.isEspresso),
                              "\(DialInApply.tempNow(m, app: app))°C"].joined(separator: " · "))
                            .font(.nbMonoSmall).foregroundStyle(NB.ink)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            FlowLayout(spacing: NBSpace.xs) {
                NBTag(text: todayBean.map { $0.short.isEmpty ? $0.name : $0.short } ?? "Tanpa bean", fill: NB.surface, systemImage: "leaf.fill")
                NBTag(text: gearStore.gear.grinder.label, fill: NB.surface, systemImage: "gearshape.2.fill")
            }
            Button { router.startBrew(r.id) } label: {
                Label("Seduh sekarang", systemImage: "play.fill").font(.nbH2).frame(maxWidth: .infinity, minHeight: 60)
            }
            .buttonStyle(NBButtonStyle(fill: NB.lime, radius: NBRadius.lg, minHeight: 60))
            .accessibilityHint("Membuka timer \(r.name)")
            Button { router.openRecipe(r.id) } label: { Label("Atur resep dulu", systemImage: "slider.horizontal.3") }
                .font(.nbStrong).foregroundStyle(NB.ink).frame(minHeight: 44)
        }
    }

    /// Cangkir hari ini plus saran untuk cangkir berikutnya.
    @ViewBuilder
    private func todaysCupCard(_ b: Brew) -> some View {
        VStack(alignment: .leading, spacing: NBSpace.s) {
            NBSectionHeader(title: "Cangkir hari ini", systemName: "cup.and.saucer.fill", fill: NB.yellow)
            BrewCard(brew: b, showActions: false)
            if let r = DialInApply.context(for: b, engine: engineStore.engine, app: app) {
                let (ctx, recipe, model) = r
                let s = DialIn.suggest(ctx)
                NextCupCard(suggestion: s, headline: DialInApply.headline(s, recipe: recipe, model: model, app: app, grinder: gearStore.gear.grinder),
                            method: BrewMethod(recipe), onExplain: { explainer = $0 }) {
                    let headline = DialInApply.headline(s, recipe: recipe, model: model, app: app, grinder: gearStore.gear.grinder)
                    DialInApply.apply(s, recipe: recipe, model: model, app: app)
                    router.startBrew(recipe.id, highlight: s.change == .keep ? nil : headline)
                }
            }
        }
    }

    /// Akses cepat: bean hari ini dan saran resep.
    private var quickAccess: some View {
        VStack(alignment: .leading, spacing: NBSpace.s) {
            NBSectionHeader(title: "Akses cepat", systemName: "bolt.fill", fill: NB.blue)
            if beans.isEmpty {
                HStack(spacing: NBSpace.s) {
                    NBArt(.bean).frame(width: 44, height: 44)
                    Text(beanlog.isConnected ? L10n.BeanLog.quickAccessConnected : "Belum ada bean. Tambah di tab Beans.").font(.nbBody).foregroundStyle(NB.ink)
                }
            } else {
                NBLabel("Bean hari ini")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: NBSpace.item) {
                        ForEach(beans) { bean in
                            let on = app.todayBeanID == bean.id.uuidString
                            NBChip(title: bean.short.isEmpty ? bean.name : bean.short, selected: on, fill: NB.lime,
                                   systemImage: on ? "checkmark" : "leaf") { selectBean(bean, app: app) }
                        }
                    }
                    .padding(.vertical, NBSpace.xxs)
                    .padding(.trailing, NBSpace.xs)
                }
            }
            NBLabel("Saran resep")
            VStack(spacing: NBSpace.item) {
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
            VStack(alignment: .leading, spacing: NBSpace.s) {
                NBSectionHeader(title: "Favorit", systemName: "star.fill", fill: NB.yellow)
                ForEach(ids.prefix(4), id: \.self) { id in
                    if let r = engineStore.engine.recipe(id) { RecipeRow(recipe: r) }
                }
            }
        }
    }

    private func tipCard(_ text: String) -> some View {
        NBCard(fill: NB.green) {
            NBSectionHeader(title: "Tip hari ini", systemName: "lightbulb.fill", fill: NB.yellow, compact: true)
            Text(text).font(.nbBody).foregroundStyle(NB.ink)
        }
    }
}
