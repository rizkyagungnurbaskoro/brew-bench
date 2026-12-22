import SwiftUI
import SwiftData

/// Restore reconciliation (Phase 7E): shown while the phone has acknowledged items that the
/// server no longer has. Nothing is resent until the user chooses per item.
@MainActor
struct BLRestoreBanner: View {
    @EnvironmentObject private var beanlog: BeanLogConnection
    @State private var open = false

    var body: some View {
        if beanlog.missingCount > 0 {
            VStack(alignment: .leading, spacing: NBSpace.s) {
                Text(L10n.BeanLog.restoreBanner(beanlog.missingCount)).font(.nbSmall).foregroundStyle(NB.ink)
                    .accessibilityIdentifier("restore.banner")
                Text(L10n.BeanLog.restoreReason(beanlog.lastRebuildReason)).font(.nbSmall).foregroundStyle(NB.muted)
                Button { open = true } label: { Label(L10n.BeanLog.restoreOpen, systemImage: "exclamationmark.arrow.triangle.2.circlepath") }
                    .buttonStyle(NBButtonStyle(fill: NB.surface))
                    .accessibilityIdentifier("restore.open")
            }
            .nbInset(NB.pink)
            .sheet(isPresented: $open) { BLRestoreView() }
        }
    }
}

@MainActor
struct BLRestoreView: View {
    @EnvironmentObject private var beanlog: BeanLogConnection
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        let _ = beanlog.revision
        let context = beanlog.workspace?.context
        let brews = context.map(BLRestore.missingBrews) ?? []
        let registrations = context.map(BLRestore.missingRegistrations) ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.section) {
                HStack {
                    Text(L10n.BeanLog.restoreTitle).font(.nbH2).foregroundStyle(NB.ink)
                    Spacer()
                    Button { dismiss() } label: { Label("Tutup", systemImage: "xmark") }.buttonStyle(.nb)
                }
                Text(L10n.BeanLog.restoreReason(beanlog.lastRebuildReason)).font(.nbSmall).foregroundStyle(NB.ink)
                if !registrations.isEmpty {
                    NBLabel(L10n.BeanLog.restoreRegistrations)
                    ForEach(registrations, id: \.opID) { op in registrationCard(op) }
                }
                if !brews.isEmpty {
                    NBLabel(L10n.BeanLog.restoreBrews)
                    Text(L10n.BeanLog.restoreStockHint).font(.nbSmall).foregroundStyle(NB.muted)
                    ForEach(brews, id: \.id) { l in BLMissingBrewCard(local: l) }
                }
                if brews.isEmpty && registrations.isEmpty {
                    Text(L10n.BeanLog.allSynced).font(.nbStrong).foregroundStyle(NB.ink)
                }
                if let error { Text(error).font(.nbSmall).nbInset(NB.pink) }
            }
            .nbSheetPage()
        }
        .background(NB.bg.ignoresSafeArea())
    }

    private func registrationCard(_ op: BLOperation) -> some View {
        let payload = op.payload
        let title = op.type == "register_coffee"
            ? (payload?["name"]?.stringValue ?? "Kopi")
            : "Bag \(BLStock.grams(payload?["bag"]?["purchased_weight_mg"]?.intValue ?? 0))"
        return NBCard {
            Text(title).font(.nbStrong).foregroundStyle(NB.ink)
            Text(op.createdAt.formatted(date: .abbreviated, time: .shortened)).font(.nbMonoSmall).foregroundStyle(NB.muted)
            HStack(spacing: NBSpace.s) {
                Button { act { try $0.reregister(op) } } label: { Text(L10n.BeanLog.restoreReregister) }
                    .buttonStyle(NBButtonStyle(fill: NB.lime))
                    .accessibilityIdentifier("restore.reregister")
                Button { act { try $0.dismissMissing(op) } } label: { Text(L10n.BeanLog.restoreDismiss) }
                    .buttonStyle(NBButtonStyle(fill: NB.surface))
            }
        }
    }

    private func act(_ f: (BLWriter) throws -> Void) {
        guard let w = beanlog.workspace?.writer else { return }
        do { try f(w); error = nil; beanlog.didWrite() }
        catch { self.error = (error as? LocalizedError)?.errorDescription ?? L10n.BeanLog.saveFailed }
    }
}

/// One missing brew with the user's three choices.
@MainActor
struct BLMissingBrewCard: View {
    let local: BLLocalBrew
    @EnvironmentObject private var beanlog: BeanLogConnection
    @State private var error: String?

    var body: some View {
        let _ = beanlog.revision
        let options = (try? beanlog.workspace?.writer.resendOptions(local)) ?? BLResendOptions(withBag: false, withoutBag: false, coffeeMissing: true)
        let bagID = local.bagID
        let bag = bagID.flatMap { id in beanlog.fetch(FetchDescriptor<BLBag>(predicate: #Predicate { $0.id == id })).first }
        NBCard(fill: NB.surface) {
            Text("\(local.coffeeName) · \(BLStock.grams(local.doseMg))").font(.nbStrong).foregroundStyle(NB.ink)
            Text(local.brewedAt.formatted(date: .abbreviated, time: .shortened)).font(.nbMonoSmall).foregroundStyle(NB.muted)
            NBTag(text: L10n.BeanLog.missingOnServer, fill: NB.pink).accessibilityIdentifier("restore.missingBrew")
            if let bag, !bag.isPendingLocal {
                Text(L10n.BeanLog.restoreBagStock(BLStock.grams(bag.remainingMg))).font(.nbSmall).foregroundStyle(NB.ink)
            } else if local.bagID != nil && bag == nil {
                Text(L10n.BeanLog.restoreBagGone).font(.nbSmall).foregroundStyle(NB.ink)
            }
            if options.coffeeMissing { Text(L10n.BeanLog.restoreCoffeeGone).font(.nbSmall).foregroundStyle(NB.ink) }
            if !options.droppedReferences.isEmpty {
                Text(L10n.BeanLog.restoreDropped).font(.nbSmall).foregroundStyle(NB.ink).accessibilityIdentifier("restore.dropped")
            }
            VStack(alignment: .leading, spacing: NBSpace.xs) {
                if local.bagID != nil {
                    Button { act { try $0.resendMissing(local, withoutBag: false) } } label: { Text(L10n.BeanLog.restoreResend).frame(maxWidth: .infinity) }
                        .buttonStyle(NBButtonStyle(fill: NB.lime))
                        .disabled(!options.withBag)
                        .accessibilityIdentifier("restore.resend")
                }
                Button { act { try $0.resendMissing(local, withoutBag: true) } } label: { Text(L10n.BeanLog.restoreResendNoBag).frame(maxWidth: .infinity) }
                    .buttonStyle(NBButtonStyle(fill: NB.surface))
                    .disabled(!options.withoutBag)
                    .accessibilityIdentifier("restore.resendNoBag")
                Button { act { try $0.keepMissingLocally(local) } } label: { Text(L10n.BeanLog.restoreKeepLocal).frame(maxWidth: .infinity) }
                    .buttonStyle(NBButtonStyle(fill: NB.surface))
                    .accessibilityIdentifier("restore.keepLocal")
            }
            if let error { Text(error).font(.nbSmall).nbInset(NB.pink) }
        }
    }

    private func act(_ f: (BLWriter) throws -> Void) {
        guard let w = beanlog.workspace?.writer else { return }
        do { try f(w); error = nil; beanlog.didWrite() }
        catch { self.error = (error as? LocalizedError)?.errorDescription ?? L10n.BeanLog.saveFailed }
    }
}
