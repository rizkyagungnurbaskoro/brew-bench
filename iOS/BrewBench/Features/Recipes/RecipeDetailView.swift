import SwiftUI
import SwiftData
import Charts

@MainActor
struct RecipeDetailView: View {
    let recipeID: String

    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var engineStore: EngineStore
    @EnvironmentObject private var sync: SyncService
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Bean> { $0.deletedAt == nil }, sort: \Bean.name) private var beans: [Bean]
    @Query private var favorites: [FavoriteRecipe]

    @State private var showControls = false
    @State private var pane: Pane = .ready
    @State private var showBrew = false
    @State private var showSave = false
    @State private var note = ""

    enum Pane: Hashable { case ready, steps, taste, dial }

    var body: some View {
        Group {
            if let recipe = engineStore.engine.recipe(recipeID),
               let model = engineStore.engine.build(id: recipeID, dose: Double(app.dose), roast: app.roast,
                                                    strength: app.strength, ratio: app.ratioOverride(for: recipe)) {
                content(recipe: recipe, model: model)
            } else {
                Text("Resep tidak ditemukan").font(.nbBody).padding()
            }
        }
        .nbScreen()
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { note = app.note(for: recipeID) }
    }

    // MARK: Isi

    @ViewBuilder
    private func content(recipe: RecipeSummary, model: BrewModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(model)
                summaryCard(recipe: recipe, model: model)
                specsGrid(model)
                panePicker
                paneContent(recipe: recipe, model: model)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom) { startBar }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(model.name).font(.nbH3).foregroundStyle(NB.ink).lineLimit(1)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { toggleFavorite() } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .foregroundStyle(NB.ink)
                }
                .accessibilityLabel(isFavorite ? "Hapus dari favorit" : "Tandai sebagai favorit")
            }
        }
        .fullScreenCover(isPresented: $showBrew) {
            BrewView(model: model, dose: app.dose, ratio: app.effectiveRatio(for: recipe),
                     clicks: clicksNow(model), roast: app.roast, beanID: selectedBean?.id,
                     beanName: selectedBean?.name ?? "") { showBrew = false }
        }
        .sheet(isPresented: $showSave) {
            SaveBrewView(draft: BrewDraft(recipeID: model.id, recipeName: model.name, dose: Double(app.dose), roast: app.roast,
                                          ratio: app.effectiveRatio(for: recipe), clicks: clicksNow(model), seconds: 0,
                                          beanID: selectedBean?.id, beanName: selectedBean?.name ?? "")) { _ in showSave = false }
        }
    }

    private var startBar: some View {
        Button { showBrew = true } label: {
            Text("Mulai brew")
                .font(.system(size: 18, weight: .heavy, design: .rounded))
                .frame(maxWidth: .infinity, minHeight: 58)
        }
        .buttonStyle(NBButtonStyle(fill: NB.lime, radius: 16, minHeight: 58))
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(NB.bg.overlay(alignment: .top) { NB.ink.frame(height: NB.border) }.ignoresSafeArea())
    }

    private func header(_ m: BrewModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                NBTag(text: m.isIced ? "Dingin" : "Panas", fill: m.isIced ? NB.blue : NB.orange)
                if m.exp { NBTag(text: "Eksperimen", fill: NB.lime) }
                NBTag(text: m.dripper)
            }
            Text(m.name).font(.system(size: 36, weight: .heavy, design: .rounded)).foregroundStyle(NB.ink)
            Text(m.tagline).font(.nbBody).foregroundStyle(NB.muted)
        }
    }

    private func summaryCard(recipe: RecipeSummary, model: BrewModel) -> some View {
        let manual = app.ratioOverride(for: recipe) != nil
        return NBCard {
            HStack(alignment: .top) {
                FlowLayout(spacing: 6) {
                    summaryChip("\(app.dose) g")
                    summaryChip(fmtRatio(app.effectiveRatio(for: recipe)) + (manual ? " ✎" : ""))
                    summaryChip(app.roast.title)
                    if !recipe.isEspresso && !recipe.fixedRatio && !manual { summaryChip(app.strength.title) }
                }
                Spacer(minLength: 8)
                Button(showControls ? "Selesai" : "Atur") { withAnimation { showControls.toggle() } }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, radius: 12, minHeight: 40))
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    NBLabel("Giling R3")
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(clicksNow(model))").font(.nbMono(30)).foregroundStyle(NB.ink)
                        Text("klik").font(.nbMono(14)).foregroundStyle(NB.ink)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    NBLabel("Waktu")
                    Text(model.finishText).font(.nbMono(18)).foregroundStyle(NB.ink)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .nbBox(NB.yellow, radius: 16, shadow: 3)
            .padding(.trailing, 3)
            if showControls {
                Divider().overlay(NB.ink)
                DoseControls(espresso: recipe.isEspresso)
                RatioControls(recipe: recipe)
            }
        }
    }

    private func summaryChip(_ text: String) -> some View {
        Text(text)
            .font(.nbMono(13))
            .foregroundStyle(NB.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(NB.surface2))
            .overlay(Capsule().stroke(NB.ink, lineWidth: 2))
    }

    private func specsGrid(_ m: BrewModel) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 0), GridItem(.flexible(), spacing: 0), GridItem(.flexible(), spacing: 0)], spacing: 0) {
            ForEach(Array(m.specs.enumerated()), id: \.offset) { _, s in
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.k.uppercased()).font(.system(size: 11, weight: .semibold, design: .monospaced))
                    Text(s.display).font(.nbMono(19)).minimumScaleFactor(0.6).lineLimit(1)
                }
                .foregroundStyle(NB.ink)
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .overlay(Rectangle().stroke(NB.ink, lineWidth: 1.25))
            }
        }
        .background(NB.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .nbBox(Color.clear, radius: 18, shadow: 4)
        .padding(.trailing, 4)
        .padding(.bottom, 4)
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
        VStack(alignment: .leading, spacing: 18) {
            NBCard {
                NBLabel("Bean")
                Menu {
                    Button("Tanpa bean tertentu") { app.todayBeanID = nil }
                    ForEach(beans) { b in
                        Button(b.name) { app.todayBeanID = b.id.uuidString; app.roast = b.roastKind }
                    }
                } label: {
                    HStack {
                        Text(selectedBean?.name ?? "Tanpa bean tertentu").font(.nbBody).foregroundStyle(NB.ink)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").foregroundStyle(NB.ink)
                    }
                    .padding(12)
                    .nbBox(NB.surface2, radius: 12, shadow: 2)
                    .padding(.trailing, 2)
                }
                if let b = selectedBean {
                    Text(b.name + (b.ageNote.map { " · " + $0 } ?? "")).font(.nbSmall).foregroundStyle(NB.muted)
                }
            }
            grindCard(m)
            NBCard {
                Text("Persiapan").font(.nbH3).foregroundStyle(NB.ink)
                ForEach(Array(m.prep.enumerated()), id: \.offset) { _, line in
                    bullet(line)
                }
                if m.isEspresso && (app.dose < 14 || app.dose > 22) {
                    Text("Dosis \(app.dose) g di luar kisaran basket espresso yang umum (14 sampai 22 g). Cek kapasitas basket lo.")
                        .font(.nbSmall).foregroundStyle(NB.ink)
                        .padding(10)
                        .nbBox(NB.yellow, radius: 12, shadow: 2)
                        .padding(.trailing, 2)
                }
            }
        }
    }

    private func grindCard(_ m: BrewModel) -> some View {
        let off = app.clickOffset(for: m.id)
        let c = clicksNow(m)
        return NBCard {
            Text("Grinder R3").font(.nbH3).foregroundStyle(NB.ink)
            HStack(alignment: .firstTextBaseline) {
                Text("\(c)").font(.nbMono(48, weight: .medium)).foregroundStyle(NB.ink)
                Text("klik dari nol").font(.nbMono(14)).foregroundStyle(NB.ink)
            }
            Text(c >= 60 ? "\(c / 60) putaran + \(c % 60) klik dari nol" : "\(c) klik dari nol")
                .font(.nbBody).foregroundStyle(NB.muted)
            Divider().overlay(NB.ink)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    NBLabel("Geser setting lo")
                    Text("Rekomendasi \(m.clicks) klik" + (off != 0 ? ", lo geser \(off > 0 ? "+" : "")\(off)" : "") + ". Minus lebih halus, plus lebih kasar.")
                        .font(.nbSmall).foregroundStyle(NB.muted)
                }
                Spacer(minLength: 8)
                NBRoundButton(systemName: "minus", label: "Satu klik lebih halus") { app.setClickOffset(off - 1, for: m.id) }
                NBRoundButton(systemName: "plus", label: "Satu klik lebih kasar") { app.setClickOffset(off + 1, for: m.id) }
            }
            if off != 0 {
                Button("Reset geseran") { app.setClickOffset(0, for: m.id) }
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(NB.ink)
            }
            Text(m.isEspresso
                 ? "Rentang espresso di R3 sekitar 20 sampai 40 klik. Satu klik R3 cukup besar untuk espresso, jadi fine-tune dulu lewat dosis plus minus 0,5 g atau hasil plus minus 2 g."
                 : "Rentang manual R3 untuk pour over: 90 sampai 130 klik.")
                .font(.nbSmall).foregroundStyle(NB.muted)
        }
    }

    // MARK: Langkah

    private func stepsPane(_ m: BrewModel) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            NBCard {
                Text("Langkah").font(.nbH3).foregroundStyle(NB.ink)
                ForEach(Array(m.steps.enumerated()), id: \.offset) { i, s in
                    VStack(alignment: .leading, spacing: 0) {
                        if i > 0 { Rectangle().fill(NB.ink).frame(height: 1.5).padding(.bottom, 10) }
                        stepRow(s)
                    }
                }
            }
            let points = flowPoints(m)
            if points.count > 1 {
                NBCard {
                    Text(m.isEspresso ? "Alur shot" : "Alur tuang").font(.nbH3).foregroundStyle(NB.ink)
                    Chart(points) { p in
                        LineMark(x: .value("Detik", p.t), y: .value("Gram", p.grams))
                            .foregroundStyle(NB.ink)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        PointMark(x: .value("Detik", p.t), y: .value("Gram", p.grams))
                            .foregroundStyle(NB.pink)
                            .symbolSize(70)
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
        HStack(alignment: .top, spacing: 12) {
            Text(fmtClock(s.t)).font(.nbMono(14)).foregroundStyle(NB.muted).frame(width: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(s.title).font(.nbH3).foregroundStyle(NB.ink)
                if s.isPour, let to = s.to {
                    Text("Sampai \(Int(to.rounded())) g" + (s.amt.map { " (+\(Int($0.rounded())) g)" } ?? ""))
                        .font(.nbMono(14)).foregroundStyle(NB.ink)
                }
                Text(s.note).font(.nbBody).foregroundStyle(NB.muted)
                HStack(spacing: 6) {
                    if let sw = s.sw { NBTag(text: sw == "tutup" ? "Switch tutup" : "Switch buka", fill: sw == "tutup" ? NB.blue : NB.orange) }
                    if let temp = s.temp { NBTag(text: "\(Int(temp))°C", fill: NB.yellow) }
                    if let tech = s.tech, let name = engineStore.learn?.tech[tech]?.name { NBTag(text: name, fill: NB.lime) }
                }
            }
        }
        .padding(.bottom, 10)
    }

    // MARK: Rasa

    private func tastePane(_ m: BrewModel) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if let p = m.profile {
                NBCard {
                    Text(m.exp ? "Prediksi rasa" : "Profil rasa").font(.nbH3).foregroundStyle(NB.ink)
                    Text(p.purpose).font(.nbBody).foregroundStyle(NB.ink)
                    tasteRow("Body", p.body)
                    tasteRow("Acidity", p.acid)
                    tasteRow("Sweetness", p.sweet)
                    tasteRow("Kejernihan", p.clear)
                }
            }
            NBCard {
                Text("Tentang resep").font(.nbH3).foregroundStyle(NB.ink)
                Text(m.about).font(.nbBody).foregroundStyle(NB.ink)
                if !m.flavor.isEmpty {
                    FlowLayout(spacing: 6) { ForEach(m.flavor, id: \.self) { NBTag(text: $0, fill: NB.lime) } }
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
                    VStack(alignment: .leading, spacing: 8) {
                        NBLabel("Hipotesis, belum teruji")
                        if !m.hypo.isEmpty { Text(m.hypo).font(.nbBody).foregroundStyle(NB.ink) }
                        ForEach(Array(m.watch.enumerated()), id: \.offset) { _, w in bullet(w) }
                        if !m.compare.isEmpty { Text(m.compare).font(.nbSmall).foregroundStyle(NB.ink) }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nbBox(NB.lime, radius: 14, shadow: 3)
                    .padding(.trailing, 3)
                }
            }
        }
    }

    private func tasteRow(_ title: String, _ r: Rated) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(NB.ink)
                Spacer()
                HStack(spacing: 4) {
                    ForEach(1...5, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(i <= r.score ? NB.green : NB.surface)
                            .frame(width: 22, height: 12)
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(NB.ink, lineWidth: 2))
                    }
                }
            }
            Text(r.text).font(.nbSmall).foregroundStyle(NB.muted)
        }
    }

    // MARK: Dial-in

    private func dialPane(_ m: BrewModel) -> some View {
        let pairs = (m.dialin + m.extraDial).filter { $0.count >= 2 }
        return VStack(alignment: .leading, spacing: 18) {
            NBCard {
                Text("Kalau rasanya meleset").font(.nbH3).foregroundStyle(NB.ink)
                if pairs.isEmpty {
                    Text("Untuk espresso, ubah satu hal per shot: klik, dosis, atau hasil. Lihat tab Belajar untuk diagnosa lengkap.")
                        .font(.nbBody).foregroundStyle(NB.muted)
                }
                ForEach(Array(pairs.enumerated()), id: \.offset) { _, p in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p[0]).font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(NB.ink)
                        Text(p[1]).font(.nbBody).foregroundStyle(NB.muted)
                    }
                }
            }
            NBCard {
                Text("Catatan lo").font(.nbH3).foregroundStyle(NB.ink)
                TextField("Klik, waktu total, rasa. Contoh: 108 klik, 3:05, manis tapi agak asam.", text: $note, axis: .vertical)
                    .lineLimit(3...6)
                    .padding(12)
                    .nbBox(NB.surface2, radius: 12, shadow: 2)
                    .padding(.trailing, 2)
                    .onChange(of: note) { _, new in app.setNote(new, for: recipeID) }
                Button("Catat brew ini ke Jurnal") { showSave = true }
                    .buttonStyle(.nb)
            }
        }
    }

    // MARK: Helper

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(NB.yellow)
                .frame(width: 10, height: 10)
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(NB.ink, lineWidth: 2))
                .rotationEffect(.degrees(45))
                .padding(.top, 6)
            Text(text).font(.nbBody).foregroundStyle(NB.ink)
        }
    }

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
