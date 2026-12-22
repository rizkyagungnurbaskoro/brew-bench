import SwiftUI
import SwiftData
import BrewShared

/// Rak alat: semua alat pengguna per jenis, dengan satu alat default per jenis.
@MainActor
struct GearShelfView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var gearStore: GearStore
    @EnvironmentObject private var catalog: CatalogService
    @Query(filter: #Predicate<GearItem> { $0.deletedAt == nil }, sort: \GearItem.createdAt) private var items: [GearItem]
    @State private var adding: CatalogKind?
    @State private var detail: GearItem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.section) {
                HStack(alignment: .top) {
                    NBHeader(kicker: "\(items.count) alat", title: "Rak alat")
                    Button { dismiss() } label: { Label("Tutup", systemImage: "xmark") }.buttonStyle(.nb)
                }
                Label("Rak alat tersimpan di HP ini saja dan belum ikut sinkron. Alat yang lo buat sendiri ikut tersimpan di akun.",
                      systemImage: "iphone")
                    .font(.nbSmall).foregroundStyle(NB.ink)
                    .nbInset(NB.yellow)
                if catalog.isOffline {
                    NBOfflineBanner(message: "Offline. Katalog memakai data bawaan app.")
                }
                if items.isEmpty {
                    NBEmptyState(art: .grinder, title: "Rak alat kosong",
                                 message: "Mulai dari grinder. Dari situ app bisa menerjemahkan setelan giling ke angka di grinder lo.") {
                        Button { adding = .grinder } label: { Label("Tambah grinder", systemImage: "plus") }
                            .buttonStyle(NBButtonStyle(fill: NB.lime))
                    }
                }
                ForEach(CatalogKind.gearKinds, id: \.self) { kind in
                    section(kind)
                }
            }
            .nbSheetPage()
        }
        .refreshable { await catalog.refresh() }
        .background(NB.bg.ignoresSafeArea())
        .nbTypeCap()
        .sheet(item: $adding) { kind in GearCatalogPicker(kind: kind) { adding = nil } }
        .sheet(item: $detail) { item in GearItemDetailView(item: item) }
        .task {
            guard ScreenshotRoute.screen != nil else { return }
            try? await Task.sleep(nanoseconds: 600_000_000)
            if ScreenshotRoute.is(.gearpicker) { adding = .grinder }
            if ScreenshotRoute.is(.geardetail) { detail = items.first { $0.kindValue == .grinder } }
        }
    }

    private func section(_ kind: CatalogKind) -> some View {
        let list = items.filter { $0.kindValue == kind }
        return VStack(alignment: .leading, spacing: NBSpace.s) {
            NBSectionHeader(title: kind.title, systemName: icon(kind), fill: fill(kind)) {
                Button { adding = kind } label: { Label("Tambah", systemImage: "plus") }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.pill, minHeight: 40, hPadding: NBSpace.s))
            }
            if list.isEmpty {
                Text(kind == .machine ? "Belum ada mesin. Bagian espresso tetap bisa dipakai untuk belajar." : "Belum ada \(kind.title.lowercased()).")
                    .font(.nbSmall).foregroundStyle(NB.muted)
            }
            ForEach(list) { item in
                Button { detail = item } label: { row(item) }
                    .buttonStyle(.nbPress)
            }
        }
    }

    private func row(_ item: GearItem) -> some View {
        HStack(alignment: .top, spacing: NBSpace.s) {
            NBArtBadge(kind: item.kindValue.art, fill: item.isDefault ? NB.lime : NB.surface2, size: 44)
            VStack(alignment: .leading, spacing: NBSpace.xxs) {
                Text(item.displayName).font(.nbH3).foregroundStyle(NB.ink)
                Text(item.entry?.specSummary ?? "").font(.nbSmall).foregroundStyle(NB.muted)
                FlowLayout(spacing: NBSpace.xs) {
                    if item.isDefault { NBTag(text: "Default", fill: NB.lime, systemImage: "star.fill") }
                    NBSourceBadge(source: item.isCustom ? .user : (item.entry?.source ?? .verified))
                }
                .padding(.top, NBSpace.xxs)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.nbStrong).foregroundStyle(NB.ink)
        }
        .nbInset(NB.surface)
    }

    private func icon(_ k: CatalogKind) -> String {
        switch k {
        case .grinder: return "gearshape.2.fill"
        case .dripper: return "drop.fill"
        case .switchDripper: return "arrow.left.arrow.right"
        case .scale: return "scalemass.fill"
        case .kettle: return "flame.fill"
        case .machine: return "cup.and.saucer.fill"
        case .bean: return "leaf.fill"
        }
    }

    private func fill(_ k: CatalogKind) -> Color {
        switch k {
        case .dripper: return BrewMethod.v60.color
        case .switchDripper: return BrewMethod.switchDripper.color
        case .machine: return BrewMethod.espresso.color
        default: return NB.yellow
        }
    }
}

extension CatalogKind: Identifiable {
    public var id: String { rawValue }
}

/// Detail satu alat: spesifikasi, sumber, kalibrasi grinder, default, dan hapus.
@MainActor
struct GearItemDetailView: View {
    let item: GearItem

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var gearStore: GearStore
    @State private var confirmDelete = false

    var body: some View {
        let entry = item.entry
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.section) {
                HStack(spacing: NBSpace.m) {
                    NBArtBadge(kind: item.kindValue.art, fill: NB.surface, size: 64)
                    VStack(alignment: .leading, spacing: NBSpace.xxs) {
                        NBLabel(item.kindValue.title)
                        Text(item.displayName).font(.nbTitle).foregroundStyle(NB.ink)
                    }
                }
                NBCard {
                    NBSectionHeader(title: "Spesifikasi", systemName: "list.bullet.rectangle", fill: NB.yellow, compact: true)
                    Text(entry?.specSummary ?? "Spesifikasi belum diketahui").font(.nbBody).foregroundStyle(NB.ink)
                    HStack(spacing: NBSpace.xs) {
                        NBSourceBadge(source: item.isCustom ? .user : (entry?.source ?? .verified))
                        if let d = entry?.lastUpdated {
                            Text("Diperbarui \(d.formatted(date: .abbreviated, time: .omitted))").font(.nbSmall).foregroundStyle(NB.muted)
                        }
                    }
                    if let notes = entry?.notes, !notes.isEmpty {
                        Text(notes).font(.nbSmall).foregroundStyle(NB.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    if let s = entry?.sourceURL, let url = URL(string: s) {
                        Link(destination: url) { Label("Sumber data", systemImage: "link") }
                            .font(.nbStrong).foregroundStyle(NB.ink)
                    }
                }
                if item.kindValue == .grinder && item.isDefault { calibrationCard }
                if item.isDefault {
                    Label("Dipakai sebagai \(item.kindValue.title.lowercased()) default untuk resep dan brew baru.", systemImage: "star.fill")
                        .font(.nbSmall).foregroundStyle(NB.ink).nbInset(NB.lime)
                } else {
                    Button { GearShelf.setDefault(item, context: context, store: gearStore); dismiss() } label: {
                        Label("Jadikan default", systemImage: "star")
                    }
                    .buttonStyle(NBButtonStyle(fill: NB.lime))
                }
                if confirmDelete {
                    HStack(spacing: NBSpace.s) {
                        Button { remove() } label: { Label("Ya, hapus", systemImage: "trash.fill") }
                            .buttonStyle(NBButtonStyle(fill: NB.pink))
                        Button { confirmDelete = false } label: { Label("Batal", systemImage: "xmark") }
                            .buttonStyle(.nb)
                    }
                } else {
                    Button { confirmDelete = true } label: { Label("Hapus dari rak", systemImage: "trash") }
                        .buttonStyle(.nb)
                }
            }
            .nbSheetPage()
        }
        .background(NB.bg.ignoresSafeArea())
        .nbTypeCap()
    }

    /// Kalibrasi dua titik untuk grinder default (opsional).
    private var calibrationCard: some View {
        NBCard(fill: NB.surface2) {
            NBSectionHeader(title: "Kalibrasi", systemName: "tuningfork", fill: NB.orange, compact: true)
            Text("Opsional. Kalau setelan dari app terasa meleset, isi setelan di grinder lo yang terasa setara dengan angka R3 di bawah. Angka sama berarti tanpa kalibrasi.")
                .font(.nbSmall).foregroundStyle(NB.muted).fixedSize(horizontal: false, vertical: true)
            NBStepperRow(title: "V60: R3 \(gearStore.gear.grinder.filterAnchor.engine) klik, di grinder lo",
                         value: $gearStore.gear.grinder.filterAnchor.mine, range: 0...300)
            NBStepperRow(title: "Espresso: R3 \(gearStore.gear.grinder.espressoAnchor.engine) klik, di grinder lo",
                         value: $gearStore.gear.grinder.espressoAnchor.mine, range: 0...300)
        }
    }

    private func remove() {
        GearShelf.remove(item, context: context, store: gearStore)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        dismiss()
    }
}

/// Form alat buatan sendiri. Field yang tidak diisi tetap kosong (nil), bukan ditebak.
@MainActor
struct CustomGearForm: View {
    let kind: CatalogKind
    var onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var gearStore: GearStore
    @EnvironmentObject private var catalog: CatalogService
    @EnvironmentObject private var sync: SyncService

    @State private var brand = ""
    @State private var model = ""
    @State private var adjustment: GrinderAdjustment = .clicks
    @State private var knowsSteps = false
    @State private var steps = 60
    @State private var micronsText = ""
    @State private var canEspresso = true
    @State private var size = "02"
    @State private var material = "plastic"
    @State private var resolution = 0.1
    @State private var hasTimer = true
    @State private var bluetooth = false
    @State private var tempControl = true
    @State private var gooseneck = true
    @State private var portafilter = 58
    @State private var basket = 18

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.section) {
                HStack(spacing: NBSpace.m) {
                    NBArtBadge(kind: kind.art, fill: NB.surface, size: 56)
                    Text("\(kind.title) sendiri").font(.nbTitle).foregroundStyle(NB.ink)
                }
                NBCard {
                    NBLabel("Merek")
                    TextField("Contoh: Kingrinder", text: $brand).nbField()
                    NBLabel("Model")
                    TextField("Contoh: K6", text: $model).nbField()
                }
                NBCard { fields }
                Label("Disimpan sebagai Custom. Kalau login, ikut tersimpan di akun lo saja.", systemImage: "person.fill")
                    .font(.nbSmall).foregroundStyle(NB.ink).nbInset(NB.yellow)
                HStack(spacing: NBSpace.s) {
                    Button { save() } label: { Label("Simpan", systemImage: "checkmark").frame(maxWidth: .infinity) }
                        .buttonStyle(NBButtonStyle(fill: NB.lime, minHeight: 56))
                        .disabled(model.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button { dismiss() } label: { Label("Batal", systemImage: "xmark") }
                        .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 56))
                }
            }
            .nbSheetPage()
        }
        .background(NB.bg.ignoresSafeArea())
        .nbTypeCap()
    }

    @ViewBuilder
    private var fields: some View {
        switch kind {
        case .grinder:
            NBLabel("Cara setel")
            NBSegment(options: [(value: GrinderAdjustment.clicks, title: "Klik"), (value: .numbered, title: "Bernomor"),
                                (value: .stepless, title: "Stepless")], selection: $adjustment)
            if adjustment != .stepless {
                NBToggleRow(title: "Gue tahu jumlah langkah per putaran", isOn: $knowsSteps)
                if knowsSteps { NBStepperRow(title: "Langkah per putaran", value: $steps, range: 4...200) }
            }
            NBLabel("Mikron per langkah (kalau tahu)")
            TextField("Contoh: 16", text: $micronsText).keyboardType(.decimalPad).nbField()
            NBToggleRow(title: "Bisa untuk espresso", isOn: $canEspresso)
        case .dripper, .switchDripper:
            NBLabel("Ukuran")
            NBSegment(options: (kind == .dripper ? ["01", "02", "03"] : ["02", "03"]).map { (value: $0, title: $0) }, selection: $size)
            NBLabel("Bahan")
            NBSegment(options: DripperMaterial.allCases.map { (value: $0.rawValue, title: $0.title) }, selection: $material)
        case .scale:
            NBLabel("Ketelitian")
            NBSegment(options: [(value: 0.1, title: "0,1 g"), (value: 0.01, title: "0,01 g"), (value: 1.0, title: "1 g")], selection: $resolution)
            NBToggleRow(title: "Ada timer", isOn: $hasTimer)
            NBToggleRow(title: "Bluetooth", isOn: $bluetooth)
        case .kettle:
            NBToggleRow(title: "Leher angsa", isOn: $gooseneck)
            NBToggleRow(title: "Bisa atur suhu", isOn: $tempControl)
        case .machine:
            NBStepperRow(title: "Diameter portafilter (mm)", value: $portafilter, range: 40...60)
            NBStepperRow(title: "Ukuran basket (g)", value: $basket, range: 7...25)
        case .bean:
            EmptyView()
        }
    }

    private func save() {
        let now = Date().roundedToMillis
        var e = GearCatalogEntryDTO(id: "custom", kind: kind, brand: brand.trimmingCharacters(in: .whitespaces),
                                    model: model.trimmingCharacters(in: .whitespaces), source: .user, lastUpdated: now)
        switch kind {
        case .grinder:
            let um = Double(micronsText.replacingOccurrences(of: ",", with: "."))
            e.grinder = GrinderSpec(adjustment: adjustment, stepsPerRotation: knowsSteps && adjustment != .stepless ? steps : nil,
                                    micronsPerStep: um.flatMap { $0 > 0 ? $0 : nil }, canEspresso: canEspresso)
        case .dripper, .switchDripper: e.dripper = DripperSpec(size: size, material: material)
        case .scale: e.scale = ScaleSpec(resolutionG: resolution, hasTimer: hasTimer, bluetooth: bluetooth)
        case .kettle: e.kettle = KettleSpec(tempControl: tempControl, gooseneck: gooseneck)
        case .machine: e.machine = MachineSpec(portafilterMM: portafilter, basketG: basket)
        case .bean: break
        }
        let item = GearShelf.add(e, isCustom: true, context: context, store: gearStore)
        var cached = e
        cached.id = "custom.\(item.id.uuidString.lowercased())"
        catalog.upsert(gear: cached, origin: "user", in: context)
        try? context.save()
        Task { await catalog.syncCustom() }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onSaved()
    }
}
