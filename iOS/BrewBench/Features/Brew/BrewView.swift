import SwiftUI
import SwiftData

/// Membuka mode brew untuk satu resep dari state app sekarang (dosis, rasio, giling, suhu, rendam, bean).
/// Dipasang sekali di RootView supaya Pagi, resep, dan dial-in memakai jalur yang sama.
@MainActor
struct BrewLauncher: View {
    let active: ActiveBrew

    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var engineStore: EngineStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var beanlog: BeanLogConnection
    @Query(filter: #Predicate<Bean> { $0.deletedAt == nil }) private var beans: [Bean]

    var body: some View {
        if let versionID = active.savedVersionID {
            savedRecipe(versionID)
        } else if let recipe = engineStore.engine.recipe(active.recipeID),
           let model = engineStore.engine.build(id: recipe.id, dose: Double(app.dose(for: recipe)), roast: app.roast,
                                                strength: app.strength, ratio: app.ratioOverride(for: recipe)) {
            let connected = beanlog.templateContext(recipe: recipe, model: model, app: app, engine: engineStore.engine)
            // Mode BeanLog tidak memakai bean lokal: rak lokal dan rak BeanLog terpisah.
            let bean = connected == nil ? beans.first { $0.id.uuidString == app.todayBeanID } : nil
            let adjust = bean.map { BeanRules.adjust($0.ruleInput(espresso: model.isEspresso)) } ?? .init()
            let steps = StepAdjust.shiftValve(model.steps, by: Double(app.steepOffset(for: model.id)))
            BrewView(model: model, recipe: recipe, steps: steps, dose: app.dose(for: recipe), ratio: app.effectiveRatio(for: recipe),
                     clicks: DialInApply.clicksNow(model, app: app), roast: app.roast, beanID: bean?.id,
                     beanName: connected?.coffeeName ?? bean?.name ?? "",
                     adjustment: adjust, tempC: DialInApply.tempNow(model, app: app) + adjust.tempDeltaC,
                     highlight: active.highlight, connected: connected, active: active) { router.activeBrew = nil }
                .onAppear { app.lastRecipeID = recipe.id }
        } else {
            notFound
        }
    }

    @ViewBuilder
    private func savedRecipe(_ versionID: String) -> some View {
        if let saved = beanlog.savedRecipe(versionID: versionID),
           let (recipe, model) = BLSavedRecipe.summaryAndModel(saved.recipe, saved.version) {
            let doseG = max(1, Int((Double(saved.version.doseMg) / 1000).rounded()))
            BrewView(model: model, recipe: recipe, steps: model.steps, dose: doseG, ratio: recipe.baseRatio, clicks: 0,
                     roast: app.roast, beanID: nil, beanName: saved.context.coffeeName ?? "", adjustment: .init(),
                     tempC: saved.version.waterTempC ?? 0, highlight: nil, connected: saved.context, active: active) { router.activeBrew = nil }
        } else {
            notFound
        }
    }

    private var notFound: some View {
        VStack(spacing: NBSpace.m) {
            Text("Resep tidak ditemukan").font(.nbH2)
            Button { BrewSessionStore.clear(); router.activeBrew = nil } label: { Label("Tutup", systemImage: "xmark") }.buttonStyle(.nb)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NB.bg.ignoresSafeArea())
    }
}

/// Mode brew layar penuh. Timer besar, langkah sekarang dan target berat sekilas pandang,
/// tombol besar di jangkauan jempol, layar tetap menyala, hitung mundur dengan getar sebelum langkah berikutnya.
/// Tata letak mengikuti metode: tuangan untuk V60, rendam dan katup untuk Switch, jendela shot untuk espresso.
@MainActor
struct BrewView: View {
    let model: BrewModel
    let recipe: RecipeSummary
    let dose: Int
    let ratio: Double
    let clicks: Int
    let roast: Roast
    let beanID: UUID?
    let beanName: String
    let adjustment: BeanRules.Adjustment
    let tempC: Int
    let highlight: String?
    var connected: ConnectedBrewContext? = nil
    /// The launch request, kept on disk while the timer is in use so a terminated app can resume.
    var active: ActiveBrew? = nil
    let onClose: () -> Void

    @EnvironmentObject private var gearStore: GearStore
    @EnvironmentObject private var engineStore: EngineStore
    @EnvironmentObject private var beanlog: BeanLogConnection
    @Environment(\.scenePhase) private var phase
    @StateObject private var session: BrewSession
    @State private var showSave = false
    /// Layar pendek (iPhone SE): sembunyikan info sekunder supaya target dan langkah berikutnya tetap terlihat.
    @State private var compact = false
    private let ticker = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    init(model: BrewModel, recipe: RecipeSummary, steps: [Step], dose: Int, ratio: Double, clicks: Int, roast: Roast,
         beanID: UUID?, beanName: String, adjustment: BeanRules.Adjustment, tempC: Int, highlight: String?,
         connected: ConnectedBrewContext? = nil, active: ActiveBrew? = nil, onClose: @escaping () -> Void) {
        self.active = active
        self.model = model
        self.recipe = recipe
        self.dose = dose
        self.ratio = ratio
        self.clicks = clicks
        self.roast = roast
        self.beanID = beanID
        self.beanName = beanName
        self.adjustment = adjustment
        self.tempC = tempC
        self.highlight = highlight
        self.connected = connected
        self.onClose = onClose
        let session = BrewSession(steps: steps)
        if let resume = active?.resume { session.restore(resume) }
        _session = StateObject(wrappedValue: session)
    }

    private var steps: [Step] { session.timeline.steps }
    private var method: BrewMethod { BrewMethod(model) }

    private var current: Step? {
        if let i = session.currentIndex { return steps[i] }
        return steps.first
    }

    private var upcoming: Step? {
        session.timeline.next(after: session.started ? session.currentIndex : -1)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: NBSpace.m) {
                topBar
                if let highlight {
                    Label("Berubah: \(highlight)", systemImage: "wand.and.stars")
                        .font(.nbStrong).foregroundStyle(NB.ink)
                        .nbInset(NB.lime)
                        .accessibilityLabel("Perubahan untuk seduhan ini: \(highlight)")
                }
                VStack(spacing: NBSpace.xxs) {
                    Group {
                        if compact { Text(fmtClock(session.elapsed)).nbKitchenTargetFont() }
                        else { Text(fmtClock(session.elapsed)).nbKitchenTimerFont() }
                    }
                    .monospacedDigit()
                    .foregroundStyle(NB.ink)
                    .accessibilityLabel("Waktu \(fmtClock(session.elapsed))")
                    Text(infoLine)
                        .font(.nbMonoBody)
                        .foregroundStyle(NB.ink)
                        .multilineTextAlignment(.center)
                    if let adjustNote, !compact {
                        Label(adjustNote, systemImage: "leaf.fill").font(.nbSmall).foregroundStyle(NB.ink)
                            .multilineTextAlignment(.center)
                    }
                }
                switch method {
                case .espresso: shotCard
                case .switchDripper: switchCard
                case .v60: pourCard
                }
                nextCue
            }
            .padding(.horizontal, NBSpace.screen)
            .padding(.top, NBSpace.s)
            .padding(.bottom, NBSpace.m)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: NBSpace.xxs) {
                controls
                if !compact {
                    Button { session.soundOn.toggle() } label: {
                        Label(session.soundOn ? "Suara nyala" : "Suara mati",
                              systemImage: session.soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    }
                    .buttonStyle(NBButtonStyle(fill: session.soundOn ? NB.surface : NB.surface2, radius: NBRadius.pill, minHeight: 44))
                    .sensoryFeedback(.selection, trigger: session.soundOn)
                }
            }
            .padding(.bottom, compact ? NBSpace.xs : 0)
            .padding(.horizontal, NBSpace.screen)
            .padding(.top, NBSpace.xs)
            .background(method.color)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(method.color.ignoresSafeArea())
        .background(GeometryReader { geo in
            Color.clear.onAppear { compact = geo.size.height < 720 }
        })
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .onReceive(ticker) { now in session.tick(now: now) }
        .onChange(of: phase) { _, new in
            // Back from the background or a locked screen: show the real elapsed time at once.
            if new == .active { session.tick() }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            session.onStateChange = { persist($0) }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .sheet(isPresented: $showSave) {
            SaveBrewView(draft: draft) { _ in
                showSave = false
                finish()
            }
        }
    }

    // MARK: Bagian atas

    private var topBar: some View {
        HStack(alignment: .center, spacing: NBSpace.s) {
            NBMethodBadge(method: method, size: 40)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(model.name) · \(dose) g").font(.nbH3).foregroundStyle(NB.ink)
                if !gearLine.isEmpty && !compact { Text(gearLine).font(.nbSmall).foregroundStyle(NB.ink) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if compact {
                Button { session.soundOn.toggle() } label: {
                    Image(systemName: session.soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.nbStrong)
                }
                .buttonStyle(NBButtonStyle(fill: session.soundOn ? NB.surface : NB.surface2, radius: NBRadius.pill, minHeight: 44, hPadding: NBSpace.s))
                .accessibilityLabel(session.soundOn ? "Suara nyala" : "Suara mati")
                .sensoryFeedback(.selection, trigger: session.soundOn)
            }
            Button { close() } label: { Label("Tutup", systemImage: "xmark") }
                .buttonStyle(.nb)
        }
    }

    private var infoLine: String {
        var parts = ["\(dose) g", fmtRatio(ratio), gearStore.gear.grinder.settingText(engineClicks: clicks, espresso: model.isEspresso)]
        if model.temp > 0 { parts.append("\(tempC)°C") }
        return parts.joined(separator: " · ")
    }

    private var gearLine: String {
        [gearStore.gear.grinder.label, beanName].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var adjustNote: String? {
        var parts: [String] = []
        if adjustment.tempDeltaC != 0 { parts.append("suhu \(adjustment.tempDeltaC > 0 ? "+" : "")\(adjustment.tempDeltaC)°C") }
        if adjustment.bloomDeltaSec != 0 { parts.append("bloom \(adjustment.bloomDeltaSec > 0 ? "+" : "")\(adjustment.bloomDeltaSec) dtk") }
        guard !parts.isEmpty else { return nil }
        let text = parts.joined(separator: ", ") + " untuk bean ini"
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    // MARK: Kartu per metode

    private var stepLabel: String { session.started ? (current?.title ?? "") : "Siap" }

    /// V60: target berat paling besar.
    private var pourCard: some View {
        VStack(spacing: NBSpace.s) {
            NBLabel(stepLabel)
            targetView
            Text(subText).font(.nbBody).foregroundStyle(NB.muted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            tagsRow
            progress
        }
        .padding(NBSpace.l)
        .frame(maxWidth: .infinity)
        .nbBox(NB.surface, radius: NBRadius.lg)
    }

    /// Switch: status katup digambar besar, plus target berat atau hitung mundur rendam.
    private var switchCard: some View {
        let open = valveOpen
        return VStack(spacing: NBSpace.s) {
            HStack(spacing: NBSpace.m) {
                NBArt(.switchDripper(open: open)).frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: NBSpace.xxs) {
                    Text(open ? "Katup terbuka" : "Katup tertutup").font(.nbH2).foregroundStyle(NB.ink)
                    if !open, let at = valveAt {
                        Text(session.started ? "Buka dalam \(fmtClock(max(0, at - session.elapsed)))" : "Buka di \(fmtClock(at))")
                            .nbKitchenCountdownFont().monospacedDigit().foregroundStyle(NB.ink)
                    } else {
                        Text("Kopi mengalir ke server").font(.nbBody).foregroundStyle(NB.ink)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            Divider().overlay(NB.ink)
            NBLabel(stepLabel)
            targetView
            Text(subText).font(.nbBody).foregroundStyle(NB.muted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            progress
        }
        .padding(NBSpace.l)
        .frame(maxWidth: .infinity)
        .nbBox(NB.surface, radius: NBRadius.lg)
    }

    /// Espresso: target hasil dan jendela waktu shot.
    private var shotCard: some View {
        let window = model.timeWindow
        let yield = model.targetYield ?? Double(dose) * ratio
        return VStack(spacing: NBSpace.s) {
            NBLabel(session.started ? "Shot berjalan" : "Siap")
            HStack(alignment: .firstTextBaseline, spacing: NBSpace.xs) {
                Text(ScaleFormat.grams(yield, resolution: gearStore.gear.scaleResolution)).nbKitchenTargetFont().monospacedDigit()
                Text("g").font(.nbH2)
            }
            .foregroundStyle(NB.ink)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Target hasil \(Int(yield.rounded())) gram")
            if let window {
                Text("Stop di \(Int(window.min))–\(Int(window.max)) detik").font(.nbStrong).foregroundStyle(NB.ink)
                ShotWindowBar(elapsed: session.elapsed, window: window)
                Text(shotStatus(window)).font(.nbBody).foregroundStyle(NB.muted).multilineTextAlignment(.center)
            }
        }
        .padding(NBSpace.l)
        .frame(maxWidth: .infinity)
        .nbBox(NB.surface, radius: NBRadius.lg)
    }

    private func shotStatus(_ w: TimeWindow) -> String {
        let t = session.elapsed
        if !session.started { return "Mulai timer saat pompa dinyalakan." }
        if t < w.min { return "Belum masuk jendela. Perhatikan alirannya." }
        if t <= w.max { return "Di jendela target. Stop saat timbangan menunjukkan target." }
        return "Lewat target waktu. Stop sekarang dan catat."
    }

    @ViewBuilder
    private var targetView: some View {
        Group {
            if let grams = targetGrams {
                HStack(alignment: .firstTextBaseline, spacing: NBSpace.xs) {
                    Text(grams).nbKitchenTargetFont().monospacedDigit()
                    Text("g").font(.nbH2)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Tuang sampai \(grams) gram")
            } else if session.isDone {
                Text("✓").nbKitchenTargetFont()
            } else {
                Text(current?.title ?? "—").font(.nbTitle)
            }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(NB.ink)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var tagsRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: NBSpace.xs) { stepTags }
            VStack(spacing: NBSpace.xs) { stepTags }
        }
    }

    @ViewBuilder
    private var stepTags: some View {
        if let sw = current?.sw { NBTag(text: sw == "tutup" ? "Switch tutup" : "Switch buka", fill: sw == "tutup" ? NB.blue : NB.orange) }
        if let temp = current?.temp { NBTag(text: "\(Int(temp))°C", fill: NB.yellow) }
        if let tech = current?.tech, let name = engineStore.learn?.tech[tech]?.name { NBTag(text: name, fill: NB.lime) }
    }

    private var progress: some View {
        ProgressView(value: session.started ? session.timeline.progress(at: session.elapsed) : 0)
            .tint(NB.ink)
            .scaleEffect(x: 1, y: 2, anchor: .center)
            .padding(.top, NBSpace.xs)
            .accessibilityHidden(true)
    }

    private var valveAt: Double? { steps.first(where: { $0.sw == "buka" })?.t }
    private var valveOpen: Bool {
        guard let at = valveAt else { return true }
        return session.started && session.elapsed >= at
    }

    private var targetGrams: String? {
        guard let s = current, !session.isDone, s.isPour, let to = s.to else { return nil }
        return ScaleFormat.grams(to, resolution: gearStore.gear.scaleResolution)
    }

    private var subText: String {
        guard let s = current else { return "" }
        if !session.started {
            return s.isPour ? "\(s.title). Tekan Mulai tepat saat tuangan pertama." : s.note
        }
        return s.note
    }

    // MARK: Langkah berikutnya

    @ViewBuilder
    private var nextCue: some View {
        if session.isDone {
            Label("Selesai. Catat rasanya untuk saran cangkir berikutnya.", systemImage: "checkmark.circle.fill")
                .font(.nbStrong).foregroundStyle(NB.ink).multilineTextAlignment(.center)
        } else if let n = upcoming {
            let what = n.isPour && n.to != nil
                ? "\(n.title) sampai \(ScaleFormat.grams(n.to ?? 0, resolution: gearStore.gear.scaleResolution)) g" : n.title
            HStack(spacing: NBSpace.s) {
                if session.started {
                    Text(fmtClock(max(0, n.t - session.elapsed))).nbKitchenCountdownFont().monospacedDigit()
                        .padding(.horizontal, NBSpace.s)
                        .nbBox(NB.surface, radius: NBRadius.md)
                }
                VStack(alignment: .leading, spacing: 0) {
                    NBLabel(session.started ? "Berikutnya" : "Berikutnya di \(fmtClock(n.t))")
                    Text(what).font(.nbStrong).foregroundStyle(NB.ink)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Kontrol

    private var controls: some View {
        HStack(spacing: NBSpace.s) {
            Button {
                if session.isDone { close() } else { session.toggle() }
            } label: {
                Label(primaryTitle, systemImage: primaryIcon)
                    .font(.nbH2)
                    .frame(maxWidth: .infinity, minHeight: 64)
            }
            .buttonStyle(NBButtonStyle(fill: NB.lime, radius: NBRadius.lg, minHeight: 64))
            Button { session.reset() } label: {
                Image(systemName: "arrow.counterclockwise").font(.nbH2).frame(minWidth: 32, minHeight: 64)
            }
            .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.lg, minHeight: 64))
            .accessibilityLabel("Reset timer")
            .sensoryFeedback(.impact(weight: .light), trigger: session.started) { old, new in old && !new }
        }
    }

    private var primaryIcon: String {
        if session.isDone { return "square.and.pencil" }
        return session.running ? "pause.fill" : "play.fill"
    }

    private var primaryTitle: String {
        if session.isDone { return "Selesai, catat" }
        if session.running { return "Jeda" }
        return session.started ? "Lanjut" : "Mulai"
    }

    private var draft: BrewDraft {
        BrewDraft(recipeID: model.id, recipeName: model.name, dose: Double(dose), roast: roast, ratio: ratio, clicks: clicks,
                  seconds: Int(session.elapsed.rounded()), beanID: beanID, beanName: beanName,
                  tempC: Double(tempC), changeSummary: highlight, connected: connected)
    }

    private func close() {
        if session.started {
            session.pause()
            showSave = true
        } else {
            finish()
        }
    }

    /// The brew is over (saved, skipped or never started): nothing is left to resume.
    private func finish() {
        BrewSessionStore.clear()
        onClose()
    }

    private func persist(_ state: BrewSessionState) {
        guard let active else { return }
        guard state.started else { BrewSessionStore.clear(); return }
        BrewSessionStore.save(PersistedBrew(recipeID: active.recipeID, savedVersionID: active.savedVersionID,
                                            highlight: active.highlight, workspace: beanlog.workspace?.key.directoryName,
                                            savedAt: Date(), state: state))
    }
}

/// Bar waktu shot: jendela target diarsir, penanda bergerak mengikuti timer.
struct ShotWindowBar: View {
    let elapsed: Double
    let window: TimeWindow

    var body: some View {
        let maxT = window.max + 12
        GeometryReader { geo in
            let w = geo.size.width
            let x = { (t: Double) in CGFloat(min(maxT, max(0, t)) / maxT) * w }
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: NBRadius.xs).fill(NB.surface2)
                RoundedRectangle(cornerRadius: NBRadius.xs).fill(NB.green)
                    .frame(width: x(window.max) - x(window.min))
                    .offset(x: x(window.min))
                RoundedRectangle(cornerRadius: NBRadius.xs).stroke(NB.ink, lineWidth: NB.border)
                Rectangle().fill(NB.ink).frame(width: 4).offset(x: max(0, x(elapsed) - 2))
            }
        }
        .frame(height: 24)
        .accessibilityElement()
        .accessibilityLabel("Waktu shot \(Int(elapsed)) detik, target \(Int(window.min)) sampai \(Int(window.max)) detik")
    }
}
