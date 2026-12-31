import SwiftUI
import SwiftData
import BrewShared

/// Onboarding tiga layar: pilih metode, pilih alat, pilih bean. Semua bisa dilewati.
@MainActor
struct OnboardingView: View {
    var onDone: () -> Void

    @Environment(\.modelContext) private var context
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var gearStore: GearStore
    @EnvironmentObject private var catalog: CatalogService
    @Query(filter: #Predicate<Bean> { $0.deletedAt == nil }, sort: \Bean.name) private var beans: [Bean]

    @State private var step = 0
    @State private var methods: Set<BrewMethod> = [.v60]
    @State private var grinderID = "grinder.mhw3bomber.blade-r3"
    @State private var v60Size = "02"
    @State private var v60Material = "plastic"
    @State private var switchSize = "03"
    @State private var beanID: UUID?

    private let titles = ["Lo seduh pakai apa?", "Alat lo", "Bean hari ini"]

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: NBSpace.s) {
                HStack {
                    NBKicker(text: "Mulai · \(step + 1) dari 3")
                    Spacer()
                    Button("Lewati") { finish(skip: true) }
                        .font(.nbStrong).foregroundStyle(NB.ink).frame(minHeight: 44)
                }
                Text(titles[step]).font(.nbTitle).foregroundStyle(NB.ink)
                HStack(spacing: NBSpace.xs) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule().fill(i <= step ? NB.ink : NB.surface)
                            .overlay(Capsule().stroke(NB.ink, lineWidth: NB.border)).frame(height: 8)
                    }
                }
                .accessibilityElement().accessibilityLabel("Langkah \(step + 1) dari 3")
            }
            .padding(.horizontal, NBSpace.screen)
            .padding(.top, NBSpace.l)
            .padding(.bottom, NBSpace.s)
            ScrollView {
                VStack(alignment: .leading, spacing: NBSpace.m) {
                    switch step {
                    case 0: methodStep
                    case 1: gearStep
                    default: beanStep
                    }
                }
                .padding(.horizontal, NBSpace.screen)
                .padding(.vertical, NBSpace.s)
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: NBSpace.s) {
                if step > 0 {
                    Button { withAnimation { step -= 1 } } label: { Label("Kembali", systemImage: "chevron.left") }
                        .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 56))
                }
                Button { if step < 2 { withAnimation { step += 1 } } else { finish(skip: false) } } label: {
                    Label(step < 2 ? "Lanjut" : "Mulai seduh", systemImage: step < 2 ? "chevron.right" : "checkmark").frame(maxWidth: .infinity)
                }
                .buttonStyle(NBButtonStyle(fill: NB.lime, minHeight: 56))
            }
            .padding(.horizontal, NBSpace.screen)
            .padding(.top, NBSpace.s)
            .background(NB.bg.overlay(alignment: .top) { NB.ink.frame(height: NB.border) }.ignoresSafeArea())
        }
        .background(NB.bg.ignoresSafeArea())
        .nbTypeCap()
        .sensoryFeedback(.selection, trigger: step)
    }

    // MARK: 1. Metode

    @ViewBuilder
    private var methodStep: some View {
        Text("Pilih semua yang lo pakai. V60 jadi yang utama; espresso bisa dipakai sebagai mode belajar.")
            .font(.nbBody).foregroundStyle(NB.ink)
        ForEach(BrewMethod.allCases, id: \.self) { m in
            let on = methods.contains(m)
            Button {
                if on { if methods.count > 1 { methods.remove(m) } } else { methods.insert(m) }
            } label: {
                HStack(spacing: NBSpace.m) {
                    NBArt(m.art).frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: NBSpace.xxs) {
                        Text(m.title).font(.nbH2).foregroundStyle(NB.ink)
                        Text(methodNote(m)).font(.nbSmall).foregroundStyle(NB.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.nbH2).foregroundStyle(NB.ink)
                }
                .padding(NBSpace.m)
                .nbBox(on ? m.color : NB.surface)
            }
            .buttonStyle(.nbPress)
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }

    private func methodNote(_ m: BrewMethod) -> String {
        switch m {
        case .v60: return "Pour over harian, langkah tuang dan target berat."
        case .switchDripper: return "Rendam lalu buka katup. Pengingat katup di layar brew."
        case .espresso: return "Mode belajar: dosis, hasil, waktu, dan saran giling."
        }
    }

    // MARK: 2. Alat

    @ViewBuilder
    private var gearStep: some View {
        NBCard {
            NBSectionHeader(title: "Grinder", systemName: "gearshape.2.fill", fill: NB.yellow, compact: true)
            ForEach(catalog.gear(kind: .grinder, query: ""), id: \.id) { g in
                let on = grinderID == g.id
                Button { grinderID = g.id } label: {
                    HStack(spacing: NBSpace.s) {
                        Image(systemName: on ? "largecircle.fill.circle" : "circle").font(.nbH3).foregroundStyle(NB.ink)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(g.displayName).font(.nbStrong).foregroundStyle(NB.ink)
                            Text(g.specSummary).font(.nbSmall).foregroundStyle(NB.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Text("Tidak ada di daftar? Tambah sendiri nanti di Rak alat.").font(.nbSmall).foregroundStyle(NB.muted)
        }
        if methods.contains(.v60) {
            NBCard {
                NBSectionHeader(title: "V60", systemName: "drop.fill", fill: BrewMethod.v60.color, compact: true)
                NBSegment(options: ["01", "02", "03"].map { (value: $0, title: $0) }, selection: $v60Size)
                NBSegment(options: [("plastic", "Plastik"), ("ceramic", "Keramik"), ("glass", "Kaca")].map { (value: $0.0, title: $0.1) },
                          selection: $v60Material)
            }
        }
        if methods.contains(.switchDripper) {
            NBCard {
                NBSectionHeader(title: "Hario Switch", systemName: "arrow.left.arrow.right", fill: BrewMethod.switchDripper.color, compact: true)
                NBSegment(options: ["02", "03"].map { (value: $0, title: $0) }, selection: $switchSize)
            }
        }
    }

    // MARK: 3. Bean

    @ViewBuilder
    private var beanStep: some View {
        Text("Pilih bean yang lagi lo pakai. Bisa diganti kapan saja di Pagi.").font(.nbBody).foregroundStyle(NB.ink)
        if beans.isEmpty {
            NBEmptyState(art: .bean, title: "Rak bean kosong", message: "Tambah bean nanti di tab Beans.")
        }
        ForEach(beans) { b in
            let on = beanID == b.id
            Button { beanID = on ? nil : b.id } label: {
                HStack(spacing: NBSpace.s) {
                    NBArtBadge(kind: .bean, fill: on ? NB.lime : NB.surface2, size: 40)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(b.name).font(.nbStrong).foregroundStyle(NB.ink)
                        Text(b.roaster).font(.nbSmall).foregroundStyle(NB.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.nbH3).foregroundStyle(NB.ink)
                }
                .nbInset(NB.surface)
            }
            .buttonStyle(.nbPress)
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }

    // MARK: Selesai

    private func finish(skip: Bool) {
        if !skip {
            app.methods = Set(methods.map(\.rawValue))
            let all = catalog.gear(kind: nil, query: "")
            let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let existing = GearShelf.items(context)
            func addIfMissing(_ id: String) {
                guard let e = byID[id] else { return }
                if let item = existing.first(where: { $0.catalogID == id }) {
                    GearShelf.setDefault(item, context: context, store: gearStore)
                } else {
                    let item = GearShelf.add(e, isCustom: false, context: context, store: gearStore)
                    GearShelf.setDefault(item, context: context, store: gearStore)
                }
            }
            addIfMissing(grinderID)
            if methods.contains(.v60) { addIfMissing("dripper.hario.v60-\(v60Size)-\(v60Material)") }
            if methods.contains(.switchDripper) { addIfMissing("switch.hario.switch-\(switchSize)") }
            if let beanID, let b = beans.first(where: { $0.id == beanID }) { selectBean(b, app: app) }
        }
        var g = gearStore.gear
        g.onboarded = true
        gearStore.gear = g
        GearShelf.bootstrapIfEmpty(context: context, store: gearStore, catalog: catalog.gear(kind: nil, query: ""))
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onDone()
    }
}
