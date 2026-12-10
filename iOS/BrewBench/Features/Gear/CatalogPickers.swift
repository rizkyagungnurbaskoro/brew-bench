import SwiftUI
import SwiftData
import BrewShared

// MARK: - Komponen bersama

/// Badge asal data: Verified, Community, atau Custom.
struct NBSourceBadge: View {
    let source: CatalogSource

    var body: some View {
        switch source {
        case .verified: NBTag(text: "Verified", fill: NB.green, systemImage: "checkmark.seal.fill")
        case .community: NBTag(text: "Community", fill: NB.blue, systemImage: "person.2.fill")
        case .user: NBTag(text: "Custom", fill: NB.yellow, systemImage: "person.fill")
        }
    }
}

struct NBSearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: NBSpace.xs) {
            Image(systemName: "magnifyingglass").font(.nbStrong).foregroundStyle(NB.ink)
            TextField(prompt, text: $text)
                .font(.nbBody)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(NB.muted) }
                    .buttonStyle(.plain)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("Hapus pencarian")
            }
        }
        .nbInset(NB.surface)
    }
}

/// Pita status saat server tidak bisa dihubungi.
struct NBOfflineBanner: View {
    let message: String
    var body: some View {
        Label(message, systemImage: "wifi.slash")
            .font(.nbSmall).foregroundStyle(NB.ink)
            .nbInset(NB.surface2)
    }
}

/// Atribusi wajib untuk data pihak ketiga (misalnya coffeeDB).
struct NBAttribution: View {
    let lines: [String]
    var body: some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: NBSpace.xxs) {
                ForEach(lines, id: \.self) { line in
                    if line.lowercased().contains("coffeedb") {
                        Link(destination: URL(string: "https://www.coffeedb.pro")!) {
                            Label(line, systemImage: "info.circle").font(.nbSmall).foregroundStyle(NB.ink)
                        }
                    } else {
                        Label(line, systemImage: "info.circle").font(.nbSmall).foregroundStyle(NB.ink)
                    }
                }
            }
        }
    }
}

extension GearCatalogEntryDTO {
    /// Ringkasan spesifikasi satu baris. Yang tidak diketahui tidak ditampilkan.
    var specSummary: String {
        var parts: [String] = []
        if let g = grinder {
            switch g.adjustment {
            case .clicks: parts.append("klik")
            case .numbered: parts.append("bernomor")
            case .stepless: parts.append("stepless")
            case .none: break
            }
            if let s = g.stepsPerRotation { parts.append("\(s)/putaran") }
            if let t = g.totalSteps { parts.append("\(t) langkah") }
            if let um = g.micronsPerStep { parts.append("\(um.formatted()) µm/langkah") }
            if g.canEspresso == false { parts.append("bukan untuk espresso") }
        }
        if let d = dripper {
            if let c = d.cups { parts.append(c) }
            if let ml = d.capacityML { parts.append("\(ml) mL") }
        }
        if let s = scale {
            if let r = s.resolutionG { parts.append("\(r.formatted()) g") }
            if s.hasTimer == true { parts.append("timer") }
            if s.bluetooth == true { parts.append("Bluetooth") }
        }
        if let k = kettle {
            if k.gooseneck == true { parts.append("leher angsa") }
            parts.append(k.tempControl == true ? "atur suhu" : "tanpa atur suhu")
        }
        if let m = machine {
            if let p = m.portafilterMM { parts.append("\(p) mm") }
            if let b = m.basketG { parts.append("basket \(b) g") }
            if let bar = m.pressureBar { parts.append("\(bar.formatted()) bar") }
        }
        return parts.isEmpty ? "Spesifikasi belum diketahui" : parts.joined(separator: " · ")
    }
}

// MARK: - Picker alat

/// Pilih alat dari katalog (bisa dicari) atau tambah sendiri.
@MainActor
struct GearCatalogPicker: View {
    let kind: CatalogKind
    var onPicked: () -> Void

    @Environment(\.modelContext) private var context
    @EnvironmentObject private var catalog: CatalogService
    @EnvironmentObject private var gearStore: GearStore
    @State private var query = ""
    @State private var addCustom = false

    var body: some View {
        let results = catalog.gear(kind: kind, query: query)
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.m) {
                HStack(spacing: NBSpace.s) {
                    NBArtBadge(kind: kind.art, fill: NB.surface, size: 48)
                    Text("Tambah \(kind.title.lowercased())").font(.nbTitle).foregroundStyle(NB.ink)
                }
                NBSearchField(prompt: "Cari merek atau model", text: $query)
                if catalog.isOffline {
                    NBOfflineBanner(message: "Offline. Memakai katalog bawaan dan cache terakhir.")
                }
                if results.isEmpty {
                    NBEmptyState(art: kind.art, title: "Tidak ketemu",
                                 message: query.isEmpty ? "Katalog untuk jenis ini masih kosong." : "Tidak ada \(kind.title.lowercased()) yang cocok dengan \"\(query)\".") {
                        addCustomButton
                    }
                } else {
                    ForEach(results) { e in
                        Button { pick(e) } label: { row(e) }
                            .buttonStyle(.nbPress)
                    }
                    addCustomButton.padding(.top, NBSpace.xs)
                }
            }
            .nbSheetPage()
        }
        .refreshable { await catalog.refresh() }
        .background(NB.bg.ignoresSafeArea())
        .nbTypeCap()
        .sheet(isPresented: $addCustom) {
            CustomGearForm(kind: kind) { addCustom = false; onPicked() }
        }
    }

    private var addCustomButton: some View {
        Button { addCustom = true } label: { Label("Tidak ada? Tambah sendiri", systemImage: "plus") }
            .buttonStyle(NBButtonStyle(fill: NB.yellow))
    }

    private func row(_ e: GearCatalogEntryDTO) -> some View {
        HStack(alignment: .top, spacing: NBSpace.s) {
            NBArtBadge(kind: e.kind.art, fill: NB.surface2, size: 44)
            VStack(alignment: .leading, spacing: NBSpace.xxs) {
                Text(e.displayName).font(.nbH3).foregroundStyle(NB.ink)
                Text(e.specSummary).font(.nbSmall).foregroundStyle(NB.muted)
                NBSourceBadge(source: e.source).padding(.top, NBSpace.xxs)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "plus.circle.fill").font(.nbH2).foregroundStyle(NB.ink)
        }
        .nbInset(NB.surface)
    }

    private func pick(_ e: GearCatalogEntryDTO) {
        GearShelf.add(e, isCustom: e.source == .user, context: context, store: gearStore)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onPicked()
    }
}

// MARK: - Picker bean

/// Cari bean di katalog (cache lokal + server), filter asal, proses, dan roast, atau tambah sendiri.
@MainActor
struct BeanCatalogPicker: View {
    var onDone: () -> Void

    @EnvironmentObject private var catalog: CatalogService
    @State private var query = ""
    @State private var origin = ""
    @State private var process = ""
    @State private var roast = ""
    @State private var results: [BeanCatalogEntryDTO] = []
    @State private var attributions: [String] = []
    @State private var searching = false
    @State private var editing: BeanDraftSeed?

    static let processes = ["washed", "natural", "honey", "anaerobic", "wet-hulled"]
    static let roasts = ["light", "medium-light", "medium", "medium-dark", "dark"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.m) {
                HStack(spacing: NBSpace.s) {
                    NBArtBadge(kind: .bean, fill: NB.surface, size: 48)
                    Text("Tambah bean").font(.nbTitle).foregroundStyle(NB.ink)
                }
                NBSearchField(prompt: "Nama bean atau roaster", text: $query)
                TextField("Asal: negara atau region", text: $origin).nbField(NB.surface)
                filterRow("Proses", options: Self.processes, selection: $process)
                filterRow("Roast", options: Self.roasts, selection: $roast)
                if catalog.isOffline {
                    NBOfflineBanner(message: "Offline. Hanya bean yang sudah tersimpan di HP ini yang bisa dicari.")
                }
                Button { editing = BeanDraftSeed(entry: nil) } label: { Label("Tambah bean sendiri", systemImage: "plus") }
                    .buttonStyle(NBButtonStyle(fill: NB.lime))
                if results.isEmpty && !searching {
                    NBEmptyState(art: .bean, title: "Belum ada hasil",
                                 message: "Katalog bean bawaan sengaja kosong; bean dari sumber luar hanya muncul kalau server mengaktifkannya. Bean yang lo tambah sendiri bisa dicari di sini.")
                }
                ForEach(results) { b in
                    Button { editing = BeanDraftSeed(entry: b) } label: { row(b) }
                        .buttonStyle(.nbPress)
                }
                NBAttribution(lines: attributions)
            }
            .nbSheetPage()
        }
        .refreshable { await search() }
        .background(NB.bg.ignoresSafeArea())
        .nbTypeCap()
        .task(id: [query, origin, process, roast]) {
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled { return }
            await search()
        }
        .sheet(item: $editing) { seed in
            BeanEditView(bean: nil, catalogEntry: seed.entry) { saved in
                editing = nil
                if saved { onDone() }
            }
        }
    }

    private func search() async {
        searching = true
        let r = await catalog.searchBeans(query: query, origin: origin, process: process, roast: roast)
        results = r.items
        attributions = r.attributions
        searching = false
    }

    private func filterRow(_ title: String, options: [String], selection: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: NBSpace.xs) {
            NBLabel(title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: NBSpace.xs) {
                    ForEach(options, id: \.self) { o in
                        NBChip(title: o, selected: selection.wrappedValue == o) {
                            selection.wrappedValue = selection.wrappedValue == o ? "" : o
                        }
                    }
                }
                .padding(.vertical, NBSpace.xxs)
            }
        }
    }

    private func row(_ b: BeanCatalogEntryDTO) -> some View {
        HStack(alignment: .top, spacing: NBSpace.s) {
            NBArtBadge(kind: .bean, fill: NB.surface2, size: 44)
            VStack(alignment: .leading, spacing: NBSpace.xxs) {
                Text(b.name).font(.nbH3).foregroundStyle(NB.ink)
                Text([b.roaster, b.country, b.process, b.roastLevel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.nbSmall).foregroundStyle(NB.muted)
                NBSourceBadge(source: b.source).padding(.top, NBSpace.xxs)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.nbStrong).foregroundStyle(NB.ink)
        }
        .nbInset(NB.surface)
    }
}

/// Pembungkus supaya sheet bisa dibuka untuk "bean baru" (tanpa entri) maupun dari entri katalog.
struct BeanDraftSeed: Identifiable {
    let id = UUID()
    let entry: BeanCatalogEntryDTO?
}
