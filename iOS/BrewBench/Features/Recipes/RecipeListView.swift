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
            VStack(alignment: .leading, spacing: 18) {
                NBHeader(kicker: "\(engineStore.engine.recipes.count) resep", title: "Resep")
                NBCard {
                    DoseControls()
                }
                filterPills
                if filtered.isEmpty {
                    NBCard(fill: NB.yellow) {
                        Text("Belum ada favorit").font(.nbH3).foregroundStyle(NB.ink)
                        Text("Buka resep lalu tekan ☆ di pojok kanan atas untuk menandainya.").font(.nbBody).foregroundStyle(NB.ink)
                    }
                }
                LazyVStack(spacing: 22) {
                    ForEach(filtered) { r in
                        NavigationLink(value: RecipeRoute(id: r.id)) {
                            RecipeCard(recipe: r, isFavorite: favoriteIDs.contains(r.id))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .nbScreen()
        .toolbar(.hidden, for: .navigationBar)
    }

    private var filterPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(RecipeFilter.allCases, id: \.self) { f in
                    Button { app.filter = f } label: { Text(f.title) }
                        .buttonStyle(NBButtonStyle(fill: app.filter == f ? NB.green : NB.surface, radius: 23, minHeight: 46))
                }
            }
            .padding(.vertical, 4)
            .padding(.trailing, 6)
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
        let fill = recipeAccent(recipe)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(NB.ink).frame(width: 9, height: 9)
                Text(label).font(.system(size: 11, weight: .bold, design: .monospaced)).tracking(0.8)
                Spacer()
                if isFavorite { Text("★").font(.system(size: 14, weight: .bold)) }
            }
            Text(recipe.name).font(.system(size: 20, weight: .heavy, design: .rounded))
            Text(recipe.meta).font(.nbSmall)
            Text(numbers).font(.nbMono(12)).padding(.top, 4)
        }
        .foregroundStyle(NB.ink)
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
        .nbBox(fill, radius: 18, shadow: 4)
        .overlay(alignment: .topLeading) {
            // Tab folder di pojok kiri atas.
            RoundedRectangle(cornerRadius: 8).fill(fill)
                .frame(width: 80, height: 14)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(NB.ink, lineWidth: NB.border))
                .offset(y: -13)
                .allowsHitTesting(false)
        }
        .padding(.trailing, 4)
        .padding(.bottom, 4)
    }

    private var label: String {
        var s = recipe.isEspresso ? "ESP · " : ""
        s += recipe.isIced ? "DINGIN" : "PANAS"
        if recipe.exp { s += " · EKSP" }
        return s
    }

    private var numbers: String {
        let ratio = app.ratioOverride(for: recipe)
        guard let m = engineStore.engine.build(id: recipe.id, dose: Double(app.dose), roast: app.roast, strength: app.strength, ratio: ratio) else { return "" }
        return "\(app.dose) g · \(fmtRatio(app.effectiveRatio(for: recipe))) · \(m.finishText)"
    }
}
