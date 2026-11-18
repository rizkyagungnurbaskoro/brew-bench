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
    @State private var adding = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .bottom) {
                        NBHeader(kicker: "\(beans.count) di rak", title: "Beans")
                        Button("+ Tambah") { adding = true }
                            .buttonStyle(NBButtonStyle(fill: NB.lime, radius: 14, minHeight: 48))
                    }
                    if beans.isEmpty {
                        NBCard(fill: NB.yellow) {
                            Text("Rak masih kosong").font(.nbH3).foregroundStyle(NB.ink)
                            Text("Tambah bean yang lagi lo pakai supaya saran resep dan umur roast ikut menyesuaikan.")
                                .font(.nbBody).foregroundStyle(NB.ink)
                        }
                    }
                    ForEach(beans) { bean in
                        beanCard(bean)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .nbScreen()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $editing) { bean in BeanEditView(bean: bean) }
            .sheet(isPresented: $adding) { BeanEditView(bean: nil) }
        }
    }

    private func color(_ b: Bean) -> Color {
        NB.beanColors[Int(b.id.uuid.0) % NB.beanColors.count]
    }

    private func beanCard(_ b: Bean) -> some View {
        let isToday = app.todayBeanID == b.id.uuidString
        return NBCard(fill: color(b)) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(b.name).font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundStyle(NB.ink)
                    Text([b.roaster, b.roastKind.title + " roast"].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.nbMono(12, weight: .regular)).foregroundStyle(NB.ink)
                }
                Spacer()
                if isToday { NBTag(text: "Dipakai", fill: NB.surface) }
            }
            if let note = b.ageNote {
                Text(note).font(.nbSmall).foregroundStyle(NB.ink)
            }
            if !b.notes.isEmpty {
                FlowLayout(spacing: 6) { ForEach(b.notes, id: \.self) { NBTag(text: $0, fill: NB.surface) } }
            }
            if !b.about.isEmpty { Text(b.about).font(.nbBody).foregroundStyle(NB.ink) }
            if !b.tip.isEmpty {
                Text(b.tip).font(.nbSmall).foregroundStyle(NB.ink)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nbBox(NB.surface, radius: 12, shadow: 2)
                    .padding(.trailing, 2)
            }
            let valid = b.recipeIDs.filter { engineStore.engine.recipe($0) != nil }
            if !valid.isEmpty {
                NBLabel("Resep yang cocok")
                FlowLayout(spacing: 6) {
                    ForEach(valid, id: \.self) { id in
                        if let r = engineStore.engine.recipe(id) {
                            NBChip(title: r.name, fill: NB.surface) { router.openRecipe(id) }
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                Button(isToday ? "Lepas" : "Pakai hari ini") { selectBean(b, app: app) }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, radius: 12, minHeight: 44))
                Button("Edit") { editing = b }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, radius: 12, minHeight: 44))
            }
        }
    }
}

@MainActor
struct BeanEditView: View {
    let bean: Bean?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var sync: SyncService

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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(bean == nil ? "Bean baru" : "Edit bean").font(.nbTitle).foregroundStyle(NB.ink)
                field("Nama", "Contoh: Tropi Frutty", $name)
                field("Nama pendek (opsional)", "Tampil di chip", $short)
                field("Roaster", "Contoh: Two Hands Full", $roaster)
                VStack(alignment: .leading, spacing: 8) {
                    NBLabel("Roast")
                    NBSegment(options: [(value: Roast.light, title: "Light"), (value: Roast.medium, title: "Medium")], selection: $roast)
                }
                VStack(alignment: .leading, spacing: 8) {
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

                HStack(spacing: 12) {
                    Button { save() } label: { Text("Simpan").frame(maxWidth: .infinity) }
                        .buttonStyle(NBButtonStyle(fill: NB.lime, radius: 16, minHeight: 56))
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Batal") { dismiss() }
                        .buttonStyle(NBButtonStyle(fill: NB.surface, radius: 16, minHeight: 56))
                }
                if bean != nil {
                    if confirmDelete {
                        HStack(spacing: 12) {
                            Button { remove() } label: { Text("Ya, hapus bean ini").frame(maxWidth: .infinity) }
                                .buttonStyle(NBButtonStyle(fill: NB.pink, radius: 14, minHeight: 48))
                            Button("Batal") { confirmDelete = false }
                                .buttonStyle(NBButtonStyle(fill: NB.surface, radius: 14, minHeight: 48))
                        }
                    } else {
                        Button("Hapus bean") { confirmDelete = true }
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(NB.ink)
                    }
                }
            }
            .padding(20)
        }
        .background(NB.yellow.ignoresSafeArea())
        .onAppear(perform: load)
    }

    private func field(_ title: String, _ prompt: String, _ text: Binding<String>, lines: ClosedRange<Int> = 1...1) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            NBLabel(title)
            TextField(prompt, text: text, axis: .vertical)
                .lineLimit(lines)
                .padding(12)
                .nbBox(NB.surface, radius: 12, shadow: 2)
                .padding(.trailing, 2)
        }
    }

    private func load() {
        guard let b = bean else { return }
        name = b.name
        short = b.short
        roaster = b.roaster
        roast = b.roastKind
        if let d = b.roastDate { hasDate = true; roastDate = d }
        notes = b.notes.joined(separator: ", ")
        about = b.about
        tip = b.tip
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let noteList = notes.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let date: Date? = hasDate ? roastDate : nil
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
        } else {
            let b = Bean(name: trimmed, short: short, roaster: roaster, roast: roast.rawValue, roastDate: date,
                         notes: noteList, about: about, recipeIDs: [], tip: tip)
            context.insert(b)
        }
        try? context.save()
        sync.scheduleSync()
        dismiss()
    }

    private func remove() {
        guard let b = bean else { return }
        if app.todayBeanID == b.id.uuidString { app.todayBeanID = nil }
        b.deletedAt = Date().roundedToMillis
        b.touch()
        try? context.save()
        sync.scheduleSync()
        dismiss()
    }
}
