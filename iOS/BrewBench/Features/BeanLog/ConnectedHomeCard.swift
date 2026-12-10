import SwiftUI
import SwiftData

/// Home in BeanLog mode: the selected coffee and bag with its confirmed stock, what is still
/// waiting to sync, and the start actions (adaptive template or a saved BeanLog recipe).
@MainActor
struct ConnectedHomeCard: View {
    let recipe: RecipeSummary?
    @EnvironmentObject private var beanlog: BeanLogConnection
    @EnvironmentObject private var router: Router

    var body: some View {
        let _ = beanlog.revision
        let sel = beanlog.selection()
        let local: [BLLocalBrew] = beanlog.fetch()
        let saved = savedRecipes(for: sel.coffee)
        NBCard(fill: NB.green) {
            HStack {
                NBLabel(L10n.BeanLog.title)
                Spacer()
                if beanlog.pendingCount > 0 {
                    NBTag(text: L10n.BeanLog.pending(beanlog.pendingCount), fill: NB.yellow, systemImage: "clock")
                        .accessibilityIdentifier("home.pending")
                } else if beanlog.sessionEnded {
                    NBTag(text: L10n.BeanLog.signIn, fill: NB.pink, systemImage: "person.crop.circle.badge.exclamationmark")
                } else if beanlog.lastSyncAt == nil {
                    NBTag(text: L10n.BeanLog.neverSynced, fill: NB.surface, systemImage: "icloud.slash")
                } else {
                    NBTag(text: L10n.BeanLog.allSynced, fill: NB.surface, systemImage: "checkmark")
                }
            }
            if let coffee = sel.coffee {
                Text(coffee.name).font(.nbH2).foregroundStyle(NB.ink).accessibilityIdentifier("home.coffee")
                if let bag = sel.bag {
                    let v = BLStock.view(for: bag, localBrews: local)
                    Text(v.confirmed
                         ? "\(BeanLogConnection.bagLabel(bag)) · \(L10n.BeanLog.syncedStock.lowercased()) \(BLStock.grams(v.confirmedMg))"
                         : "\(BeanLogConnection.bagLabel(bag)) · \(L10n.BeanLog.pendingRegistration.lowercased())")
                        .font(.nbMonoSmall).foregroundStyle(NB.ink).accessibilityIdentifier("home.stock")
                    if v.pendingBrews > 0 {
                        Text("−\(BLStock.grams(v.pendingMg)) \(L10n.BeanLog.pendingUse)").font(.nbSmall).foregroundStyle(NB.ink)
                    }
                } else {
                    Text(L10n.BeanLog.noBag).font(.nbSmall).foregroundStyle(NB.ink)
                }
            } else {
                Text(L10n.BeanLog.chooseBag).font(.nbStrong).foregroundStyle(NB.ink)
                Button { router.tab = .beans } label: { Label("Beans", systemImage: "leaf.fill") }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 44))
            }
            if let r = recipe {
                Button { router.startBrew(r.id) } label: {
                    Label("Seduh \(r.name)", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(NBButtonStyle(fill: NB.lime))
                .accessibilityIdentifier("home.brewTemplate")
            }
            if !saved.isEmpty {
                NBLabel(L10n.BeanLog.savedRecipes)
                ForEach(saved, id: \.0.id) { recipe, version in
                    Button { router.startSavedRecipe(versionID: version.id) } label: {
                        Label("\(recipe.name) · v\(version.versionNumber)", systemImage: "book.closed.fill").frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 44))
                    .accessibilityIdentifier("home.savedRecipe")
                }
            }
        }
    }

    /// Supported saved recipes: the coffee's preferred one first, then those for this coffee
    /// or for any coffee. Unsupported or archived ones are left out (never approximated).
    private func savedRecipes(for coffee: BLCoffee?) -> [(BLRecipe, BLRecipeVersion)] {
        let recipes: [BLRecipe] = beanlog.fetch(FetchDescriptor<BLRecipe>(sortBy: [SortDescriptor(\.name)]))
        let versions: [BLRecipeVersion] = beanlog.fetch()
        let byID = Dictionary(versions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [(BLRecipe, BLRecipeVersion)] = []
        for r in recipes where r.coffeeID == nil || r.coffeeID == coffee?.id {
            let vid = (coffee?.preferredRecipeID == r.id ? coffee?.preferredRecipeVersionID : nil) ?? r.currentVersionID
            guard let vid, let v = byID[vid], BLSavedRecipe.isSupported(r, v) else { continue }
            if coffee?.preferredRecipeID == r.id { out.insert((r, v), at: 0) } else { out.append((r, v)) }
        }
        return Array(out.prefix(3))
    }
}
