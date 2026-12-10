import SwiftUI
import SwiftData

/// The BeanLog shelf: synced coffees and their physical bags. Stock shown as "Stok
/// tersinkron" is always the server ledger balance; local, unconfirmed brews appear apart as
/// an estimate. A bag registered here and not yet confirmed shows no stock claim.
@MainActor
struct ConnectedShelfView: View {
    @EnvironmentObject private var beanlog: BeanLogConnection
    @State private var registering = false
    /// Coffee id and name only: a re-bootstrap may replace the model object meanwhile.
    @State private var addingBagTo: AddBagTarget?
    @State private var showArchived = false
    @State private var error: String?

    private var coffees: [BLCoffee] { beanlog.fetch(FetchDescriptor<BLCoffee>(sortBy: [SortDescriptor(\.name)])) }
    private var bags: [BLBag] { beanlog.fetch() }
    private var roasters: [BLRoaster] { beanlog.fetch() }
    private var localBrews: [BLLocalBrew] { beanlog.fetch() }

    var body: some View {
        let _ = beanlog.revision
        let sel = beanlog.selection()
        let active = coffees.filter { $0.archivedAt == nil }
        let archived = coffees.filter { $0.archivedAt != nil }
        VStack(alignment: .leading, spacing: NBSpace.section) {
            HStack(alignment: .bottom, spacing: NBSpace.s) {
                NBHeader(kicker: L10n.BeanLog.shelfKicker, title: "Beans")
                Button { registering = true } label: { Label(L10n.BeanLog.registerCoffee, systemImage: "plus") }
                    .buttonStyle(NBButtonStyle(fill: NB.lime, radius: NBRadius.md, minHeight: 44))
                    .accessibilityIdentifier("shelf.register")
            }
            BeanLogSyncStatus()
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.nbSmall).foregroundStyle(NB.ink).nbInset(NB.pink)
            }
            if active.isEmpty {
                NBEmptyState(art: .bean, title: L10n.BeanLog.shelfEmpty, message: L10n.BeanLog.shelfEmptyHint)
            }
            ForEach(active) { c in coffeeCard(c, selectedBag: sel.coffee?.id == c.id ? sel.bag?.id : nil) }
            if !archived.isEmpty {
                Button { withAnimation { showArchived.toggle() } } label: {
                    Label("\(L10n.BeanLog.archived) (\(archived.count))", systemImage: showArchived ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(NBButtonStyle(fill: NB.surface))
                if showArchived { ForEach(archived) { c in coffeeCard(c, selectedBag: nil) } }
            }
        }
        .sheet(isPresented: $registering) { RegisterCoffeeView(roasters: roasters.filter { $0.archivedAt == nil }) }
        .sheet(item: $addingBagTo) { t in AddBagView(coffeeID: t.id, coffeeName: t.name) }
    }

    private func coffeeCard(_ c: BLCoffee, selectedBag: String?) -> some View {
        let roaster = roasters.first { $0.id == c.roasterID }?.name
        let coffeeBags = bags.filter { $0.coffeeID == c.id }.sorted { ($0.roastDate ?? "") > ($1.roastDate ?? "") }
        let usable = coffeeBags.filter { $0.status == "active" }
        let gone = coffeeBags.filter { $0.status != "active" }
        return NBCard(fill: c.archivedAt == nil ? NB.green : NB.surface2) {
            HStack(alignment: .top, spacing: NBSpace.s) {
                NBArtBadge(kind: .bean, fill: NB.surface, size: 44)
                VStack(alignment: .leading, spacing: NBSpace.xxs) {
                    Text(c.name).font(.nbH2).foregroundStyle(NB.ink)
                    let meta = [roaster, c.process, c.roastLevel.map { "\($0) roast" }].compactMap { $0 }.filter { !$0.isEmpty }
                    if !meta.isEmpty { Text(meta.joined(separator: " · ")).font(.nbSmall).foregroundStyle(NB.ink) }
                    if c.isPendingLocal { NBTag(text: L10n.BeanLog.pendingRegistration, fill: NB.yellow, systemImage: "clock") }
                    if c.archivedAt != nil { NBTag(text: L10n.BeanLog.archived, fill: NB.surface) }
                }
            }
            if !c.tastingNotes.isEmpty {
                FlowLayout(spacing: NBSpace.xxs) { ForEach(c.tastingNotes, id: \.self) { NBTag(text: $0) } }
            }
            if let notes = c.personalNotes, !notes.isEmpty { Text(notes).font(.nbSmall).foregroundStyle(NB.ink) }
            ForEach(usable) { b in bagRow(b, coffee: c, selected: b.id == selectedBag) }
            if !gone.isEmpty {
                Text("\(gone.count) bag \(L10n.BeanLog.unavailable.lowercased())").font(.nbSmall).foregroundStyle(NB.muted)
            }
            if c.archivedAt == nil {
                Button { addingBagTo = AddBagTarget(id: c.id, name: c.name) } label: { Label(L10n.BeanLog.addBag, systemImage: "bag.badge.plus") }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 44))
                    .accessibilityIdentifier("shelf.addBag")
            }
        }
    }

    private func bagRow(_ b: BLBag, coffee: BLCoffee, selected: Bool) -> some View {
        let v = BLStock.view(for: b, localBrews: localBrews)
        return VStack(alignment: .leading, spacing: NBSpace.xxs) {
            HStack {
                Image(systemName: "bag.fill")
                Text(BeanLogConnection.bagLabel(b)).font(.nbStrong)
                Spacer()
                if selected { NBTag(text: L10n.BeanLog.inUse, fill: NB.lime, systemImage: "checkmark") }
            }
            .foregroundStyle(NB.ink)
            if b.isPendingLocal {
                Text(L10n.BeanLog.pendingRegistration).font(.nbSmall).foregroundStyle(NB.ink)
            } else {
                HStack(spacing: NBSpace.xs) {
                    Text(L10n.BeanLog.syncedStock).font(.nbSmall).foregroundStyle(NB.muted)
                    Text(BLStock.grams(v.confirmedMg)).font(.nbMonoValue).foregroundStyle(NB.ink)
                        .accessibilityIdentifier("bag.stock")
                }
                if v.pendingBrews > 0 && v.confirmed {
                    Text("−\(BLStock.grams(v.pendingMg)) \(L10n.BeanLog.pendingUse) · \(L10n.BeanLog.estimate) \(BLStock.grams(max(0, v.estimateMg)))")
                        .font(.nbSmall).foregroundStyle(NB.ink)
                        .accessibilityIdentifier("bag.pending")
                    Text(L10n.BeanLog.estimateNote).font(.nbSmall).foregroundStyle(NB.muted)
                }
                if v.mightNotCover { Label(L10n.BeanLog.notEnough, systemImage: "exclamationmark.triangle.fill").font(.nbSmall) }
            }
            if let rest = restText(b, coffee) { Text(rest).font(.nbSmall).foregroundStyle(NB.muted) }
            Button {
                do {
                    try beanlog.workspace?.writer.select(coffeeID: selected ? nil : coffee.id, bagID: selected ? nil : b.id)
                    error = nil
                    beanlog.refreshCounts()
                } catch { self.error = L10n.BeanLog.saveFailed }
            } label: { Text(selected ? L10n.BeanLog.release : L10n.BeanLog.useBag) }
                .buttonStyle(NBButtonStyle(fill: selected ? NB.surface : NB.yellow, minHeight: 44))
                .accessibilityIdentifier(selected ? "bag.release.\(coffee.name)" : "bag.use.\(coffee.name)")
        }
        .nbInset(NB.surface)
    }

    private func restText(_ b: BLBag, _ c: BLCoffee) -> String? {
        guard let d = DateOnly.date(b.roastDate) else { return nil }
        let days = Calendar.current.dateComponents([.day], from: d, to: Date()).day ?? 0
        let rest = b.restDays ?? c.defaultRestDays
        return "\(L10n.BeanLog.roastedOn) \(b.roastDate ?? "") · \(days) hari" + (rest.map { " · \($0) \(L10n.BeanLog.restDays)" } ?? "")
    }
}

/// Register a coffee (with an optional first bag). Saved with its operation in one step;
/// shown as waiting for server confirmation until the server answers.
@MainActor
struct RegisterCoffeeView: View {
    let roasters: [BLRoaster]
    @EnvironmentObject private var beanlog: BeanLogConnection
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var roasterID: String?
    @State private var newRoaster = ""
    @State private var notes = ""
    @State private var withBag = true
    @State private var weightG = 250
    @State private var roastDate = Date()
    @State private var hasRoastDate = true
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.section) {
                HStack {
                    Text(L10n.BeanLog.registerCoffee).font(.nbH2).foregroundStyle(NB.ink)
                    Spacer()
                    Button { dismiss() } label: { Label(L10n.BeanLog.cancel, systemImage: "xmark") }.buttonStyle(.nb)
                }
                NBCard {
                    NBLabel("Nama kopi")
                    TextField("Kopi", text: $name).nbField().accessibilityIdentifier("register.name")
                    NBLabel("Roaster")
                    Menu {
                        ForEach(roasters) { r in Button(r.name) { roasterID = r.id; newRoaster = "" } }
                        Button("Roaster baru") { roasterID = nil }
                    } label: {
                        Text(roasters.first { $0.id == roasterID }?.name ?? "Roaster baru / tidak ada").font(.nbStrong)
                            .foregroundStyle(NB.ink).frame(maxWidth: .infinity, alignment: .leading).nbField()
                    }
                    if roasterID == nil {
                        // Exact text: BeanLog may suggest a similar existing roaster, never merges it.
                        TextField("Nama roaster (opsional)", text: $newRoaster).nbField()
                    }
                    NBLabel("Catatan rasa (pisahkan dengan koma)")
                    TextField("jeruk, teh", text: $notes).nbField()
                }
                NBCard {
                    Toggle(isOn: $withBag) { Text("Dengan bag pertama").font(.nbStrong) }.tint(NB.green)
                    if withBag {
                        Stepper("Berat \(weightG) g", value: $weightG, in: 50...5000, step: 50).font(.nbStrong)
                        Toggle(isOn: $hasRoastDate) { Text("Tanggal roast diketahui").font(.nbSmall) }.tint(NB.green)
                        if hasRoastDate { DatePicker("Roast", selection: $roastDate, in: ...Date(), displayedComponents: .date) }
                    }
                }
                if let error { Text(error).font(.nbSmall).nbInset(NB.pink) }
                Button { save() } label: { Label("Simpan", systemImage: "checkmark").frame(maxWidth: .infinity) }
                    .buttonStyle(NBButtonStyle(fill: NB.lime))
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("register.save")
            }
            .nbSheetPage()
        }
        .background(NB.bg.ignoresSafeArea())
    }

    private func save() {
        guard let ws = beanlog.workspace else { return }
        let tags = notes.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        do {
            try ws.writer.registerCoffee(name: name.trimmingCharacters(in: .whitespaces), roasterID: roasterID,
                                         newRoasterName: newRoaster.trimmingCharacters(in: .whitespaces), tastingNotes: tags,
                                         bag: withBag ? .init(weightG: weightG, roastDate: hasRoastDate ? roastDate : nil) : nil)
            beanlog.didWrite()
            dismiss()
        } catch {
            self.error = L10n.BeanLog.saveFailed
        }
    }
}

@MainActor
struct AddBagTarget: Identifiable, Hashable {
    let id: String
    let name: String
}

struct AddBagView: View {
    let coffeeID: String
    let coffeeName: String
    @EnvironmentObject private var beanlog: BeanLogConnection
    @Environment(\.dismiss) private var dismiss
    @State private var weightG = 250
    @State private var roastDate = Date()
    @State private var hasRoastDate = true
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.section) {
                HStack {
                    Text("\(L10n.BeanLog.addBag): \(coffeeName)").font(.nbH2).foregroundStyle(NB.ink)
                    Spacer()
                    Button { dismiss() } label: { Label(L10n.BeanLog.cancel, systemImage: "xmark") }.buttonStyle(.nb)
                }
                NBCard {
                    Stepper("Berat \(weightG) g", value: $weightG, in: 50...5000, step: 50).font(.nbStrong)
                    Toggle(isOn: $hasRoastDate) { Text("Tanggal roast diketahui").font(.nbSmall) }.tint(NB.green)
                    if hasRoastDate { DatePicker("Roast", selection: $roastDate, in: ...Date(), displayedComponents: .date) }
                }
                if let error { Text(error).font(.nbSmall).nbInset(NB.pink) }
                Button {
                    do {
                        try beanlog.workspace?.writer.registerBag(coffeeID: coffeeID, .init(weightG: weightG, roastDate: hasRoastDate ? roastDate : nil))
                        beanlog.didWrite()
                        dismiss()
                    } catch { self.error = L10n.BeanLog.saveFailed }
                } label: { Label("Simpan", systemImage: "checkmark").frame(maxWidth: .infinity) }
                    .buttonStyle(NBButtonStyle(fill: NB.lime))
                    .accessibilityIdentifier("addBag.save")
            }
            .nbSheetPage()
        }
        .background(NB.bg.ignoresSafeArea())
    }
}
