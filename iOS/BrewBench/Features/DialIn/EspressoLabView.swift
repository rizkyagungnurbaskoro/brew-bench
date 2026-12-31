import SwiftUI
import SwiftData

/// Mode belajar espresso: atur dosis, target hasil dan jendela waktu, jalankan timer shot,
/// catat hasil dan waktu sebenarnya, ketuk rasa, lalu dapat saran giling berikutnya. Bisa diulang shot demi shot.
@MainActor
struct EspressoLabView: View {
    let recipeID: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var engineStore: EngineStore
    @EnvironmentObject private var gearStore: GearStore
    @EnvironmentObject private var sync: SyncService
    @Query(filter: #Predicate<Bean> { $0.deletedAt == nil }) private var beans: [Bean]

    enum Phase { case setup, shot, log, result }

    @State private var phase: Phase = .setup
    @State private var elapsed: Double = 0
    @State private var startedAt: Date?
    @State private var yieldG = 36
    @State private var shotSeconds = 0
    @State private var tastes: Set<Taste> = []
    @State private var rating = 0
    @State private var shotNumber = 1
    @State private var lastChange: String?
    @State private var explainer: ExplainerTopic?
    @State private var savedNote: String?
    private let ticker = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    private var recipe: RecipeSummary? { engineStore.engine.recipe(recipeID) }
    private var model: BrewModel? {
        guard let r = recipe else { return nil }
        return engineStore.engine.build(id: r.id, dose: Double(app.dose(for: r)), roast: app.roast, strength: app.strength,
                                        ratio: app.ratioOverride(for: r))
    }
    private var dose: Int { recipe.map { app.dose(for: $0) } ?? 18 }
    private var ratio: Double { recipe.map { app.effectiveRatio(for: $0) } ?? 2 }
    private var targetYield: Double { Double(dose) * ratio }
    private var window: TimeWindow { model?.timeWindow ?? TimeWindow(min: 25, max: 32) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.section) {
                header
                if let lastChange {
                    Label("Shot ini: \(lastChange)", systemImage: "wand.and.stars").font(.nbStrong).foregroundStyle(NB.ink).nbInset(NB.lime)
                }
                switch phase {
                case .setup: setup
                case .shot: shot
                case .log: log
                case .result: result
                }
            }
            .nbSheetPage()
        }
        .background(BrewMethod.espresso.color.opacity(0.35).ignoresSafeArea())
        .background(NB.bg.ignoresSafeArea())
        .nbTypeCap()
        .onReceive(ticker) { now in if let s = startedAt { elapsed = now.timeIntervalSince(s) } }
        .onChange(of: phase) { _, p in UIApplication.shared.isIdleTimerDisabled = (p == .shot) }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .sheet(item: $explainer) { ExplainerSheet(topic: $0) }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: NBSpace.m) {
            NBMethodBadge(method: .espresso, size: 56)
            VStack(alignment: .leading, spacing: NBSpace.xxs) {
                NBLabel("Belajar espresso · shot \(shotNumber)")
                Text("Dial in espresso").font(.nbTitle).foregroundStyle(NB.ink)
                if let r = recipe { Text(r.name).font(.nbSmall).foregroundStyle(NB.muted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { dismiss() } label: { Image(systemName: "xmark").font(.nbStrong) }
                .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.pill, minHeight: 44, hPadding: NBSpace.s))
                .accessibilityLabel("Tutup")
        }
    }

    // MARK: 1. Atur

    @ViewBuilder
    private var setup: some View {
        NBCard {
            NBSectionHeader(title: "Resep shot", systemName: "slider.horizontal.3", fill: NB.yellow, compact: true)
            NBStepperRow(title: "Dosis (g)", value: Binding(get: { dose }, set: { v in app.setDose(v, espresso: true) }),
                         range: AppState.espDoseRange)
            VStack(alignment: .leading, spacing: NBSpace.xs) {
                NBLabel("Rasio")
                FlowLayout(spacing: NBSpace.xs) {
                    ForEach([1.5, 2.0, 2.5, 3.0], id: \.self) { r in
                        NBChip(title: fmtRatio(r), selected: abs(ratio - r) < 0.05, fill: BrewMethod.espresso.color) {
                            if let rec = recipe { app.setRatio(r, for: rec) }
                        }
                    }
                }
            }
            HStack {
                summaryValue("Target hasil", "\(Int(targetYield.rounded())) g")
                summaryValue("Waktu", "\(Int(window.min))–\(Int(window.max)) dtk")
                summaryValue("Giling", model.map { gearStore.gear.grinder.settingText(engineClicks: DialInApply.clicksNow($0, app: app), espresso: true) } ?? "-")
            }
            ExplainerLinkRow(topic: .ratio) { explainer = $0 }
        }
        Button { startShot() } label: { Label("Siap, mulai shot", systemImage: "play.fill").frame(maxWidth: .infinity) }
            .buttonStyle(NBButtonStyle(fill: NB.lime, minHeight: 64))
    }

    private func summaryValue(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: NBSpace.xxs) {
            NBLabel(title)
            Text(value).font(.nbMonoValue).foregroundStyle(NB.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 2. Shot

    @ViewBuilder
    private var shot: some View {
        NBCard {
            Text(fmtClock(elapsed)).nbKitchenTimerFont().monospacedDigit().foregroundStyle(NB.ink)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Waktu shot \(Int(elapsed)) detik")
            Text("Stop di \(Int(targetYield.rounded())) g, sekitar \(Int(window.min))–\(Int(window.max)) detik")
                .font(.nbStrong).foregroundStyle(NB.ink).frame(maxWidth: .infinity)
            ShotWindowBar(elapsed: elapsed, window: window)
        }
        Button { stopShot() } label: { Label("Stop shot", systemImage: "stop.fill").font(.nbH2).frame(maxWidth: .infinity, minHeight: 72) }
            .buttonStyle(NBButtonStyle(fill: NB.lime, radius: NBRadius.lg, minHeight: 72))
            .sensoryFeedback(.impact(weight: .medium), trigger: phase)
    }

    // MARK: 3. Catat

    @ViewBuilder
    private var log: some View {
        NBCard {
            NBSectionHeader(title: "Yang terjadi", systemName: "scalemass.fill", fill: NB.yellow, compact: true)
            NBStepperRow(title: "Hasil di cangkir (g)", value: $yieldG, range: 5...120)
            NBStepperRow(title: "Waktu shot (detik)", value: $shotSeconds, range: 0...120)
        }
        NBCard {
            NBSectionHeader(title: "Rasanya", systemName: "drop.fill", fill: NB.pink, compact: true)
            FlowLayout(spacing: NBSpace.xs) {
                ForEach(Taste.allCases, id: \.self) { t in
                    NBChip(title: t.title, selected: tastes.contains(t), fill: t.isPositive ? NB.green : NB.pink, systemImage: t.icon) {
                        if tastes.contains(t) { tastes.remove(t) } else { tastes.insert(t) }
                    }
                }
            }
            HStack(spacing: NBSpace.xs) {
                ForEach(1...5, id: \.self) { n in
                    Button { rating = rating == n ? 0 : n } label: {
                        Image(systemName: "star.fill").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(NBButtonStyle(fill: n <= rating ? NB.lime : NB.surface, radius: NBRadius.md, minHeight: 44, hPadding: NBSpace.xs))
                    .accessibilityLabel("\(n) bintang")
                }
            }
        }
        Button { withAnimation { phase = .result } } label: { Label("Lihat hasil", systemImage: "chart.bar.fill").frame(maxWidth: .infinity) }
            .buttonStyle(NBButtonStyle(fill: NB.lime, minHeight: 56))
    }

    // MARK: 4. Hasil

    @ViewBuilder
    private var result: some View {
        let actualRatio = dose > 0 ? Double(yieldG) / Double(dose) : 0
        NBCard {
            NBSectionHeader(title: "Dibanding target", systemName: "gauge.with.dots.needle.33percent", fill: NB.yellow, compact: true)
            NBGauge(title: "Rasio", valueText: fmtRatio(actualRatio), value: actualRatio,
                    scale: 1...3.5, target: (ratio - 0.15)...(ratio + 0.15))
            NBGauge(title: "Waktu", valueText: "\(shotSeconds) dtk", value: Double(shotSeconds),
                    scale: 10...50, target: window.min...window.max)
        }
        if let r = recipe, let m = model {
            let s = DialIn.suggest(DialInApply.context(recipe: r, model: m, tastes: tastes, rating: rating, dose: Double(dose),
                                                       ratio: ratio, tempC: Double(DialInApply.tempNow(m, app: app)),
                                                       seconds: Double(shotSeconds), yieldG: Double(yieldG)))
            NextCupCard(suggestion: s, headline: DialInApply.headline(s, recipe: r, model: m, app: app, grinder: gearStore.gear.grinder),
                        method: .espresso, onExplain: { explainer = $0 }, applyTitle: "Terapkan & shot berikutnya") {
                save(recipe: r, model: m)
                let headline = DialInApply.headline(s, recipe: r, model: m, app: app, grinder: gearStore.gear.grinder)
                DialInApply.apply(s, recipe: r, model: m, app: app)
                nextShot(change: s.change == .keep ? nil : headline)
            }
            if let savedNote { Label(savedNote, systemImage: "checkmark.circle.fill").font(.nbSmall).foregroundStyle(NB.ink) }
            Button { save(recipe: r, model: m); dismiss() } label: { Label("Simpan dan selesai", systemImage: "checkmark").frame(maxWidth: .infinity) }
                .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 52))
        }
    }

    // MARK: Aksi

    private func startShot() {
        elapsed = 0
        startedAt = Date()
        withAnimation { phase = .shot }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    private func stopShot() {
        startedAt = nil
        shotSeconds = Int(elapsed.rounded())
        yieldG = Int(targetYield.rounded())
        withAnimation { phase = .log }
    }

    private func nextShot(change: String?) {
        lastChange = change
        shotNumber += 1
        tastes = []
        rating = 0
        savedNote = nil
        withAnimation { phase = .setup }
    }

    /// Simpan shot ke Jurnal (sekali per shot).
    private func save(recipe r: RecipeSummary, model m: BrewModel) {
        guard savedNote == nil else { return }
        let bean = beans.first { $0.id.uuidString == app.todayBeanID }
        let brew = Brew(recipeID: r.id, recipeName: r.name, dose: Double(dose), roast: app.roast.rawValue, ratio: ratio,
                        clicks: DialInApply.clicksNow(m, app: app), seconds: shotSeconds, beanID: bean?.id, beanName: bean?.name ?? "",
                        rating: rating, tags: Taste.allCases.filter { tastes.contains($0) }.map(\.title), note: "")
        brew.actualYieldG = Double(yieldG)
        brew.waterTempC = Double(DialInApply.tempNow(m, app: app))
        brew.changeSummary = lastChange
        if let g = GearShelf.defaultItem(.grinder, in: context) { brew.grinderID = g.id; brew.grinderName = g.displayName }
        if let mc = GearShelf.defaultItem(.machine, in: context) { brew.dripperID = mc.id; brew.dripperName = mc.displayName }
        context.insert(brew)
        try? context.save()
        sync.scheduleSync()
        savedNote = "Shot \(shotNumber) tersimpan di Jurnal"
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

/// Bar perbandingan: skala, rentang target diarsir, penanda nilai.
struct NBGauge: View {
    let title: String
    let valueText: String
    let value: Double
    let scale: ClosedRange<Double>
    let target: ClosedRange<Double>

    private var inTarget: Bool { target.contains(value) }

    var body: some View {
        VStack(alignment: .leading, spacing: NBSpace.xs) {
            HStack {
                NBLabel(title)
                Spacer()
                Text(valueText).font(.nbMonoValue).foregroundStyle(NB.ink)
                NBTag(text: inTarget ? "Di target" : (value < target.lowerBound ? "Di bawah" : "Di atas"),
                      fill: inTarget ? NB.green : NB.pink)
            }
            GeometryReader { geo in
                let w = geo.size.width
                let span = scale.upperBound - scale.lowerBound
                let x = { (v: Double) in CGFloat((min(scale.upperBound, max(scale.lowerBound, v)) - scale.lowerBound) / span) * w }
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: NBRadius.xs).fill(NB.surface2)
                    RoundedRectangle(cornerRadius: NBRadius.xs).fill(NB.green)
                        .frame(width: max(4, x(target.upperBound) - x(target.lowerBound)))
                        .offset(x: x(target.lowerBound))
                    RoundedRectangle(cornerRadius: NBRadius.xs).stroke(NB.ink, lineWidth: NB.border)
                    Rectangle().fill(NB.ink).frame(width: 4, height: 32).offset(x: max(0, x(value) - 2))
                }
            }
            .frame(height: 24)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(valueText), \(inTarget ? "di target" : "di luar target")")
    }
}

/// Baris tautan "Apa artinya?" ke satu topik penjelasan.
struct ExplainerLinkRow: View {
    let topic: ExplainerTopic
    let open: (ExplainerTopic) -> Void
    var body: some View {
        Button { open(topic) } label: {
            Label("Apa artinya: \(topic.title.lowercased())", systemImage: "questionmark.circle.fill")
                .font(.nbStrong).foregroundStyle(NB.ink)
        }
        .frame(minHeight: 44)
    }
}
