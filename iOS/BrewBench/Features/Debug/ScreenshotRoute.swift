import SwiftUI
import SwiftData

/// Debug-only routing so each screen can be opened straight from a launch argument
/// for simulator screenshots: `-nbScreen <name>` (see `Screen`). Compiled out of release builds.
enum ScreenshotRoute {
    enum Screen: String {
        case home, recipes, detail, prep, steps, taste, brew, save, journal, beans, learn, account, gear
        case shelf, gearpicker, beanpicker, geardetail
        case dial, lab, timeline, basics, onboarding
    }

    #if DEBUG
    static let screen: Screen? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-nbScreen"), i + 1 < args.count else { return nil }
        return Screen(rawValue: args[i + 1])
    }()
    static let recipeID: String = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-nbRecipe"), i + 1 < args.count else { return "hoffmann" }
        return args[i + 1]
    }()
    /// Langkah awal setup peralatan: `-nbStep 0...3`.
    static let step: Int? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-nbStep"), i + 1 < args.count else { return nil }
        return Int(args[i + 1])
    }()
    #else
    static let screen: Screen? = nil
    static let recipeID = ""
    #endif

    static func `is`(_ s: Screen...) -> Bool { screen.map(s.contains) ?? false }

    @MainActor
    static func apply(router: Router, context: ModelContext, app: AppState) {
        #if DEBUG
        guard let screen else { return }
        seedDemoBrewsIfEmpty(context)
        demoBeanDetails(context, app: app)
        switch screen {
        case .home, .account, .gear, .shelf, .gearpicker, .geardetail, .onboarding: router.tab = .home
        case .dial: router.openRecipe(recipeID)
        case .lab: router.espressoLab = ActiveBrew(recipeID: "espModern")
        case .basics: router.tab = .learn
        case .timeline: router.tab = .beans
        case .recipes: router.tab = .recipes
        case .detail, .prep, .steps, .taste, .brew, .save: router.openRecipe(recipeID)
        case .journal: router.tab = .journal
        case .beans, .beanpicker: router.tab = .beans
        case .learn: router.tab = .learn
        }
        #endif
    }

    #if DEBUG
    /// Detail katalog contoh pada satu bean supaya kartu penyesuaian bean bisa dilihat.
    @MainActor
    private static func demoBeanDetails(_ context: ModelContext, app: AppState) {
        let beans = (try? context.fetch(FetchDescriptor<Bean>())) ?? []
        guard let b = beans.first(where: { $0.name.contains("Bura") }) ?? beans.first else { return }
        if b.process == nil {
            b.origin = "Ethiopia"; b.region = "Guji"; b.process = "anaerobic natural"
            b.altitudeM = 2100; b.roastLevel = "light"
            b.roastDate = Calendar.current.date(byAdding: .day, value: -3, to: Date())
            try? context.save()
        }
        app.todayBeanID = b.id.uuidString
        // Seduhan contoh dengan nama bean ini ikut ditautkan supaya garis waktu dial-in terisi.
        for brew in ((try? context.fetch(FetchDescriptor<Brew>())) ?? []) where brew.beanID == nil && b.name.contains(brew.beanName) && !brew.beanName.isEmpty {
            brew.beanID = b.id
            if brew.changeSummary == nil && brew.rating == 4 { brew.changeSummary = "Giling 2 klik lebih halus" }
        }
        try? context.save()
    }

    /// A few local journal entries so Home and Journal have content to look at.
    @MainActor
    private static func seedDemoBrewsIfEmpty(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<Brew>())) ?? 0
        guard count == 0 else { return }
        let now = Date()
        let demo = [
            Brew(recipeID: "hoffmann", recipeName: "Hoffmann V60", dose: 15, roast: "light", ratio: 16.7, clicks: 108,
                 seconds: 185, beanName: "Bura Baturo", rating: 4, tags: ["Manis", "Cerah"],
                 note: "Manis dan jernih, sedikit asam di akhir. Besok coba dua klik lebih halus.", brewedAt: now.addingTimeInterval(-3600)),
            Brew(recipeID: "japanese", recipeName: "Iced Japanese", dose: 20, roast: "light", ratio: 15, clicks: 98,
                 seconds: 150, rating: 5, tags: ["Seimbang"], brewedAt: now.addingTimeInterval(-90_000)),
            Brew(recipeID: "espModern", recipeName: "Espresso modern", dose: 18, roast: "medium", ratio: 2.2, clicks: 28,
                 seconds: 31, rating: 3, tags: ["Pahit", "Berat"], note: "Terlalu pahit.", brewedAt: now.addingTimeInterval(-200_000)),
        ]
        for b in demo { context.insert(b) }
        try? context.save()
    }
    #endif
}
