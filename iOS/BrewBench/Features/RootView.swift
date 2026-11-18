import SwiftUI
import SwiftData

@MainActor
struct RootView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var engineStore: EngineStore
    @EnvironmentObject private var sync: SyncService
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase

    var body: some View {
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
        .task {
            SeedData.seedBeansIfNeeded(context)
            sync.attach(context: context, app: app, engineStore: engineStore)
            await sync.syncIfPossible()
            await sync.refreshEngine()
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .active {
                Task { await sync.syncIfPossible() }
            }
        }
    }
}
