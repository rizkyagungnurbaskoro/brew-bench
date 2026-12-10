import SwiftUI
import SwiftData

@MainActor
struct RootView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var engineStore: EngineStore
    @EnvironmentObject private var sync: SyncService
    @EnvironmentObject private var gearStore: GearStore
    @EnvironmentObject private var catalog: CatalogService
    @EnvironmentObject private var beanlog: BeanLogConnection
    @State private var showGearSetup = false
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase

    var body: some View {
        // Tiga lapis supaya tiap layar penuh punya modifier sendiri: onboarding, mode brew, dan belajar espresso.
        Group {
            Group { tabs }
                .fullScreenCover(item: $router.activeBrew) { BrewLauncher(active: $0) }
        }
        .fullScreenCover(item: $router.espressoLab) { EspressoLabView(recipeID: $0.recipeID) }
    }

    private var tabs: some View {
        TabView(selection: $router.tab) {
            HomeView()
                .tabItem { Label("Pagi", systemImage: "cup.and.saucer.fill") }
                .tag(AppTab.home)
            RecipesRoot()
                .tabItem { Label("Resep", systemImage: "book.fill") }
                .tag(AppTab.recipes)
            BeansView()
                .tabItem { Label("Beans", systemImage: "leaf.fill") }
                .tag(AppTab.beans)
            LearnView()
                .tabItem { Label("Belajar", systemImage: "lightbulb.fill") }
                .tag(AppTab.learn)
            JournalView()
                .tabItem { Label("Jurnal", systemImage: "clock.fill") }
                .tag(AppTab.journal)
        }
        .tint(NB.yellow)
        .nbTypeCap()
        .fullScreenCover(isPresented: $showGearSetup) {
            OnboardingView { showGearSetup = false }
        }
        .onAppear {
            // Onboarding sekali di awal; tidak muncul saat mode screenshot layar lain.
            let screenshotOther = ScreenshotRoute.screen != nil && !ScreenshotRoute.is(.gear, .onboarding)
            if ScreenshotRoute.is(.gear, .onboarding) || (!gearStore.gear.onboarded && !screenshotOther) { showGearSetup = true }
        }
        .task {
            engineStore.useBundledOnly(beanlog.isConnected)
            SeedData.seedBeansIfNeeded(context)
            ScreenshotRoute.apply(router: router, context: context, app: app)
            sync.attach(context: context, app: app, engineStore: engineStore)
            catalog.attach(context: context, app: app, gearStore: gearStore)
            await sync.syncIfPossible()
            await sync.refreshEngine()
            await catalog.refresh()
            if beanlog.isConnected { await beanlog.syncNow() }
        }
        .onChange(of: beanlog.isConnected) { _, connected in engineStore.useBundledOnly(connected) }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .active {
                Task { await sync.syncIfPossible() }
                if beanlog.isConnected { beanlog.scheduleSync(after: 0.5) }
            }
        }
    }
}
