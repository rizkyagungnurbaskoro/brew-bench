import SwiftUI
import SwiftData

@MainActor
struct RecipesRoot: View {
    @EnvironmentObject private var router: Router

    var body: some View {
        NavigationStack(path: $router.recipePath) {
            RecipeListView()
                .navigationDestination(for: RecipeRoute.self) { route in
                    RecipeDetailView(recipeID: route.id)
                }
        }
    }
}

@MainActor
struct RecipeListView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var engineStore: EngineStore
    @Query(filter: #Predicate<FavoriteRecipe> { $0.isFavorite == true }) private var favorites: [FavoriteRecipe]

    private var favoriteIDs: Set<String> { Set(favorites.map(\.recipeID)) }

    private var filtered: [RecipeSummary] {
        engineStore.engine.recipes.filter { app.filter.includes($0, favorites: favoriteIDs) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.section) {
                NBHeader(kicker: "\(engineStore.engine.recipes.count) resep", title: "Resep")
                NBCard {
                    DoseControls()
                }
                filterPills
                if filtered.isEmpty {
                    NBEmptyState(art: .v60(), title: "Belum ada favorit",
                                 message: "Buka resep lalu tekan ☆ di pojok kanan atas untuk menandainya.")
                }
                LazyVStack(spacing: NBSpace.xl) {
                    ForEach(filtered) { r in
                        NavigationLink(value: RecipeRoute(id: r.id)) {
                            RecipeCard(recipe: r, isFavorite: favoriteIDs.contains(r.id))
                        }
                        .buttonStyle(.nbPress)
                    }
                }
                .padding(.top, NBSpace.xs)
            }
            .nbPage()
        }
        .nbScreen()
        .toolbar(.hidden, for: .navigationBar)
    }

    private var filterPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: NBSpace.item) {
                ForEach(RecipeFilter.allCases, id: \.self) { f in
                    Button { app.filter = f } label: { Label(f.title, systemImage: f.systemImage).fixedSize() }
                        .buttonStyle(NBButtonStyle(fill: app.filter == f ? f.color : NB.surface, radius: NBRadius.pill, minHeight: 44))
                        .accessibilityAddTraits(app.filter == f ? .isSelected : [])
                }
            }
            .padding(.vertical, NBSpace.xxs)
            .padding(.trailing, NBSpace.xs)
        }
        .sensoryFeedback(.selection, trigger: app.filter)
    }
}

extension RecipeFilter {
    var systemImage: String {
        switch self {
        case .all: return "square.grid.2x2.fill"
        case .v60: return "drop.fill"
        case .esp: return "cup.and.saucer.fill"
        case .iced: return "snowflake"
        case .exp: return "testtube.2"
        case .fav: return "star.fill"
        }
    }

    /// Warna saat terpilih; V60 dan espresso memakai warna metode.
    var color: Color {
        switch self {
        case .all: return NB.green
        case .v60: return BrewMethod.v60.color
        case .esp: return BrewMethod.espresso.color
        case .iced: return NB.blue
        case .exp: return NB.lime
        case .fav: return NB.yellow
        }
    }
}

@MainActor
struct RecipeCard: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var engineStore: EngineStore
    let recipe: RecipeSummary
    let isFavorite: Bool

    var body: some View {
        let method = BrewMethod(recipe)
        let fill = method.color
        HStack(alignment: .top, spacing: NBSpace.m) {
            VStack(alignment: .leading, spacing: NBSpace.xs) {
                HStack(spacing: NBSpace.xs) {
                    Image(systemName: recipe.isIced ? "snowflake" : "flame.fill").font(.nbLabel)
                    Text(label).font(.nbLabel).tracking(0.8)
                    if isFavorite { Image(systemName: "star.fill").font(.nbLabel).accessibilityLabel("Favorit") }
                }
                Text(recipe.name).font(.nbH2)
                Text(recipe.meta).font(.nbSmall)
                Text(numbers).font(.nbMonoSmall).padding(.top, NBSpace.xxs)
                if recipe.exp { NBTag(text: "Eksperimen", fill: NB.lime, systemImage: "testtube.2").padding(.top, NBSpace.xxs) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            NBArtBadge(kind: method.art, fill: NB.surface, size: 52)
        }
        .foregroundStyle(NB.ink)
        .padding(.horizontal, NBSpace.cardPadding)
        .padding(.vertical, NBSpace.m)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
        .nbBox(fill, radius: NBRadius.lg)
        .overlay(alignment: .topLeading) {
            // Tab folder di pojok kiri atas.
            RoundedRectangle(cornerRadius: NBRadius.sm).fill(fill)
                .frame(width: 80, height: 14)
                .overlay(RoundedRectangle(cornerRadius: NBRadius.sm).stroke(NB.ink, lineWidth: NB.border))
                .offset(y: -12)
                .allowsHitTesting(false)
        }
    }

    private var label: String {
        BrewMethod(recipe).title.uppercased() + " · " + (recipe.isIced ? "DINGIN" : "PANAS")
    }

    private var numbers: String {
        let ratio = app.ratioOverride(for: recipe)
        let dose = app.dose(for: recipe)
        guard let m = engineStore.engine.build(id: recipe.id, dose: Double(dose), roast: app.roast, strength: app.strength, ratio: ratio) else { return "" }
        return "\(dose) g · \(fmtRatio(app.effectiveRatio(for: recipe))) · \(m.finishText)"
    }
}
