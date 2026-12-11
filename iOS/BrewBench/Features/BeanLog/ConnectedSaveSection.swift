import SwiftUI
import SwiftData

/// BeanLog part of the save sheet: which coffee and which physical bag, the actual dose, and
/// BeanLog equipment. The bag is always the user's choice; another bag is never picked for
/// them, even when stock looks short.
@MainActor
struct ConnectedSaveSection: View {
    let context: ConnectedBrewContext
    @Binding var coffeeID: String?
    @Binding var bagID: String?
    @Binding var actualDoseG: Double
    @Binding var grinderID: String?
    @Binding var brewerID: String?
    @EnvironmentObject private var beanlog: BeanLogConnection

    private var coffees: [BLCoffee] {
        beanlog.fetch(FetchDescriptor<BLCoffee>(sortBy: [SortDescriptor(\.name)])).filter { $0.archivedAt == nil }
    }
    private var bags: [BLBag] {
        guard let coffeeID else { return [] }
        return beanlog.fetch(FetchDescriptor<BLBag>(predicate: #Predicate { $0.coffeeID == coffeeID })).filter { $0.status == "active" }
    }
    private var equipment: [BLEquipment] {
        beanlog.fetch(FetchDescriptor<BLEquipment>(sortBy: [SortDescriptor(\.name)])).filter { $0.archivedAt == nil }
    }
    private var localBrews: [BLLocalBrew] { beanlog.fetch() }

    var body: some View {
        VStack(alignment: .leading, spacing: NBSpace.s) {
            NBSectionHeader(title: L10n.BeanLog.title, systemName: "leaf.fill", fill: NB.green, compact: true)
            Menu {
                ForEach(coffees) { c in
                    Button(c.name) { coffeeID = c.id; bagID = nil }
                }
            } label: {
                pickerLabel(coffees.first { $0.id == coffeeID }?.name ?? "Pilih kopi", icon: "leaf.fill")
            }
            .accessibilityIdentifier("save.coffee")
            if coffeeID == nil {
                Text(coffees.isEmpty ? L10n.BeanLog.noCoffeeYet : L10n.BeanLog.chooseCoffee)
                    .font(.nbSmall).foregroundStyle(NB.ink).nbInset(NB.yellow)
                    .accessibilityIdentifier("save.coffeeHint")
            }
            if coffeeID != nil {
                Menu {
                    ForEach(bags) { b in
                        Button(bagTitle(b)) { bagID = b.id }
                    }
                    Button(L10n.BeanLog.noBag) { bagID = nil }
                } label: {
                    pickerLabel(bags.first { $0.id == bagID }.map(bagTitle) ?? L10n.BeanLog.noBag, icon: "bag.fill")
                }
                .accessibilityIdentifier("save.bag")
                if let bag = bags.first(where: { $0.id == bagID }) {
                    let v = BLStock.view(for: bag, localBrews: localBrews)
                    if v.confirmed && Double(v.estimateMg) < actualDoseG * 1000 {
                        Label(L10n.BeanLog.notEnough, systemImage: "exclamationmark.triangle.fill").font(.nbSmall).foregroundStyle(NB.ink)
                    }
                }
            }
            NBStepperRowDouble(title: L10n.BeanLog.actualDose, value: $actualDoseG, range: 1...60, step: 0.5)
            let grinders = equipment.filter { $0.category == "grinder" }
            let brewers = equipment.filter { $0.category == "brewer" }
            if !grinders.isEmpty || !brewers.isEmpty {
                NBLabel(L10n.BeanLog.equipment)
                FlowLayout(spacing: NBSpace.xs) {
                    if !grinders.isEmpty { equipmentMenu(grinders, selection: $grinderID) }
                    if !brewers.isEmpty { equipmentMenu(brewers, selection: $brewerID) }
                }
            }
            if let notice = context.notice {
                Label(notice, systemImage: "info.circle.fill").font(.nbSmall).foregroundStyle(NB.ink).nbInset(NB.surface)
            }
            Text(beanlog.supportsRating5 ? L10n.BeanLog.syncedRating : L10n.BeanLog.localOnlyRating).font(.nbSmall).foregroundStyle(NB.muted)
        }
    }

    private func bagTitle(_ b: BLBag) -> String {
        let v = BLStock.view(for: b, localBrews: localBrews)
        return v.confirmed
            ? "\(BeanLogConnection.bagLabel(b)) · sisa \(BLStock.grams(v.confirmedMg))"
            : "\(BeanLogConnection.bagLabel(b)) · \(L10n.BeanLog.pendingRegistration.lowercased())"
    }

    private func pickerLabel(_ text: String, icon: String) -> some View {
        HStack(spacing: NBSpace.xs) {
            Image(systemName: icon).foregroundStyle(NB.ink)
            Text(text).font(.nbStrong).foregroundStyle(NB.ink).lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: "chevron.up.chevron.down").font(.nbSmall).foregroundStyle(NB.ink)
        }
        .padding(.horizontal, NBSpace.s)
        .padding(.vertical, NBSpace.xs)
        .frame(minHeight: 44)
        .nbBox(NB.surface, radius: NBRadius.md)
    }

    private func equipmentMenu(_ items: [BLEquipment], selection: Binding<String?>) -> some View {
        Menu {
            ForEach(items) { e in Button(e.name) { selection.wrappedValue = e.id } }
            Button(L10n.BeanLog.notRecorded) { selection.wrappedValue = nil }
        } label: {
            pickerLabel(items.first { $0.id == selection.wrappedValue }?.name ?? L10n.BeanLog.notRecorded, icon: "wrench.and.screwdriver.fill")
        }
    }
}

/// Stepper for a decimal value in the NB style.
struct NBStepperRowDouble: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        HStack {
            Text(title).font(.nbStrong).foregroundStyle(NB.ink)
            Spacer()
            Button { value = max(range.lowerBound, value - step) } label: { Image(systemName: "minus") }
                .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 44))
                .accessibilityLabel("Kurangi \(title)")
            Text(value == value.rounded() ? "\(Int(value))" : String(format: "%.1f", value))
                .font(.nbMonoValue).foregroundStyle(NB.ink).frame(minWidth: 44)
                .accessibilityIdentifier("save.dose")
            Button { value = min(range.upperBound, value + step) } label: { Image(systemName: "plus") }
                .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 44))
                .accessibilityLabel("Tambah \(title)")
        }
    }
}
