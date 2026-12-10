import SwiftUI
import SwiftData

@main
struct BrewBenchApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var router = Router()
    @StateObject private var engineStore = EngineStore()
    @StateObject private var sync = SyncService()
    @StateObject private var gearStore = GearStore()
    @StateObject private var catalog = CatalogService()
    /// BeanLog-connected mode (separate stores per workspace; off until an explicit sign-in).
    @StateObject private var beanlog = BeanLogConnection()
    private let container: ModelContainer

    init() {
        do {
            container = try ModelContainer(for: Bean.self, Brew.self, FavoriteRecipe.self, GearItem.self, CatalogCacheEntry.self)
        } catch {
            fatalError("Gagal membuka database lokal: \(error)")
        }
        configureAppearance()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .environmentObject(router)
                .environmentObject(engineStore)
                .environmentObject(sync)
                .environmentObject(gearStore)
                .environmentObject(catalog)
                .environmentObject(beanlog)
                .modelContainer(container)
                .preferredColorScheme(.light)
        }
    }
}
