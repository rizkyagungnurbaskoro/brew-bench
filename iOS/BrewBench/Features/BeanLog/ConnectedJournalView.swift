import SwiftUI
import SwiftData

/// One row of the BeanLog journal: a brew made on this phone (with its sync state) or one
/// that came from BeanLog (desktop, import). A brew appears once: the local record and the
/// server record share the same public id, and a stock resolution's brew is shown as its
/// observation.
struct BLJournalEntry: Identifiable {
    let id: String
    let date: Date
    let coffee: String
    let recipe: String
    let doseMg: Int?
    let status: String
    let statusFill: Color
    let tags: [String]
    let note: String?
    let rating5: Int
    let enjoyment: Int?
    let local: BLLocalBrew?
    let server: BLServerBrew?

    var needsAttention: Bool {
        guard let l = local else { return server?.status == "pending" }
        return l.stateValue == .needsReconciliation || l.stateValue == .rejected || l.hasReviewConflict || l.missingOnServer
    }
}

@MainActor
enum BLJournal {
    static func entries(local: [BLLocalBrew], server: [BLServerBrew], coffees: [BLCoffee]) -> [BLJournalEntry] {
        let byID = Dictionary(server.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let resolvedInto = Set(server.compactMap(\.resolvedBrewID))
        let localIDs = Set(local.map(\.id))
        let names = Dictionary(coffees.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        var out: [BLJournalEntry] = local.map { l in
            let s = byID[l.id]
            let (text, fill) = status(local: l, server: s)
            return BLJournalEntry(id: l.id, date: l.brewedAt, coffee: l.coffeeName, recipe: l.recipeName, doseMg: l.doseMg,
                                  status: text, statusFill: fill, tags: l.tags, note: l.note.isEmpty ? nil : l.note,
                                  rating5: l.rating5, enjoyment: s?.enjoyment, local: l, server: s)
        }
        for s in server where !localIDs.contains(s.id) && !resolvedInto.contains(s.id) {
            let (text, fill) = status(server: s)
            out.append(BLJournalEntry(id: s.id, date: s.brewedAt, coffee: s.coffeeName ?? s.coffeeID.flatMap { names[$0] } ?? "Kopi",
                                      recipe: s.templateName ?? s.templateID ?? s.method ?? "-", doseMg: s.doseMg, status: text,
                                      statusFill: fill, tags: s.tags, note: s.note, rating5: s.rating5 ?? 0, enjoyment: s.enjoyment,
                                      local: nil, server: s))
        }
        return out.sorted { $0.date > $1.date }
    }

    static func status(local l: BLLocalBrew, server s: BLServerBrew?) -> (String, Color) {
        if l.missingOnServer { return (L10n.BeanLog.missingOnServer, NB.pink) }
        switch l.stateValue {
        case .pending: return ("\(L10n.BeanLog.savedLocally) · \(L10n.BeanLog.pendingSync)", NB.yellow)
        case .needsReconciliation: return (L10n.BeanLog.needsReconciliation, NB.orange)
        case .rejected: return (L10n.BeanLog.rejected, NB.pink)
        case .synced:
            if let s, s.entityType == "brew_observation", s.status.hasPrefix("resolved") { return (L10n.BeanLog.resolved, NB.green) }
            let type = s?.entityType ?? l.serverEntityType
            return (type == "brew" ? L10n.BeanLog.syncedDeducted : L10n.BeanLog.syncedNoBag, NB.green)
        }
    }

    static func status(server s: BLServerBrew) -> (String, Color) {
        if s.origin == "import" || s.origin == "brewbench_import" { return (L10n.BeanLog.importedHistory, NB.surface) }
        if s.entityType == "brew_observation" {
            if s.status == "pending" { return (L10n.BeanLog.needsReconciliation, NB.orange) }
            if s.status.hasPrefix("resolved") { return (L10n.BeanLog.resolved, NB.green) }
            return (L10n.BeanLog.syncedNoBag, NB.blue)
        }
        return (L10n.BeanLog.fromDesktop, NB.blue)
    }
}

@MainActor
struct ConnectedJournalView: View {
    @EnvironmentObject private var beanlog: BeanLogConnection
    @State private var open: BLJournalEntry?

    var body: some View {
        let _ = beanlog.revision
        let entries = BLJournal.entries(local: beanlog.fetch(), server: beanlog.fetch(), coffees: beanlog.fetch())
        VStack(alignment: .leading, spacing: NBSpace.section) {
            NBHeader(kicker: "\(entries.count) seduhan · BeanLog", title: "Jurnal")
            BeanLogSyncStatus()
            BLRestoreBanner()
            if entries.isEmpty {
                NBEmptyState(art: .droplet, title: "Belum ada seduhan BeanLog",
                             message: "Pilih kopi dan bag di tab Beans, lalu seduh. Seduhan tersimpan di HP dulu dan dikirim saat online.")
            }
            ForEach(entries) { e in
                Button { open = e } label: { row(e) }.buttonStyle(.nbPress)
                    .accessibilityIdentifier("journal.entry")
            }
        }
        .sheet(item: $open) { e in ConnectedBrewDetail(entryID: e.id) }
    }

    private func row(_ e: BLJournalEntry) -> some View {
        NBCard(fill: e.needsAttention ? NB.orange : NB.surface) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: NBSpace.xxs) {
                    Text(e.coffee).font(.nbH3).foregroundStyle(NB.ink)
                    Text("\(e.recipe) · \(e.doseMg.map(BLStock.grams) ?? "-")").font(.nbSmall).foregroundStyle(NB.ink)
                    Text(e.date.formatted(date: .abbreviated, time: .shortened)).font(.nbMonoSmall).foregroundStyle(NB.muted)
                }
                Spacer()
                StarsLabel(rating: e.rating5)
            }
            HStack(spacing: NBSpace.xxs) {
                NBTag(text: e.status, fill: e.statusFill).accessibilityIdentifier("journal.status")
                if let n = e.enjoyment { NBTag(text: L10n.BeanLog.enjoyment(n)) }
                if e.local?.hasReviewConflict == true { NBTag(text: L10n.BeanLog.reviewConflict, fill: NB.pink) }
            }
            if !e.tags.isEmpty { FlowLayout(spacing: NBSpace.xxs) { ForEach(e.tags, id: \.self) { NBTag(text: $0) } } }
            if let n = e.note { Text(n).font(.nbSmall).foregroundStyle(NB.ink).lineLimit(3) }
        }
    }
}

/// 1–5 stars or "belum dinilai" (never converted to BeanLog's 1–10).
struct StarsLabel: View {
    let rating: Int
    var body: some View {
        if rating > 0 {
            HStack(spacing: 1) { ForEach(1...5, id: \.self) { Image(systemName: $0 <= rating ? "star.fill" : "star") } }
                .font(.nbSmall).foregroundStyle(NB.ink).accessibilityLabel("\(rating) dari 5 bintang")
        } else {
            Text("Belum dinilai").font(.nbSmall).foregroundStyle(NB.muted)
        }
    }
}

@MainActor
struct ConnectedBrewDetail: View {
    let entryID: String
    @EnvironmentObject private var beanlog: BeanLogConnection
    @Environment(\.dismiss) private var dismiss
    @State private var tags: Set<String> = []
    @State private var note = ""
    @State private var stars = 0
    @State private var loaded = false
    @State private var options: [BLBagOption]?
    @State private var error: String?

    private var local: BLLocalBrew? {
        beanlog.fetch(FetchDescriptor<BLLocalBrew>(predicate: #Predicate { $0.id == entryID })).first
    }
    private var server: BLServerBrew? {
        beanlog.fetch(FetchDescriptor<BLServerBrew>(predicate: #Predicate { $0.id == entryID })).first
    }

    var body: some View {
        let _ = beanlog.revision
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.section) {
                HStack {
                    Text(local?.coffeeName ?? server?.coffeeName ?? "Seduhan").font(.nbH2).foregroundStyle(NB.ink)
                    Spacer()
                    Button { dismiss() } label: { Label("Tutup", systemImage: "xmark") }.buttonStyle(.nb)
                }
                if let l = local {
                    let (text, fill) = BLJournal.status(local: l, server: server)
                    NBTag(text: text, fill: fill).accessibilityIdentifier("detail.status")
                    parameters(l)
                    if l.missingOnServer { BLMissingBrewCard(local: l) }
                    if l.stateValue == .needsReconciliation { reconcile(l) }
                    if l.stateValue == .rejected { rejected(l) }
                    if l.hasReviewConflict { reviewConflict(l) }
                    reviewEditor(l)
                } else if let s = server {
                    let (text, fill) = BLJournal.status(server: s)
                    NBTag(text: text, fill: fill)
                    NBCard {
                        Text("\(s.templateName ?? s.templateID ?? s.method ?? "-") · \(s.doseMg.map(BLStock.grams) ?? "-")").font(.nbStrong)
                        if let n = s.enjoyment { Text(L10n.BeanLog.enjoyment(n)).font(.nbSmall) }
                        if let r = s.rating5 { StarsLabel(rating: r) }
                        if !s.tags.isEmpty { FlowLayout(spacing: NBSpace.xxs) { ForEach(s.tags, id: \.self) { NBTag(text: $0) } } }
                        if let n = s.note { Text(n).font(.nbBody) }
                    }
                    if s.status == "pending" { Text(L10n.BeanLog.reconcileGuide).font(.nbSmall).nbInset(NB.yellow) }
                }
                if let error { Text(error).font(.nbSmall).nbInset(NB.pink) }
            }
            .nbSheetPage()
        }
        .background(NB.bg.ignoresSafeArea())
        .onAppear {
            guard !loaded, let l = local else { return }
            loaded = true
            tags = Set(l.tags); note = l.note; stars = l.rating5
        }
    }

    private func parameters(_ l: BLLocalBrew) -> some View {
        NBCard {
            Text("\(l.recipeName) · \(BLStock.grams(l.doseMg))").font(.nbStrong).foregroundStyle(NB.ink)
            Text([l.bagLabel.map { "Bag \($0)" }, l.clicks > 0 ? "\(l.clicks) klik" : nil, l.waterTempC.map { "\($0)°C" },
                  l.seconds > 0 ? fmtClock(Double(l.seconds)) : nil, l.grinderName, l.brewerName]
                    .compactMap { $0 }.joined(separator: " · "))
                .font(.nbSmall).foregroundStyle(NB.ink)
            Text(l.brewedAt.formatted(date: .abbreviated, time: .shortened)).font(.nbMonoSmall).foregroundStyle(NB.muted)
            if l.templateRunJSON != nil, let v = l.engineVersion {
                Text("Template \(l.templateID ?? "") · engine v\(v)").font(.nbMonoSmall).foregroundStyle(NB.muted)
            }
        }
    }

    private func reconcile(_ l: BLLocalBrew) -> some View {
        NBCard(fill: NB.orange) {
            Text(L10n.BeanLog.needsReconciliation).font(.nbH3)
            if let data = l.conflictJSON, let c = try? BLJSON.decoder.decode(JSONValue.self, from: data),
               let req = c["requested_mg"]?.intValue {
                Text("Butuh \(BLStock.grams(req)), tersedia \(BLStock.grams(c["available_mg"]?.intValue ?? 0))").font(.nbMonoBody)
                    .accessibilityIdentifier("detail.shortfall")
            }
            Text(L10n.BeanLog.reconcileGuide).font(.nbSmall)
            if let options {
                NBLabel(L10n.BeanLog.candidateBags)
                ForEach(options, id: \.id) { o in
                    Text("\(o.roastDate.map { "Roast \($0)" } ?? "Bag") · sisa \(BLStock.grams(o.remainingMg))\(o.canCover ? " ✓" : "")")
                        .font(.nbSmall)
                }
            } else {
                Button { Task { await loadOptions(l) } } label: { Label(L10n.BeanLog.candidateBags, systemImage: "bag") }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 44))
            }
        }
    }

    private func rejected(_ l: BLLocalBrew) -> some View {
        NBCard(fill: NB.pink) {
            Text(L10n.BeanLog.rejected).font(.nbH3)
            if l.outcomeCode == "date_in_future" {
                Text(L10n.BeanLog.futureDated).font(.nbSmall)
                Button {
                    do { try beanlog.workspace?.writer.resendWithCurrentTime(l); beanlog.didWrite() }
                    catch { self.error = L10n.BeanLog.saveFailed }
                } label: { Label(L10n.BeanLog.fixTime, systemImage: "clock.arrow.circlepath") }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 44))
                    .accessibilityIdentifier("detail.fixTime")
            } else if l.outcomeCode == "missing_dependency" {
                Text(L10n.BeanLog.missingDependency).font(.nbSmall)
                if l.bagID != nil {
                    Button {
                        do { try beanlog.workspace?.writer.resendWithCurrentTime(l, withoutBag: true); beanlog.didWrite() }
                        catch { self.error = L10n.BeanLog.saveFailed }
                    } label: { Label(L10n.BeanLog.sendWithoutBag, systemImage: "arrow.uturn.forward") }
                        .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 44))
                        .accessibilityIdentifier("detail.sendWithoutBag")
                }
            } else if l.outcomeCode == "dependency_failed" {
                Text(L10n.BeanLog.dependencyFailed).font(.nbSmall)
            } else {
                Text("Seduhan tetap tersimpan di HP ini. \(l.outcomeDetail ?? l.outcomeCode ?? "")").font(.nbSmall)
            }
        }
    }

    private func reviewConflict(_ l: BLLocalBrew) -> some View {
        let current = l.reviewConflictJSON.flatMap { try? BLJSON.decoder.decode(JSONValue.self, from: $0) }?["current"]
        return NBCard(fill: NB.pink) {
            Text(L10n.BeanLog.reviewConflict).font(.nbH3)
            NBLabel("BeanLog")
            Text(current?["notes"]?.stringValue ?? "(kosong)").font(.nbSmall)
            NBLabel("HP ini")
            Text(l.note.isEmpty ? "(kosong)" : l.note).font(.nbSmall)
            HStack {
                Button { resolve(l, keepMine: true) } label: { Text(L10n.BeanLog.keepMine) }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 44)).accessibilityIdentifier("detail.keepMine")
                Button { resolve(l, keepMine: false) } label: { Text(L10n.BeanLog.useTheirs) }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 44)).accessibilityIdentifier("detail.useTheirs")
            }
        }
    }

    private func reviewEditor(_ l: BLLocalBrew) -> some View {
        NBCard {
            NBLabel(beanlog.supportsRating5 ? L10n.BeanLog.starsSyncedLabel : L10n.BeanLog.starsLocalLabel)
            HStack {
                ForEach(1...5, id: \.self) { i in
                    Button { stars = stars == i ? 0 : i } label: { Image(systemName: i <= stars ? "star.fill" : "star") }
                        .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 44, hPadding: NBSpace.xs))
                        .accessibilityLabel("\(i) bintang")
                }
            }
            NBLabel("Rasa")
            FlowLayout(spacing: NBSpace.xs) {
                ForEach(Taste.allCases, id: \.self) { t in
                    NBChip(title: t.title, selected: tags.contains(t.title), compact: true) {
                        if tags.contains(t.title) { tags.remove(t.title) } else { tags.insert(t.title) }
                    }
                }
            }
            TextField("Catatan", text: $note, axis: .vertical).lineLimit(2...6).nbField().accessibilityIdentifier("detail.note")
            if let d = l.discardedNote { Text("Catatan lama lo: \(d)").font(.nbSmall).foregroundStyle(NB.muted).textSelection(.enabled) }
            Button { saveReview(l) } label: { Label("Simpan catatan", systemImage: "checkmark").frame(maxWidth: .infinity) }
                .buttonStyle(NBButtonStyle(fill: NB.lime))
                .accessibilityIdentifier("detail.saveReview")
        }
    }

    private func saveReview(_ l: BLLocalBrew) {
        guard let w = beanlog.workspace?.writer else { return }
        do {
            // Keep the order the user sees (the Taste order), so a tap-order change is no edit.
            let ordered = Taste.allCases.map(\.title).filter { tags.contains($0) } + tags.filter { t in !Taste.allCases.contains { $0.title == t } }.sorted()
            // One edit: tags, note and stars share one compare-and-set base.
            try w.editReview(l, tags: ordered, note: note, stars: stars)
            error = nil
            beanlog.didWrite()
        } catch {
            self.error = L10n.BeanLog.saveFailed
        }
    }

    private func resolve(_ l: BLLocalBrew, keepMine: Bool) {
        do {
            try beanlog.workspace?.writer.resolveReviewConflict(l, keepMine: keepMine)
            note = l.note; tags = Set(l.tags)
            beanlog.didWrite()
        } catch { self.error = L10n.BeanLog.saveFailed }
    }

    private func loadOptions(_ l: BLLocalBrew) async {
        guard let api = beanlog.workspace?.api else { return }
        do { options = try await api.bagOptions(observationID: l.id) }
        catch { self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
    }
}
