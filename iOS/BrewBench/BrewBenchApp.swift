import SwiftUI
import SwiftData

@main
struct BrewBenchApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var router = Router()
    @StateObject private var engineStore = EngineStore()
    @StateObject private var sync = SyncService()
    private let container: ModelContainer

    init() {
        do {
            container = try ModelContainer(for: Bean.self, Brew.self, FavoriteRecipe.self)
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
                .modelContainer(container)
                .preferredColorScheme(.light)
        }
    }
}
