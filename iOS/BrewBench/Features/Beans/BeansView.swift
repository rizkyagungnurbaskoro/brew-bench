import SwiftUI
import BrewShared
import SwiftData

@MainActor
struct BeansView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var engineStore: EngineStore
    @Query(filter: #Predicate<Bean> { $0.deletedAt == nil }, sort: \Bean.name) private var beans: [Bean]
    @State private var editing: Bean?
    @State private var timeline: Bean?
    @State private var adding = false
    @EnvironmentObject private var beanlog: BeanLogConnection
    /// Mode BeanLog: rak BeanLog atau rak lokal (keduanya tetap ada, tidak dicampur).
    @State private var showLocal = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NBSpace.section) {
                    if beanlog.isConnected {
                        NBSegment(options: [(false, L10n.BeanLog.title), (true, "Rak lokal")], selection: $showLocal)
                            .accessibilityIdentifier("beans.mode")
                    }
                    if beanlog.isConnected && !showLocal {
                        ConnectedShelfView()
                    } else {
                        localShelf
                    }
                }
                .nbPage()
            }
            .nbScreen()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $editing) { bean in BeanEditView(bean: bean) }
            .sheet(item: $timeline) { bean in BeanTimelineView(bean: bean) }
            .sheet(isPresented: $adding) { BeanCatalogPicker { adding = false } }
            .onAppear {
                if ScreenshotRoute.is(.beanpicker) { adding = true }
                if ScreenshotRoute.is(.timeline) { timeline = beans.first { $0.name.contains("Bura") } ?? beans.first }
            }
        }
    }

    @ViewBuilder
    private var localShelf: some View {
                    HStack(alignment: .bottom, spacing: NBSpace.s) {
                        NBHeader(kicker: "\(beans.count) di rak", title: "Beans")
                        Button { adding = true } label: { Label("Tambah", systemImage: "plus") }
                            .buttonStyle(NBButtonStyle(fill: NB.lime, radius: NBRadius.md, minHeight: 44))
                    }
                    if beans.isEmpty {
                        NBEmptyState(art: .bean, title: "Rak masih kosong",
                                     message: "Tambah bean yang lagi lo pakai supaya saran resep dan umur roast ikut menyesuaikan.") {
                            Button { adding = true } label: { Label("Tambah bean", systemImage: "plus") }
                                .buttonStyle(NBButtonStyle(fill: NB.lime))
                        }
                    }
                    ForEach(beans) { bean in
                        beanCard(bean)
                    }
    }

    private func color(_ b: Bean) -> Color {
        NB.beanColors[Int(b.id.uuid.0) % NB.beanColors.count]
    }

    private func beanCard(_ b: Bean) -> some View {
        let isToday = app.todayBeanID == b.id.uuidString
        return NBCard(fill: color(b)) {
            HStack(alignment: .top, spacing: NBSpace.s) {
                NBArtBadge(kind: .bean, fill: NB.surface, size: 44)
                VStack(alignment: .leading, spacing: NBSpace.xs) {
                    Text(b.name).font(.nbH2).foregroundStyle(NB.ink)
                    Text([b.roaster, (b.roastLevel ?? b.roastKind.title.lowercased()) + " roast"].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.nbMonoSmall).foregroundStyle(NB.ink)
                    let origin = [b.origin, b.region, b.process, b.variety, b.altitudeM.map { "\($0) m" }].compactMap { $0 }.filter { !$0.isEmpty }
                    if !origin.isEmpty {
                        Label(origin.joined(separator: " · "), systemImage: "globe.asia.australia.fill").font(.nbSmall).foregroundStyle(NB.ink)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isToday { NBTag(text: "Dipakai", fill: NB.surface, systemImage: "checkmark") }
            }
            if let note = b.ageNote {
                Label(note, systemImage: "calendar").font(.nbSmall).foregroundStyle(NB.ink)
            }
            if !b.notes.isEmpty {
                FlowLayout(spacing: NBSpace.xs) { ForEach(b.notes, id: \.self) { NBTag(text: $0, fill: NB.surface) } }
            }
            if !b.about.isEmpty { Text(b.about).font(.nbBody).foregroundStyle(NB.ink) }
            if !b.tip.isEmpty {
                Label(b.tip, systemImage: "lightbulb.fill").font(.nbSmall).foregroundStyle(NB.ink)
                    .nbInset(NB.surface)
            }
            let valid = b.recipeIDs.filter { engineStore.engine.recipe($0) != nil }
            if !valid.isEmpty {
                NBSectionHeader(title: "Resep yang cocok", systemName: "book.fill", fill: NB.surface, compact: true)
                    .padding(.top, NBSpace.xxs)
                FlowLayout(spacing: NBSpace.xs) {
                    ForEach(valid, id: \.self) { id in
                        if let r = engineStore.engine.recipe(id) {
                            // Warna chip = warna metode resep.
                            NBChip(title: r.name, selected: true, fill: BrewMethod(r).color) { router.openRecipe(id) }
                                .accessibilityRemoveTraits(.isSelected)
                        }
                    }
                }
            }
            FlowLayout(spacing: NBSpace.item) {
                Button { selectBean(b, app: app) } label: {
                    Label(isToday ? "Lepas" : "Pakai hari ini", systemImage: isToday ? "xmark.circle" : "checkmark.circle")
                }
                .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 44))
                .sensoryFeedback(.selection, trigger: isToday)
                Button { timeline = b } label: { Label("Dial-in", systemImage: "chart.line.uptrend.xyaxis") }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 44))
                Button { editing = b } label: { Label("Edit", systemImage: "pencil") }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 44))
            }
        }
    }
}

@MainActor
struct BeanEditView: View {
    let bean: Bean?
    /// Entri katalog untuk mengisi form bean baru.
    var catalogEntry: BeanCatalogEntryDTO? = nil
    /// true kalau tersimpan. Kalau nil, sheet ditutup sendiri.
    var onDone: ((Bool) -> Void)? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var sync: SyncService
    @EnvironmentObject private var catalog: CatalogService

    @State private var name = ""
    @State private var short = ""
    @State private var roaster = ""
    @State private var roast: Roast = .light
    @State private var hasDate = false
    @State private var roastDate = Date()
    @State private var notes = ""
    @State private var about = ""
    @State private var tip = ""
    @State private var confirmDelete = false
    @State private var origin = ""
    @State private var region = ""
    @State private var process = ""
    @State private var variety = ""
    @State private var altitude = ""
    @State private var roastLevel = ""
    @State private var certifications = ""
    @State private var catalogID: String?
    @State private var catalogSource: CatalogSource?

    static let roastLevels = ["light", "medium-light", "medium", "medium-dark", "dark"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.section) {
                HStack(spacing: NBSpace.m) {
                    NBArtBadge(kind: .bean, fill: NB.surface, size: 56)
                    Text(bean == nil ? "Bean baru" : "Edit bean").font(.nbTitle).foregroundStyle(NB.ink)
                }
                field("Nama", "Contoh: Tropi Frutty", $name)
                field("Nama pendek (opsional)", "Tampil di chip", $short)
                if let catalogSource {
                    HStack(spacing: NBSpace.xs) {
                        NBSourceBadge(source: catalogSource)
                        Text("Diisi dari katalog. Lengkapi tanggal roast.").font(.nbSmall).foregroundStyle(NB.muted)
                    }
                }
                field("Roaster", "Contoh: Two Hands Full", $roaster)
                VStack(alignment: .leading, spacing: NBSpace.xs) {
                    NBLabel("Tingkat roast")
                    FlowLayout(spacing: NBSpace.xs) {
                        ForEach(Self.roastLevels, id: \.self) { l in
                            NBChip(title: l, selected: roastLevel == l) {
                                roastLevel = roastLevel == l ? "" : l
                                if let r = BeanRules.engineRoast(for: roastLevel).flatMap(Roast.init(rawValue:)) { roast = r }
                            }
                        }
                    }
                    Text("Resep memakai kelompok \(roast.title). Tingkat roast di atas dipakai untuk penyesuaian tambahan.")
                        .font(.nbSmall).foregroundStyle(NB.muted).fixedSize(horizontal: false, vertical: true)
                    if roastLevel.isEmpty {
                        NBSegment(options: [(value: Roast.light, title: "Light"), (value: Roast.medium, title: "Medium")], selection: $roast)
                    }
                }
                VStack(alignment: .leading, spacing: NBSpace.xs) {
                    NBLabel("Proses")
                    FlowLayout(spacing: NBSpace.xs) {
                        ForEach(BeanCatalogPicker.processes, id: \.self) { p in
                            NBChip(title: p, selected: process.lowercased() == p) { process = process.lowercased() == p ? "" : p }
                        }
                    }
                    TextField("Atau tulis sendiri, misalnya carbonic maceration", text: $process).nbField(NB.surface)
                }
                field("Negara asal", "Contoh: Ethiopia", $origin)
                field("Region (opsional)", "Contoh: Guji", $region)
                field("Varietas (opsional)", "Contoh: Heirloom", $variety)
                VStack(alignment: .leading, spacing: NBSpace.xs) {
                    NBLabel("Ketinggian dalam meter (opsional)")
                    TextField("Contoh: 1950", text: $altitude).keyboardType(.numberPad).nbField(NB.surface)
                }
                field("Sertifikasi, pisah koma (opsional)", "Organic, Fairtrade", $certifications)
                VStack(alignment: .leading, spacing: NBSpace.xs) {
                    Toggle(isOn: $hasDate) { NBLabel("Tanggal roast") }.tint(NB.green)
                    if hasDate {
                        DatePicker("", selection: $roastDate, in: ...Date(), displayedComponents: .date)
                            .labelsHidden()
                            .datePickerStyle(.compact)
                    }
                }
                field("Catatan rasa, pisah koma", "jeruk, floral, madu", $notes)
                field("Tentang bean", "Origin, proses, varietas", $about, lines: 3...5)
                field("Tip seduh", "Yang lo temukan cocok", $tip, lines: 2...4)

                HStack(spacing: NBSpace.s) {
                    Button { save() } label: { Label("Simpan", systemImage: "checkmark").frame(maxWidth: .infinity) }
                        .buttonStyle(NBButtonStyle(fill: NB.lime, radius: NBRadius.md, minHeight: 56))
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button { close(false) } label: { Label("Batal", systemImage: "xmark") }
                        .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 56))
                }
                if bean != nil {
                    if confirmDelete {
                        HStack(spacing: NBSpace.s) {
                            Button { remove() } label: { Label("Ya, hapus bean ini", systemImage: "trash.fill").frame(maxWidth: .infinity) }
                                .buttonStyle(NBButtonStyle(fill: NB.pink, radius: NBRadius.md, minHeight: 48))
                            Button { confirmDelete = false } label: { Label("Batal", systemImage: "xmark") }
                                .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 48))
                        }
                    } else {
                        Button { confirmDelete = true } label: { Label("Hapus bean", systemImage: "trash") }
                            .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 44))
                    }
                }
            }
            .nbSheetPage()
        }
        .background(NB.yellow.ignoresSafeArea())
        .nbTypeCap()
        .onAppear(perform: load)
    }

    private func field(_ title: String, _ prompt: String, _ text: Binding<String>, lines: ClosedRange<Int> = 1...1) -> some View {
        VStack(alignment: .leading, spacing: NBSpace.xs) {
            NBLabel(title)
            TextField(prompt, text: text, axis: .vertical)
                .lineLimit(lines)
                .nbField(NB.surface)
        }
    }

    private func load() {
        if let b = bean {
            name = b.name
            short = b.short
            roaster = b.roaster
            roast = b.roastKind
            if let d = b.roastDate { hasDate = true; roastDate = d }
            notes = b.notes.joined(separator: ", ")
            about = b.about
            tip = b.tip
            origin = b.origin ?? ""
            region = b.region ?? ""
            process = b.process ?? ""
            variety = b.variety ?? ""
            altitude = b.altitudeM.map(String.init) ?? ""
            roastLevel = b.roastLevel ?? ""
            certifications = (b.certifications ?? []).joined(separator: ", ")
            catalogID = b.catalogID
        } else if let e = catalogEntry {
            name = e.name
            roaster = e.roaster
            origin = e.country ?? ""
            region = e.region ?? ""
            process = e.process ?? ""
            variety = e.variety ?? ""
            altitude = e.altitudeM.map(String.init) ?? ""
            roastLevel = e.roastLevel ?? ""
            certifications = e.certifications.joined(separator: ", ")
            notes = e.tastingNotes.joined(separator: ", ")
            if let r = BeanRules.engineRoast(for: e.roastLevel).flatMap(Roast.init(rawValue:)) { roast = r }
            catalogID = e.source == .user ? nil : e.id
            catalogSource = e.source
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let noteList = notes.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let date: Date? = hasDate ? roastDate : nil
        let target: Bean
        if let b = bean {
            b.name = trimmed
            b.short = short.isEmpty ? String(trimmed.prefix(18)) : short
            b.roaster = roaster
            b.roast = roast.rawValue
            b.roastDate = date
            b.notes = noteList
            b.about = about
            b.tip = tip
            b.touch()
            target = b
        } else {
            target = Bean(name: trimmed, short: short, roaster: roaster, roast: roast.rawValue, roastDate: date,
                          notes: noteList, about: about, recipeIDs: [], tip: tip)
            context.insert(target)
        }
        let detailsBefore = [target.origin, target.region, target.process, target.variety, target.roastLevel, target.altitudeM.map(String.init)]
        func clean(_ s: String) -> String? { let t = s.trimmingCharacters(in: .whitespaces); return t.isEmpty ? nil : t }
        target.origin = clean(origin)
        target.region = clean(region)
        target.process = clean(process)
        target.variety = clean(variety)
        target.roastLevel = clean(roastLevel)
        target.altitudeM = Int(altitude.trimmingCharacters(in: .whitespaces))
        let certs = certifications.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        target.certifications = certs.isEmpty ? nil : certs
        if let catalogID { target.catalogID = catalogID }
        let detailsAfter = [target.origin, target.region, target.process, target.variety, target.roastLevel, target.altitudeM.map(String.init)]
        if bean == nil || detailsBefore != detailsAfter { target.touchDetails() }
        // Bean buatan sendiri ikut jadi entri katalog pribadi supaya bisa dicari dan tersinkron ke akun.
        if target.catalogID == nil {
            catalog.upsert(bean: target.catalogEntry(source: .user), origin: "user", in: context)
        }
        try? context.save()
        sync.scheduleSync()
        Task { await catalog.syncCustom() }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        close(true)
    }

    private func close(_ saved: Bool) {
        if let onDone { onDone(saved) } else { dismiss() }
    }

    private func remove() {
        guard let b = bean else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        if app.todayBeanID == b.id.uuidString { app.todayBeanID = nil }
        b.deletedAt = Date().roundedToMillis
        b.touch()
        if b.catalogID == nil { b.touchDetails() }
        try? context.save()
        sync.scheduleSync()
        Task { await catalog.syncCustom() }
        dismiss()
    }
}
