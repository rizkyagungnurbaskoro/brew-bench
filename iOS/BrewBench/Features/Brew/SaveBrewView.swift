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
    /// Mode BeanLog: kopi, bag, dan data resep yang dikirim bersama seduhan.
    var connected: ConnectedBrewContext? = nil
}

/// Konteks seduhan mode BeanLog, ditetapkan saat timer dibuka.
struct ConnectedBrewContext: Hashable {
    /// Kopi dan bag yang dipilih sebelum menyeduh; bisa dipilih (atau diganti) saat menyimpan.
    var coffeeID: String?
    var coffeeName: String?
    var bagID: String?
    var bagLabel: String?
    /// `template` atau `saved`.
    var recipeKind: String
    var recipeVersionID: String?
    /// Template run (input dan hasil hitung engine bawaan), atau nil kalau tidak didukung.
    var templateRun: JSONValue?
    var engineVersion: Int?
    var method: String?
    var waterMg: Int?
    var notice: String?
    /// Saved recipe: its exact dose (the timer shows whole grams) and grind text.
    var doseMg: Int? = nil
    var grindText: String? = nil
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
    @EnvironmentObject private var beanlog: BeanLogConnection
    @State private var rating = 0
    @State private var tastes: Set<Taste> = []
    @State private var note = ""
    @State private var grinderID: UUID?
    @State private var dripperID: UUID?
    @State private var yieldG = 0
    /// Filter brew duration to record; 0 = not recorded (see BrewDuration).
    @State private var brewSeconds = 0
    @State private var brewSecondsSeeded = false
    @State private var shotSeconds = 0
    @State private var saved: Brew?
    @State private var explainer: ExplainerTopic?
    /// Simpan gagal: isian tetap ada, pesan bisa dicoba lagi.
    @State private var saveError: String?
    @State private var savedConnected: BLLocalBrew?
    @State private var coffeeID: String?
    @State private var bagID: String?
    @State private var actualDoseG: Double = 0
    @State private var blGrinderID: String?
    @State private var blBrewerID: String?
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
        .interactiveDismissDisabled(saved != nil)   // once saved, only "Nanti saja" closes, so the timer state is finished
        .nbTypeCap()
        .presentationDetents([.large])
        .sheet(item: $explainer) { ExplainerSheet(topic: $0) }
        .onAppear {
            if yieldG == 0 { yieldG = Int((draft.dose * draft.ratio).rounded()) }
            if shotSeconds == 0 { shotSeconds = draft.seconds }
            if !brewSecondsSeeded { brewSeconds = BrewDuration.suggested(elapsedSeconds: draft.seconds); brewSecondsSeeded = true }
            if actualDoseG == 0 { actualDoseG = draft.connected?.doseMg.map { Double($0) / 1000 } ?? draft.dose }
            if coffeeID == nil { coffeeID = draft.connected?.coffeeID; bagID = draft.connected?.bagID }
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
        } else {
            NBStepperRow(title: "Waktu seduh (detik)", value: $brewSeconds, range: 0...1800,
                         hint: brewSeconds == 0 ? "0 = waktu tidak dicatat" : nil)
        }

        if let ctx = draft.connected {
            ConnectedSaveSection(context: ctx, coffeeID: $coffeeID, bagID: $bagID, actualDoseG: $actualDoseG,
                                 grinderID: $blGrinderID, brewerID: $blBrewerID)
        } else {
            gearSection
        }

        VStack(alignment: .leading, spacing: NBSpace.s) {
            NBSectionHeader(title: "Catatan (opsional)", systemName: "square.and.pencil", fill: NB.blue, compact: true)
            TextField("Apa yang lo rasain?", text: $note, axis: .vertical)
                .lineLimit(2...5)
                .nbField(NB.surface)
                .accessibilityIdentifier("save.note")
        }

    }

    /// Tombol simpan selalu terlihat di bawah supaya catat cukup: bintang, chip, simpan.
    private var actionBar: some View {
        VStack(spacing: NBSpace.xs) {
            if let saveError {
                Label(saveError, systemImage: "exclamationmark.triangle.fill").font(.nbSmall).foregroundStyle(NB.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nbInset(NB.pink)
                    .accessibilityIdentifier("save.error")
            }
            HStack(spacing: NBSpace.s) {
                Button { save() } label: {
                    Label(saveError == nil ? "Simpan & lihat saran" : L10n.BeanLog.retrySave, systemImage: "checkmark").frame(maxWidth: .infinity)
                }
                .buttonStyle(NBButtonStyle(fill: NB.lime, radius: NBRadius.md, minHeight: 56))
                .disabled(draft.connected != nil && coffeeID == nil)
                .accessibilityIdentifier("save.submit")
                Button { onDone(false) } label: { Label("Lewati", systemImage: "forward.fill") }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 56))
            }
        }
        .padding(.horizontal, NBSpace.screen)
        .padding(.top, NBSpace.s)
        .background(NB.yellow.overlay(alignment: .top) { NB.ink.frame(height: NB.border) }.ignoresSafeArea())
    }

    // MARK: Saran cangkir berikutnya

    @ViewBuilder
    private func nextCup(_ brew: Brew) -> some View {
        if savedConnected != nil {
            // Tersimpan di HP dulu; status server baru tampil setelah sinkron menjawab.
            Label("\(L10n.BeanLog.savedLocally) · \(L10n.BeanLog.pendingSync)", systemImage: "checkmark.circle.fill")
                .font(.nbStrong).foregroundStyle(NB.ink)
                .accessibilityIdentifier("save.savedLocally")
        } else {
            Label("Tersimpan di Jurnal", systemImage: "checkmark.circle.fill").font(.nbStrong).foregroundStyle(NB.ink)
        }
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
        if let ctx = draft.connected, ctx.recipeKind == "saved" { return ctx.method == "espresso" ? .espresso : .v60 }
        return engineStore.engine.recipe(draft.recipeID).map(BrewMethod.init) ?? .v60
    }

    private var summary: String {
        let grind = draft.connected?.recipeKind == "saved"
            ? (draft.connected?.grindText ?? "-")
            : gearStore.gear.grinder.settingText(engineClicks: draft.clicks, espresso: method == .espresso)
        var s = "\(draft.recipeName) · \(Int(draft.dose)) g · \(fmtRatio(draft.ratio)) · \(grind)"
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
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let brew = Brew(recipeID: draft.recipeID, recipeName: draft.recipeName, dose: draft.dose, roast: draft.roast.rawValue,
                        ratio: draft.ratio, clicks: draft.clicks, seconds: espresso ? shotSeconds : brewSeconds,
                        beanID: draft.beanID, beanName: draft.beanName, rating: rating, tags: tags, note: trimmed)
        if let g = gear.first(where: { $0.id == grinderID }) { brew.grinderID = g.id; brew.grinderName = g.displayName }
        if let d = gear.first(where: { $0.id == dripperID }) { brew.dripperID = d.id; brew.dripperName = d.displayName }
        brew.waterTempC = draft.tempC
        brew.changeSummary = draft.changeSummary
        if espresso { brew.actualYieldG = Double(yieldG) }

        if let ctx = draft.connected {
            saveConnected(ctx, brew: brew, tags: tags, note: trimmed, espresso: espresso)
            return
        }
        // Mode lokal: laporkan tersimpan hanya kalau benar-benar tersimpan di HP.
        context.insert(brew)
        do {
            try context.saveOrDiscard()
        } catch {
            saveError = L10n.BeanLog.saveFailed
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        saveError = nil
        BrewSessionStore.clear()   // committed: a relaunch must never offer to save this brew again
        sync.scheduleSync()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation { saved = brew }
    }

    /// Mode BeanLog: seduhan dan operasinya tersimpan bersama di ruang kerja, baru setelah itu
    /// "tersimpan" ditampilkan. Gagal simpan = isian tetap, pesan bisa dicoba lagi.
    private func saveConnected(_ ctx: ConnectedBrewContext, brew: Brew, tags: [String], note: String, espresso: Bool) {
        guard let ws = beanlog.workspace, let coffeeID,
              let coffee = try? ws.context.fetch(FetchDescriptor<BLCoffee>(predicate: #Predicate { $0.id == coffeeID })).first,
              coffee.archivedAt == nil else {
            saveError = L10n.BeanLog.chooseCoffee
            return
        }
        // Only the bag the user sees chosen, and only if it can still be used.
        let bag = bagID.flatMap { id in try? ws.context.fetch(FetchDescriptor<BLBag>(predicate: #Predicate { $0.id == id })).first }
            .flatMap { $0.coffeeID == coffee.id && $0.status == "active" ? $0 : nil }
        let doseMg = Int((actualDoseG * 1000).rounded())
        // Espresso: the contract's water is the beverage yield.
        let waterMg = espresso ? (yieldG > 0 ? yieldG * 1000 : nil) : ctx.waterMg
        // The ratio follows the dose actually used.
        let ratio = waterMg.map { doseMg > 0 ? Double($0) / Double(doseMg) : draft.ratio } ?? draft.ratio
        let equipment = (try? ws.context.fetch(FetchDescriptor<BLEquipment>())) ?? []
        let grinder = equipment.first { $0.id == blGrinderID }
        let brewer = equipment.first { $0.id == blBrewerID }
        let d = ConnectedBrewDraft(
            coffeeID: coffee.id, coffeeName: coffee.name, bagID: bag?.id, bagLabel: bag.map(BeanLogConnection.bagLabel),
            recipeKind: ctx.recipeKind, templateID: ctx.recipeKind == "template" ? draft.recipeID : nil, recipeName: draft.recipeName,
            recipeVersionID: ctx.recipeVersionID, engineVersion: ctx.engineVersion, templateRun: ctx.templateRun, method: ctx.method,
            brewedAt: Date(), doseMg: doseMg, ratio: ratio, clicks: ctx.recipeKind == "saved" ? 0 : draft.clicks,
            seconds: espresso ? shotSeconds : brewSeconds, waterTempC: draft.tempC.flatMap { $0 > 0 ? Int($0.rounded()) : nil },
            waterMg: waterMg, grinderID: grinder?.id, grinderName: grinder?.name, brewerID: brewer?.id, brewerName: brewer?.name,
            rating5: rating, tags: tags, note: note)
        do {
            savedConnected = try ws.writer.recordBrew(d)
        } catch {
            saveError = L10n.BeanLog.saveFailed
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        saveError = nil
        BrewSessionStore.clear()   // committed with its operation: nothing left to resume or save twice
        beanlog.didWrite()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        // Saran cangkir berikutnya memakai salinan sementara (tidak disimpan di data lokal).
        brew.dose = actualDoseG
        brew.ratio = ratio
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
