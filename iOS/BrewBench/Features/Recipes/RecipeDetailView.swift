import SwiftUI
import SwiftData
import Charts

@MainActor
struct RecipeDetailView: View {
    let recipeID: String

    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var engineStore: EngineStore
    @EnvironmentObject private var sync: SyncService
    @EnvironmentObject private var gearStore: GearStore
    @EnvironmentObject private var router: Router
    @Query(filter: #Predicate<Brew> { $0.deletedAt == nil }, sort: \Brew.brewedAt, order: .reverse) private var brews: [Brew]
    @State private var explainer: ExplainerTopic?
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Bean> { $0.deletedAt == nil }, sort: \Bean.name) private var beans: [Bean]
    @Query private var favorites: [FavoriteRecipe]

    @State private var showControls = false
    @State private var pane: Pane = .ready
    @State private var showSave = false
    @State private var note = ""

    enum Pane: Hashable { case ready, steps, taste, dial }

    var body: some View {
        Group {
            if let recipe = engineStore.engine.recipe(recipeID),
               let model = engineStore.engine.build(id: recipeID, dose: Double(app.dose(for: recipe)), roast: app.roast,
                                                    strength: app.strength, ratio: app.ratioOverride(for: recipe)) {
                content(recipe: recipe, model: model)
            } else {
                Text("Resep tidak ditemukan").font(.nbBody).padding()
            }
        }
        .nbScreen()
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            note = app.note(for: recipeID)
            if ScreenshotRoute.is(.steps) { pane = .steps }
            if ScreenshotRoute.is(.taste) { pane = .taste }
            if ScreenshotRoute.is(.dial) { pane = .dial }
            if ScreenshotRoute.is(.brew) { router.startBrew(recipeID) }
            if ScreenshotRoute.is(.save) { showSave = true }
        }
    }

    // MARK: Isi

    @ViewBuilder
    private func content(recipe: RecipeSummary, model: BrewModel) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: NBSpace.section) {
                    header(model)
                    summaryCard(recipe: recipe, model: model)
                    specsGrid(model)
                    panePicker.id("pane")
                    paneContent(recipe: recipe, model: model)
                }
                .nbPage(top: 12)
            }
            .task {
                guard ScreenshotRoute.is(.prep, .steps, .taste, .dial) else { return }
                try? await Task.sleep(for: .milliseconds(500))
                proxy.scrollTo("pane", anchor: .top)
            }
        }
        .safeAreaInset(edge: .bottom) { startBar }
        .toolbar {
            ToolbarItem(placement: .principal) {
                // Bar navigasi memang satu baris; nama lengkap tampil membungkus di header.
                Text(model.name).font(.nbH3).foregroundStyle(NB.ink).lineLimit(1).truncationMode(.tail)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { toggleFavorite() } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .foregroundStyle(NB.ink)
                }
                .accessibilityLabel(isFavorite ? "Hapus dari favorit" : "Tandai sebagai favorit")
                .sensoryFeedback(.impact(weight: .light), trigger: isFavorite)
            }
        }
        .sheet(item: $explainer) { ExplainerSheet(topic: $0) }
        .sheet(isPresented: $showSave) {
            SaveBrewView(draft: BrewDraft(recipeID: model.id, recipeName: model.name, dose: Double(app.dose(for: recipe)), roast: app.roast,
                                          ratio: app.effectiveRatio(for: recipe), clicks: clicksNow(model), seconds: 0,
                                          beanID: selectedBean?.id, beanName: selectedBean?.name ?? "")) { _ in showSave = false }
        }
    }

    private var startBar: some View {
        Button { router.startBrew(recipeID) } label: {
            Label("Mulai brew", systemImage: "play.fill")
                .font(.system(.body, design: .rounded, weight: .bold))
                .frame(maxWidth: .infinity, minHeight: 54)
        }
        .buttonStyle(NBButtonStyle(fill: NB.lime, radius: NBRadius.md, minHeight: 54))
        .padding(.horizontal, NBSpace.screen)
        .padding(.top, NBSpace.s)
        .padding(.bottom, NBSpace.xs)
        .background(NB.bg.overlay(alignment: .top) { NB.ink.frame(height: NB.border) }.ignoresSafeArea())
    }

    private func header(_ m: BrewModel) -> some View {
        let method = BrewMethod(m)
        return HStack(alignment: .top, spacing: NBSpace.m) {
            VStack(alignment: .leading, spacing: NBSpace.xs) {
                FlowLayout(spacing: NBSpace.xs) {
                    NBTag(text: method.title, fill: method.color)
                    NBTag(text: m.isIced ? "Dingin" : "Panas", fill: NB.surface, systemImage: m.isIced ? "snowflake" : "flame.fill")
                    if m.exp { NBTag(text: "Eksperimen", fill: NB.lime, systemImage: "testtube.2") }
                }
                Text(m.name).font(.nbTitle).foregroundStyle(NB.ink).padding(.top, NBSpace.xxs)
                Text(m.tagline).font(.nbBody).foregroundStyle(NB.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            NBMethodBadge(method: method, size: 64)
        }
    }

    private func summaryCard(recipe: RecipeSummary, model: BrewModel) -> some View {
        let manual = app.ratioOverride(for: recipe) != nil
        return NBCard {
            NBSectionHeader(title: "Takaran", systemName: "scalemass.fill", fill: NB.yellow, compact: true) {
                Button { withAnimation { showControls.toggle() } } label: {
                    Label(showControls ? "Selesai" : "Atur", systemImage: showControls ? "checkmark" : "slider.horizontal.3")
                }
                .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 40, hPadding: NBSpace.s))
            }
            FlowLayout(spacing: NBSpace.xs) {
                summaryChip("\(app.dose(for: recipe)) g")
                summaryChip(fmtRatio(app.effectiveRatio(for: recipe)) + (manual ? " ✎" : ""))
                summaryChip(app.roast.title)
                if !recipe.isEspresso && !recipe.fixedRatio && !manual { summaryChip(app.strength.title) }
            }
            HStack(alignment: .bottom, spacing: NBSpace.s) {
                VStack(alignment: .leading, spacing: NBSpace.xxs) {
                    NBLabel("Giling · \(grinder.label)")
                    Text(grinder.settingText(engineClicks: clicksNow(model), espresso: model.isEspresso))
                        .font(.nbMonoLarge).foregroundStyle(NB.ink)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: NBSpace.xxs) {
                    NBLabel("Waktu")
                    Text(model.finishText).font(.nbMonoValue).foregroundStyle(NB.ink)
                        .multilineTextAlignment(.trailing)
                }
                .padding(.bottom, NBSpace.xxs)
            }
            .padding(NBSpace.m)
            .frame(maxWidth: .infinity)
            .nbBox(NB.yellow, radius: NBRadius.md)
            if showControls {
                Divider().overlay(NB.ink)
                DoseControls(espresso: recipe.isEspresso)
                RatioControls(recipe: recipe)
            }
        }
    }

    private func summaryChip(_ text: String) -> some View {
        Text(text)
            .font(.nbMonoBody)
            .foregroundStyle(NB.ink)
            .padding(.horizontal, NBSpace.s)
            .padding(.vertical, NBSpace.xxs)
            .background(Capsule().fill(NB.surface2))
            .overlay(Capsule().stroke(NB.ink, lineWidth: NB.border))
    }

    private func specsGrid(_ m: BrewModel) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 0), GridItem(.flexible(), spacing: 0), GridItem(.flexible(), spacing: 0)], spacing: 0) {
            ForEach(Array(m.specs.enumerated()), id: \.offset) { _, s in
                VStack(alignment: .leading, spacing: NBSpace.xxs) {
                    Text(s.k.uppercased()).font(.nbLabel).foregroundStyle(NB.muted)
                    Text(s.display).font(.nbMonoValue)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(NB.ink)
                .padding(.horizontal, NBSpace.m)
                .padding(.vertical, NBSpace.s)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(Rectangle().stroke(NB.ink, lineWidth: NB.rule))
            }
        }
        .background(NB.surface)
        .clipShape(RoundedRectangle(cornerRadius: NBRadius.lg))
        .nbBox(Color.clear, radius: NBRadius.lg)
    }

    private var panePicker: some View {
        NBSegment(options: [(value: Pane.ready, title: "Siap"), (value: Pane.steps, title: "Langkah"),
                            (value: Pane.taste, title: "Rasa"), (value: Pane.dial, title: "Dial-in")],
                  selection: $pane)
    }

    @ViewBuilder
    private func paneContent(recipe: RecipeSummary, model: BrewModel) -> some View {
        switch pane {
        case .ready: readyPane(model)
        case .steps: stepsPane(model)
        case .taste: tastePane(model)
        case .dial: dialPane(model)
        }
    }

    // MARK: Siap

    private func readyPane(_ m: BrewModel) -> some View {
        VStack(alignment: .leading, spacing: NBSpace.section) {
            NBCard {
                NBSectionHeader(title: "Bean", systemName: "leaf.fill", fill: NB.green, compact: true)
                Menu {
                    Button("Tanpa bean tertentu") { app.todayBeanID = nil }
                    ForEach(beans) { b in
                        Button(b.name) { app.todayBeanID = b.id.uuidString; app.roast = b.roastKind }
                    }
                } label: {
                    HStack(spacing: NBSpace.s) {
                        Text(selectedBean?.name ?? "Tanpa bean tertentu").font(.nbBody).foregroundStyle(NB.ink)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.up.chevron.down").font(.nbSmall).foregroundStyle(NB.ink)
                    }
                    .padding(.horizontal, NBSpace.m)
                    .padding(.vertical, NBSpace.s)
                    .nbBox(NB.surface2, radius: NBRadius.md)
                }
                if let b = selectedBean {
                    Text(b.name + (b.ageNote.map { " · " + $0 } ?? "")).font(.nbSmall).foregroundStyle(NB.muted)
                }
            }
            beanAdjustCard(m)
            grindCard(m)
            NBCard {
                NBSectionHeader(title: "Persiapan", systemName: "checklist", fill: NB.lime, compact: true)
                ForEach(Array(m.prep.enumerated()), id: \.offset) { _, line in
                    bullet(line)
                }
                let hints = GearHints.prep(for: m, dose: app.dose(espresso: m.isEspresso), gear: gearStore.gear)
                if !hints.isEmpty {
                    VStack(alignment: .leading, spacing: NBSpace.s) {
                        Label("Sesuai peralatan lo", systemImage: "wrench.and.screwdriver")
                            .font(.nbLabel).foregroundStyle(NB.ink)
                        ForEach(hints, id: \.self) { h in
                            Text(h).font(.nbSmall).foregroundStyle(NB.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(NBSpace.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nbBox(NB.yellow, radius: NBRadius.md)
                }
            }
        }
    }

    private func grindCard(_ m: BrewModel) -> some View {
        let off = app.clickOffset(for: m.id)
        let c = clicksNow(m)
        let method = GrindConverter.method(espresso: m.isEspresso)
        let setting = GrindConverter.convert(engineClicks: c, method: method, grinder: grinder)
        let warnings = GrindConverter.warnings(engineClicks: c, method: method, grinder: grinder)
        let step = GrindConverter.engineClicksPerStep(grinder)
        return NBCard {
            HStack(spacing: NBSpace.s) {
                NBArtBadge(kind: .grinder, fill: NB.yellow, size: 40)
                Text(grinder.name).font(.nbH3).foregroundStyle(NB.ink)
            }
            HStack(alignment: .firstTextBaseline, spacing: NBSpace.xs) {
                Text(GrindConverter.text(setting, engineClicks: c, grinder: grinder)).font(.nbMonoLarge).foregroundStyle(NB.ink)
                Text("dari nol").font(.nbMonoBody).foregroundStyle(NB.ink)
            }
            if let v = setting?.value, grinder.adjustment == .clicks, Int(v.rounded()) >= grinder.clicksPerRotation {
                Text(grinder.rotationText(Int(v.rounded())) + " dari nol").font(.nbBody).foregroundStyle(NB.muted)
            }
            Text(GrindConverter.basisNote(setting, grinder: grinder)).font(.nbSmall).foregroundStyle(NB.muted)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(warnings, id: \.self) { w in
                Label(w, systemImage: "exclamationmark.triangle.fill").font(.nbSmall).foregroundStyle(NB.ink).nbInset(NB.pink)
            }
            Divider().overlay(NB.ink)
            HStack(spacing: NBSpace.item) {
                VStack(alignment: .leading, spacing: NBSpace.xxs) {
                    NBLabel("Geser setting lo")
                    Text("Rekomendasi \(grinder.settingText(engineClicks: m.clicks, espresso: m.isEspresso))"
                         + (off != 0 ? ", lo geser \(GrindConverter.changeText(engineDelta: off, fromEngine: m.clicks, method: method, grinder: grinder))" : "")
                         + ". Minus lebih halus, plus lebih kasar.")
                        .font(.nbSmall).foregroundStyle(NB.muted)
                }
                Spacer(minLength: NBSpace.xs)
                NBRoundButton(systemName: "minus", label: "Satu langkah lebih halus") { app.setClickOffset(off - step, for: m.id) }
                NBRoundButton(systemName: "plus", label: "Satu langkah lebih kasar") { app.setClickOffset(off + step, for: m.id) }
            }
            if off != 0 {
                Button { app.setClickOffset(0, for: m.id) } label: { Label("Reset geseran", systemImage: "arrow.uturn.backward") }
                    .font(.nbStrong).foregroundStyle(NB.ink).frame(minHeight: 44)
            }
            Text(rangeText(m))
                .font(.nbSmall).foregroundStyle(NB.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func rangeText(_ m: BrewModel) -> String {
        let esp = m.isEspresso
        let name = esp ? "espresso" : "pour over"
        let engine = esp ? GrindConverter.engineEspressoRange : GrindConverter.engineFilterRange
        let lo = grinder.settingText(engineClicks: Int(engine.min), espresso: esp)
        let hi = grinder.settingText(engineClicks: Int(engine.max), espresso: esp)
        var text = "Rentang \(name) di \(grinder.label): sekitar \(lo) sampai \(hi)."
        if esp { text += " Satu klik cukup besar untuk espresso, jadi fine-tune dulu lewat dosis plus minus 0,5 g atau hasil plus minus 2 g." }
        return text
    }

    /// Penyesuaian dari detail bean (roast, proses, ketinggian, umur), dengan satu baris alasan per aturan.
    @ViewBuilder
    private func beanAdjustCard(_ m: BrewModel) -> some View {
        if let b = selectedBean {
            let adj = BeanRules.adjust(b.ruleInput(espresso: m.isEspresso))
            if !adj.isEmpty {
                let method = GrindConverter.method(espresso: m.isEspresso)
                let off = app.clickOffset(for: m.id)
                NBCard(fill: NB.green) {
                    NBSectionHeader(title: "Disesuaikan untuk \(b.short.isEmpty ? b.name : b.short)", systemName: "wand.and.stars", fill: NB.lime, compact: true)
                    FlowLayout(spacing: NBSpace.xs) {
                        if adj.tempDeltaC != 0 {
                            NBTag(text: "Suhu \(Int(m.temp) + adj.tempDeltaC)°C (\(adj.tempDeltaC > 0 ? "+" : "")\(adj.tempDeltaC))", fill: NB.surface, systemImage: "thermometer.medium")
                        }
                        if adj.grindClicks != 0 {
                            NBTag(text: GrindConverter.changeText(engineDelta: adj.grindClicks, fromEngine: m.clicks, method: method, grinder: grinder),
                                  fill: NB.surface, systemImage: "gearshape.2.fill")
                        }
                        if adj.bloomDeltaSec != 0 {
                            NBTag(text: "Bloom \(adj.bloomDeltaSec > 0 ? "+" : "")\(adj.bloomDeltaSec) dtk", fill: NB.surface, systemImage: "timer")
                        }
                    }
                    ForEach(adj.lines, id: \.self) { line in
                        Label(line, systemImage: "arrow.turn.down.right").font(.nbSmall).foregroundStyle(NB.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if adj.grindClicks != 0 && off != adj.grindClicks {
                        Button { app.setClickOffset(adj.grindClicks, for: m.id) } label: {
                            Label("Terapkan ke setelan giling", systemImage: "checkmark")
                        }
                        .buttonStyle(NBButtonStyle(fill: NB.surface))
                    }
                    if adj.tempDeltaC != 0 || adj.bloomDeltaSec != 0 {
                        Text("Suhu dan bloom ikut tampil di layar brew.").font(.nbSmall).foregroundStyle(NB.ink)
                    }
                }
            }
        }
    }

    // MARK: Langkah

    private func stepsPane(_ m: BrewModel) -> some View {
        VStack(alignment: .leading, spacing: NBSpace.section) {
            NBCard {
                NBSectionHeader(title: "Langkah", systemName: "list.number", fill: BrewMethod(m).color, compact: true)
                ForEach(Array(m.steps.enumerated()), id: \.offset) { i, s in
                    VStack(alignment: .leading, spacing: 0) {
                        if i > 0 { Rectangle().fill(NB.ink.opacity(0.85)).frame(height: 1).padding(.bottom, NBSpace.m) }
                        stepRow(s)
                    }
                }
            }
            let points = flowPoints(m)
            if points.count > 1 {
                NBCard {
                    NBSectionHeader(title: m.isEspresso ? "Alur shot" : "Alur tuang", systemName: "chart.xyaxis.line", fill: NB.blue, compact: true)
                    Chart(points) { p in
                        LineMark(x: .value("Detik", p.t), y: .value("Gram", p.grams))
                            .foregroundStyle(NB.ink)
                            .lineStyle(StrokeStyle(lineWidth: NB.border, lineCap: .round, lineJoin: .round))
                        PointMark(x: .value("Detik", p.t), y: .value("Gram", p.grams))
                            .foregroundStyle(NB.pink)
                            .symbolSize(60)
                    }
                    .frame(height: 180)
                    Text(m.isEspresso ? "Garis menunjukkan berat hasil di timbangan terhadap waktu."
                                      : "Garis menunjukkan total air di timbangan. Tuang sampai angka di titik, bukan jumlah per tuangan.")
                        .font(.nbSmall).foregroundStyle(NB.muted)
                }
            }
        }
    }

    private struct FlowPoint: Identifiable {
        let id: Int
        let t: Double
        let grams: Double
    }

    private func flowPoints(_ m: BrewModel) -> [FlowPoint] {
        var pts = [FlowPoint(id: 0, t: 0, grams: 0)]
        for (i, s) in m.steps.enumerated() {
            if let to = s.to { pts.append(FlowPoint(id: i + 1, t: s.t + (s.dur ?? 0), grams: to)) }
        }
        return pts
    }

    private func stepRow(_ s: Step) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: NBSpace.m) {
            Text(fmtClock(s.t)).font(.nbMonoBody).foregroundStyle(NB.muted).frame(minWidth: 40, alignment: .leading)
            VStack(alignment: .leading, spacing: NBSpace.xs) {
                Text(s.title).font(.nbH3).foregroundStyle(NB.ink)
                if s.isPour, let to = s.to {
                    Text("Sampai \(ScaleFormat.grams(to, resolution: gearStore.gear.scaleResolution)) g"
                         + (s.amt.map { " (+\(ScaleFormat.grams($0, resolution: gearStore.gear.scaleResolution)) g)" } ?? ""))
                        .font(.nbMonoBody).foregroundStyle(NB.ink)
                }
                Text(s.note).font(.nbBody).foregroundStyle(NB.muted)
                FlowLayout(spacing: NBSpace.xs) {
                    if let sw = s.sw { NBTag(text: sw == "tutup" ? "Switch tutup" : "Switch buka", fill: sw == "tutup" ? NB.blue : NB.orange) }
                    if let temp = s.temp { NBTag(text: "\(Int(temp))°C", fill: NB.yellow) }
                    if let tech = s.tech, let name = engineStore.learn?.tech[tech]?.name { NBTag(text: name, fill: NB.lime) }
                }
            }
        }
        .padding(.bottom, NBSpace.m)
    }

    // MARK: Rasa

    private func tastePane(_ m: BrewModel) -> some View {
        VStack(alignment: .leading, spacing: NBSpace.section) {
            if let p = m.profile {
                NBCard {
                    NBSectionHeader(title: m.exp ? "Prediksi rasa" : "Profil rasa", systemName: "drop.fill", fill: NB.pink, compact: true)
                    Text(p.purpose).font(.nbBody).foregroundStyle(NB.ink)
                    tasteRow("Body", p.body)
                    tasteRow("Acidity", p.acid)
                    tasteRow("Sweetness", p.sweet)
                    tasteRow("Kejernihan", p.clear)
                }
            }
            NBCard {
                NBSectionHeader(title: "Tentang resep", systemName: "book.fill", fill: NB.yellow, compact: true)
                Text(m.about).font(.nbBody).foregroundStyle(NB.ink)
                if !m.flavor.isEmpty {
                    FlowLayout(spacing: NBSpace.xs) { ForEach(m.flavor, id: \.self) { NBTag(text: $0, fill: NB.lime) } }
                }
                if !m.best.isEmpty {
                    NBLabel("Cocok untuk")
                    Text(m.best).font(.nbBody).foregroundStyle(NB.muted)
                }
                if !m.why.isEmpty {
                    NBLabel("Kenapa begini")
                    ForEach(Array(m.why.enumerated()), id: \.offset) { _, w in bullet(w) }
                }
                if m.exp {
                    VStack(alignment: .leading, spacing: NBSpace.xs) {
                        NBLabel("Hipotesis, belum teruji")
                        if !m.hypo.isEmpty { Text(m.hypo).font(.nbBody).foregroundStyle(NB.ink) }
                        ForEach(Array(m.watch.enumerated()), id: \.offset) { _, w in bullet(w) }
                        if !m.compare.isEmpty { Text(m.compare).font(.nbSmall).foregroundStyle(NB.ink) }
                    }
                    .padding(NBSpace.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nbBox(NB.lime, radius: NBRadius.md)
                }
            }
        }
    }

    private func tasteRow(_ title: String, _ r: Rated) -> some View {
        VStack(alignment: .leading, spacing: NBSpace.xxs) {
            HStack {
                Text(title).font(.nbStrong).foregroundStyle(NB.ink)
                Spacer()
                HStack(spacing: NBSpace.xxs) {
                    ForEach(1...5, id: \.self) { i in
                        RoundedRectangle(cornerRadius: NBRadius.xs)
                            .fill(i <= r.score ? NB.green : NB.surface)
                            .frame(width: 20, height: 10)
                            .overlay(RoundedRectangle(cornerRadius: NBRadius.xs).stroke(NB.ink, lineWidth: NB.border))
                    }
                }
            }
            Text(r.text).font(.nbSmall).foregroundStyle(NB.muted)
        }
    }

    // MARK: Dial-in

    /// Saran cangkir berikutnya dari seduhan terakhir resep ini (dan bean yang sama kalau dipilih).
    @ViewBuilder
    private func nextCupFromLastBrew(_ m: BrewModel) -> some View {
        let last = brews.first { $0.recipeID == recipeID && (selectedBean == nil || $0.beanID == selectedBean?.id) }
        if let last, let r = DialInApply.context(for: last, engine: engineStore.engine, app: app) {
            let (ctx, recipe, model) = r
            let s = DialIn.suggest(ctx)
            VStack(alignment: .leading, spacing: NBSpace.xs) {
                Text("Dari seduhan \(last.brewedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute())), \(last.rating) bintang"
                     + (last.tastes.isEmpty ? "" : ", " + Taste.allCases.filter { last.tastes.contains($0) }.map { $0.title.lowercased() }.joined(separator: ", ")))
                    .font(.nbSmall).foregroundStyle(NB.ink)
                NextCupCard(suggestion: s, headline: DialInApply.headline(s, recipe: recipe, model: model, app: app, grinder: grinder),
                            method: BrewMethod(recipe), onExplain: { explainer = $0 }) {
                    let headline = DialInApply.headline(s, recipe: recipe, model: model, app: app, grinder: grinder)
                    DialInApply.apply(s, recipe: recipe, model: model, app: app)
                    router.startBrew(recipeID, highlight: s.change == .keep ? nil : headline)
                }
            }
        }
    }

    private var espressoLabCard: some View {
        NBCard(fill: BrewMethod.espresso.color) {
            NBSectionHeader(title: "Mode belajar espresso", systemName: "graduationcap.fill", fill: NB.surface, compact: true)
            Text("Atur dosis dan target, jalankan timer shot, catat hasil dan waktu, lalu dapat saran giling berikutnya.")
                .font(.nbBody).foregroundStyle(NB.ink).fixedSize(horizontal: false, vertical: true)
            Button { router.espressoLab = ActiveBrew(recipeID: recipeID) } label: {
                Label("Dial in espresso", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 52))
        }
    }

    private func dialPane(_ m: BrewModel) -> some View {
        let pairs = (m.dialin + m.extraDial).filter { $0.count >= 2 }
        return VStack(alignment: .leading, spacing: NBSpace.section) {
            nextCupFromLastBrew(m)
            if m.isEspresso { espressoLabCard }
            NBCard {
                NBSectionHeader(title: "Kalau rasanya meleset", systemName: "wrench.and.screwdriver.fill", fill: NB.orange, compact: true)
                if pairs.isEmpty {
                    Text("Untuk espresso, ubah satu hal per shot: klik, dosis, atau hasil. Lihat tab Belajar untuk diagnosa lengkap.")
                        .font(.nbBody).foregroundStyle(NB.muted)
                }
                ForEach(Array(pairs.enumerated()), id: \.offset) { _, p in
                    VStack(alignment: .leading, spacing: NBSpace.xxs) {
                        Text(p[0]).font(.nbStrong).foregroundStyle(NB.ink)
                        Text(p[1]).font(.nbBody).foregroundStyle(NB.muted)
                    }
                }
            }
            NBCard {
                NBSectionHeader(title: "Catatan lo", systemName: "square.and.pencil", fill: NB.yellow, compact: true)
                TextField("Klik, waktu total, rasa. Contoh: 108 klik, 3:05, manis tapi agak asam.", text: $note, axis: .vertical)
                    .lineLimit(3...6)
                    .font(.nbBody)
                    .padding(NBSpace.m)
                    .nbBox(NB.surface2, radius: NBRadius.md)
                    .onChange(of: note) { _, new in app.setNote(new, for: recipeID) }
                Button { showSave = true } label: { Label("Catat brew ini ke Jurnal", systemImage: "square.and.pencil") }
                    .buttonStyle(.nb)
            }
        }
    }

    // MARK: Helper

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: NBSpace.s) {
            RoundedRectangle(cornerRadius: NBRadius.xs).fill(NB.yellow)
                .frame(width: 8, height: 8)
                .overlay(RoundedRectangle(cornerRadius: NBRadius.xs).stroke(NB.ink, lineWidth: NB.border))
                .rotationEffect(.degrees(45))
                .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 1 }
            Text(text).font(.nbBody).foregroundStyle(NB.ink)
        }
    }

    private var grinder: Grinder { gearStore.gear.grinder }

    private func clicksNow(_ m: BrewModel) -> Int { max(0, m.clicks + app.clickOffset(for: m.id)) }

    private var selectedBean: Bean? {
        guard let id = app.todayBeanID else { return nil }
        return beans.first(where: { $0.id.uuidString == id })
    }

    private var isFavorite: Bool { favorites.first(where: { $0.recipeID == recipeID })?.isFavorite ?? false }

    private func toggleFavorite() {
        if let fav = favorites.first(where: { $0.recipeID == recipeID }) {
            fav.isFavorite.toggle()
            fav.touch()
        } else {
            context.insert(FavoriteRecipe(recipeID: recipeID, isFavorite: true))
        }
        try? context.save()
        sync.scheduleSync()
    }
}
