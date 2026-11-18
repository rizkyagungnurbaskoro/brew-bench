import SwiftUI
import SwiftData
import BrewShared

/// Data brew yang mau dicatat ke Jurnal.
struct BrewDraft {
    let recipeID: String
    let recipeName: String
    let dose: Double
    let roast: Roast
    let ratio: Double
    let clicks: Int
    let seconds: Int
    let beanID: UUID?
    let beanName: String
    /// Suhu air yang dipakai (sudah termasuk penyesuaian).
    var tempC: Double? = nil
    /// Perubahan dial-in yang sedang dicoba, kalau ada.
    var changeSummary: String? = nil
}

/// Catat seduhan dalam hitungan detik: bintang dan chip rasa, lalu langsung saran satu perubahan untuk cangkir berikutnya.
@MainActor
struct SaveBrewView: View {
    let draft: BrewDraft
    /// true kalau tersimpan, false kalau dilewati.
    let onDone: (Bool) -> Void

    @Environment(\.modelContext) private var context
    @EnvironmentObject private var sync: SyncService
    @EnvironmentObject private var gearStore: GearStore
    @EnvironmentObject private var engineStore: EngineStore
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var router: Router
    @State private var rating = 0
    @State private var tastes: Set<Taste> = []
    @State private var note = ""
    @State private var grinderID: UUID?
    @State private var dripperID: UUID?
    @State private var yieldG = 0
    @State private var shotSeconds = 0
    @State private var saved: Brew?
    @State private var explainer: ExplainerTopic?
    @Query(filter: #Predicate<GearItem> { $0.deletedAt == nil }, sort: \GearItem.createdAt) private var gear: [GearItem]

    /// Jenis "dripper" untuk metode ini: V60, Switch, atau mesin espresso.
    private var dripperKind: CatalogKind {
        switch method {
        case .v60: return .dripper
        case .switchDripper: return .switchDripper
        case .espresso: return .machine
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.xl) {
                if let saved { nextCup(saved) } else { form }
            }
            .nbSheetPage()
        }
        .safeAreaInset(edge: .bottom) { if saved == nil { actionBar } }
        .background(NB.yellow.ignoresSafeArea())
        .nbTypeCap()
        .presentationDetents([.large])
        .sheet(item: $explainer) { ExplainerSheet(topic: $0) }
        .onAppear {
            if yieldG == 0 { yieldG = Int((draft.dose * draft.ratio).rounded()) }
            if shotSeconds == 0 { shotSeconds = draft.seconds }
        }
    }

    // MARK: Form cepat

    @ViewBuilder
    private var form: some View {
        HStack(alignment: .top, spacing: NBSpace.m) {
            VStack(alignment: .leading, spacing: NBSpace.xs) {
                Text("Gimana rasanya?").font(.nbTitle).foregroundStyle(NB.ink)
                Text(summary).font(.nbMonoSmall).foregroundStyle(NB.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            NBMethodBadge(method: method, size: 56)
        }

        VStack(alignment: .leading, spacing: NBSpace.s) {
            NBSectionHeader(title: "Rating", systemName: "star.fill", fill: NB.lime, compact: true)
            HStack(spacing: NBSpace.xs) {
                ForEach(1...5, id: \.self) { n in
                    Button { rating = (rating == n) ? 0 : n } label: {
                        Image(systemName: "star.fill")
                            .font(.system(.title3, weight: .semibold))
                            .foregroundStyle(NB.ink)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(NBButtonStyle(fill: n <= rating ? NB.lime : NB.surface, radius: NBRadius.md, minHeight: 50))
                    .accessibilityLabel("\(n) bintang")
                    .accessibilityAddTraits(n <= rating ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: rating)
        }

        VStack(alignment: .leading, spacing: NBSpace.s) {
            NBSectionHeader(title: "Rasa, ketuk yang terasa", systemName: "drop.fill", fill: NB.pink, compact: true)
            FlowLayout(spacing: NBSpace.xs) {
                ForEach(Taste.allCases, id: \.self) { t in
                    NBChip(title: t.title, selected: tastes.contains(t), fill: t.isPositive ? NB.green : NB.pink, systemImage: t.icon) {
                        if tastes.contains(t) { tastes.remove(t) } else { tastes.insert(t) }
                    }
                }
            }
        }

        if method == .espresso {
            VStack(alignment: .leading, spacing: NBSpace.s) {
                NBSectionHeader(title: "Shot sebenarnya", systemName: "cup.and.saucer.fill", fill: BrewMethod.espresso.color, compact: true)
                NBStepperRow(title: "Hasil di cangkir (g), target \(Int((draft.dose * draft.ratio).rounded())) g", value: $yieldG, range: 5...120)
                NBStepperRow(title: "Waktu shot (detik)", value: $shotSeconds, range: 0...120)
            }
        }

        gearSection

        VStack(alignment: .leading, spacing: NBSpace.s) {
            NBSectionHeader(title: "Catatan (opsional)", systemName: "square.and.pencil", fill: NB.blue, compact: true)
            TextField("Apa yang lo rasain?", text: $note, axis: .vertical)
                .lineLimit(2...5)
                .nbField(NB.surface)
        }

    }

    /// Tombol simpan selalu terlihat di bawah supaya catat cukup: bintang, chip, simpan.
    private var actionBar: some View {
        HStack(spacing: NBSpace.s) {
            Button { save() } label: {
                Label("Simpan & lihat saran", systemImage: "checkmark").frame(maxWidth: .infinity)
            }
            .buttonStyle(NBButtonStyle(fill: NB.lime, radius: NBRadius.md, minHeight: 56))
            Button { onDone(false) } label: { Label("Lewati", systemImage: "forward.fill") }
                .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 56))
        }
        .padding(.horizontal, NBSpace.screen)
        .padding(.top, NBSpace.s)
        .background(NB.yellow.overlay(alignment: .top) { NB.ink.frame(height: NB.border) }.ignoresSafeArea())
    }

    // MARK: Saran cangkir berikutnya

    @ViewBuilder
    private func nextCup(_ brew: Brew) -> some View {
        Label("Tersimpan di Jurnal", systemImage: "checkmark.circle.fill").font(.nbStrong).foregroundStyle(NB.ink)
        if let r = DialInApply.context(for: brew, engine: engineStore.engine, app: app) {
            let (ctx, recipe, model) = r
            let s = DialIn.suggest(ctx)
            NextCupCard(suggestion: s,
                        headline: DialInApply.headline(s, recipe: recipe, model: model, app: app, grinder: gearStore.gear.grinder),
                        method: BrewMethod(recipe),
                        showExplainer: method == .espresso || s.explainer != nil,
                        onExplain: { explainer = $0 },
                        onApply: {
                            DialInApply.apply(s, recipe: recipe, model: model, app: app)
                            let headline = DialInApply.headline(s, recipe: recipe, model: model, app: app, grinder: gearStore.gear.grinder)
                            onDone(true)
                            router.startBrewAfterDismiss(recipe.id, highlight: s.change == .keep ? nil : headline)
                        })
        }
        Button { onDone(true) } label: { Label("Nanti saja", systemImage: "xmark").frame(maxWidth: .infinity) }
            .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 52))
    }

    private var method: BrewMethod {
        engineStore.engine.recipe(draft.recipeID).map(BrewMethod.init) ?? .v60
    }

    private var summary: String {
        var s = "\(draft.recipeName) · \(Int(draft.dose)) g · \(fmtRatio(draft.ratio)) · \(gearStore.gear.grinder.settingText(engineClicks: draft.clicks, espresso: method == .espresso))"
        if draft.seconds > 0 { s += " · \(fmtClock(Double(draft.seconds)))" }
        if !draft.beanName.isEmpty { s += " · \(draft.beanName)" }
        return s
    }

    /// Alat yang dipakai: default dari rak, bisa diganti.
    @ViewBuilder
    private var gearSection: some View {
        let grinders = gear.filter { $0.kindValue == .grinder }
        let drippers = gear.filter { $0.kindValue == dripperKind }
        if !grinders.isEmpty || !drippers.isEmpty {
            VStack(alignment: .leading, spacing: NBSpace.s) {
                NBSectionHeader(title: "Alat yang dipakai", systemName: "wrench.and.screwdriver.fill", fill: NB.orange, compact: true)
                FlowLayout(spacing: NBSpace.xs) {
                    if !grinders.isEmpty { gearMenu(grinders, selection: $grinderID) }
                    if !drippers.isEmpty { gearMenu(drippers, selection: $dripperID) }
                }
            }
            .onAppear {
                if grinderID == nil { grinderID = (grinders.first { $0.isDefault } ?? grinders.first)?.id }
                if dripperID == nil { dripperID = (drippers.first { $0.isDefault } ?? drippers.first)?.id }
            }
        }
    }

    private func gearMenu(_ items: [GearItem], selection: Binding<UUID?>) -> some View {
        let current = items.first { $0.id == selection.wrappedValue }
        return Menu {
            ForEach(items) { item in
                Button(item.displayName) { selection.wrappedValue = item.id }
            }
            Button("Tidak dicatat") { selection.wrappedValue = nil }
        } label: {
            HStack(spacing: NBSpace.xs) {
                NBArtBadge(kind: (current?.kindValue ?? items[0].kindValue).art, fill: NB.surface2, size: 32)
                Text(current?.displayName ?? "Tidak dicatat").font(.nbStrong).foregroundStyle(NB.ink)
                Image(systemName: "chevron.up.chevron.down").font(.nbSmall).foregroundStyle(NB.ink)
            }
            .padding(.horizontal, NBSpace.s)
            .padding(.vertical, NBSpace.xs)
            .nbBox(NB.surface, radius: NBRadius.md)
        }
        .accessibilityLabel("Pilih alat, sekarang \(current?.displayName ?? "tidak dicatat")")
    }

    private func save() {
        let tags = Taste.allCases.filter { tastes.contains($0) }.map(\.title)
        let espresso = method == .espresso
        let brew = Brew(recipeID: draft.recipeID, recipeName: draft.recipeName, dose: draft.dose, roast: draft.roast.rawValue,
                        ratio: draft.ratio, clicks: draft.clicks, seconds: espresso ? shotSeconds : draft.seconds,
                        beanID: draft.beanID, beanName: draft.beanName, rating: rating, tags: tags,
                        note: note.trimmingCharacters(in: .whitespacesAndNewlines))
        if let g = gear.first(where: { $0.id == grinderID }) { brew.grinderID = g.id; brew.grinderName = g.displayName }
        if let d = gear.first(where: { $0.id == dripperID }) { brew.dripperID = d.id; brew.dripperName = d.displayName }
        brew.waterTempC = draft.tempC
        brew.changeSummary = draft.changeSummary
        if espresso { brew.actualYieldG = Double(yieldG) }
        context.insert(brew)
        try? context.save()
        sync.scheduleSync()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation { saved = brew }
    }
}

/// Kartu "Cangkir berikutnya": satu perubahan, satu alasan, dan tombol terapkan.
struct NextCupCard: View {
    let suggestion: DialIn.Suggestion
    let headline: String
    let method: BrewMethod
    var showExplainer = true
    var onExplain: (ExplainerTopic) -> Void = { _ in }
    var applyTitle = "Terapkan & seduh"
    let onApply: () -> Void

    var body: some View {
        NBCard(fill: NB.surface) {
            NBSectionHeader(title: "Cangkir berikutnya", systemName: "wand.and.stars", fill: method.color, compact: true)
            Text(headline).font(.nbH2).foregroundStyle(NB.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(suggestion.why).font(.nbBody).foregroundStyle(NB.ink)
                .fixedSize(horizontal: false, vertical: true)
            if showExplainer, let topic = suggestion.explainer {
                Button { onExplain(topic) } label: {
                    HStack(alignment: .top, spacing: NBSpace.s) {
                        NBIconBadge(systemName: topic.icon, fill: NB.yellow, size: 28)
                        VStack(alignment: .leading, spacing: NBSpace.xxs) {
                            Text("Apa artinya: \(topic.title.lowercased())").font(.nbStrong).foregroundStyle(NB.ink)
                            Text(topic.summary).font(.nbSmall).foregroundStyle(NB.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right").font(.nbSmall).foregroundStyle(NB.ink)
                    }
                    .nbInset(NB.surface2)
                }
                .buttonStyle(.nbPress)
            }
            Button(action: onApply) {
                Label(suggestion.change == .keep ? "Seduh lagi" : applyTitle, systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(NBButtonStyle(fill: NB.lime, radius: NBRadius.md, minHeight: 56))
        }
    }
}
