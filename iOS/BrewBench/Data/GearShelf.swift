import Foundation
import SwiftData
import BrewShared

/// Satu alat di rak pengguna. Spesifikasi disalin dari katalog saat ditambahkan supaya tetap
/// terbaca walau katalog berubah. Semua field punya nilai bawaan supaya migrasi SwiftData aman.
///
/// Sync: alat dari katalog tersimpan di HP ini saja. Alat buatan sendiri (`isCustom`)
/// ikut tersimpan di akun lewat /v1/catalog/custom/sync.
@Model
final class GearItem {
    @Attribute(.unique) var id: UUID = UUID()
    var kind: String = CatalogKind.grinder.rawValue
    var catalogID: String? = nil
    var brand: String = ""
    var model: String = ""
    var isDefault: Bool = false
    var isCustom: Bool = false
    /// GearCatalogEntryDTO yang di-encode (BrewJSON).
    var spec: Data? = nil
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date? = nil
    var needsSync: Bool = false

    init(entry: GearCatalogEntryDTO, isCustom: Bool, isDefault: Bool = false) {
        id = UUID()
        kind = entry.kind.rawValue
        catalogID = isCustom ? nil : entry.id
        brand = entry.brand
        model = entry.model
        self.isCustom = isCustom
        self.isDefault = isDefault
        spec = try? BrewJSON.makeEncoder().encode(entry)
        createdAt = Date().roundedToMillis
        updatedAt = createdAt
        needsSync = isCustom
    }

    var kindValue: CatalogKind { CatalogKind(rawValue: kind) ?? .grinder }
    var entry: GearCatalogEntryDTO? { spec.flatMap { try? BrewJSON.makeDecoder().decode(GearCatalogEntryDTO.self, from: $0) } }
    var displayName: String { brand.isEmpty ? model : "\(brand) \(model)" }

    func touch() {
        updatedAt = Date().roundedToMillis
        if isCustom { needsSync = true }
    }
}

extension CatalogKind {
    var title: String {
        switch self {
        case .grinder: return "Grinder"
        case .dripper: return "V60"
        case .switchDripper: return "Hario Switch"
        case .scale: return "Timbangan"
        case .kettle: return "Kettle"
        case .machine: return "Mesin espresso"
        case .bean: return "Bean"
        }
    }

    var art: NBArtKind {
        switch self {
        case .grinder: return .grinder
        case .dripper: return .v60()
        case .switchDripper: return .switchDripper(open: false)
        case .scale: return .scale
        case .kettle: return .kettle()
        case .machine: return .portafilter
        case .bean: return .bean
        }
    }

    static let gearKinds: [CatalogKind] = [.grinder, .dripper, .switchDripper, .scale, .kettle, .machine]
}

/// Operasi rak alat. Profil aktif (`GearStore.gear`) selalu diturunkan dari alat default di sini.
@MainActor
enum GearShelf {
    static func items(_ context: ModelContext) -> [GearItem] {
        (try? context.fetch(FetchDescriptor<GearItem>(predicate: #Predicate { $0.deletedAt == nil },
                                                       sortBy: [SortDescriptor(\.createdAt)]))) ?? []
    }

    static func defaultItem(_ kind: CatalogKind, in context: ModelContext) -> GearItem? {
        let list = items(context).filter { $0.kindValue == kind }
        return list.first { $0.isDefault } ?? list.first
    }

    /// Tambah alat ke rak. Alat pertama per jenis otomatis jadi default.
    @discardableResult
    static func add(_ entry: GearCatalogEntryDTO, isCustom: Bool, context: ModelContext, store: GearStore) -> GearItem {
        let hasDefault = items(context).contains { $0.kindValue == entry.kind && $0.isDefault }
        let item = GearItem(entry: entry, isCustom: isCustom, isDefault: !hasDefault)
        context.insert(item)
        try? context.save()
        applyDefaults(context: context, store: store)
        return item
    }

    static func setDefault(_ item: GearItem, context: ModelContext, store: GearStore) {
        for other in items(context) where other.kindValue == item.kindValue && other.isDefault && other.id != item.id {
            other.isDefault = false
            other.touch()
        }
        item.isDefault = true
        item.touch()
        try? context.save()
        applyDefaults(context: context, store: store)
    }

    static func remove(_ item: GearItem, context: ModelContext, store: GearStore) {
        item.deletedAt = Date().roundedToMillis
        item.isDefault = false
        item.touch()
        if let next = items(context).first(where: { $0.kindValue == item.kindValue }) { next.isDefault = true }
        try? context.save()
        applyDefaults(context: context, store: store)
    }

    /// Salin spesifikasi alat default ke profil aktif yang dipakai layar resep dan brew.
    static func applyDefaults(context: ModelContext, store: GearStore) {
        var g = store.gear
        if let e = defaultItem(.grinder, in: context)?.entry { g.grinder.adopt(e) }
        if let e = defaultItem(.dripper, in: context)?.entry?.dripper {
            if let s = e.size.flatMap(V60Size.init(rawValue:)) { g.v60Size = s }
            if let m = e.material.flatMap(DripperMaterial.init(rawValue:)) { g.v60Material = m }
            g.v60MaxDoseG = e.maxDoseG
        }
        let switchItem = defaultItem(.switchDripper, in: context)
        g.hasSwitch = switchItem != nil
        g.switchCapacityML = switchItem?.entry?.dripper?.capacityML
        if let s = switchItem?.entry?.dripper?.size.flatMap(SwitchSize.init(rawValue:)) { g.switchSize = s }
        if let s = defaultItem(.scale, in: context)?.entry?.scale {
            if let t = s.hasTimer { g.scaleHasTimer = t }
            if let r = s.resolutionG { g.scaleResolution = r >= 1 ? .gram : .tenth }
        }
        if let k = defaultItem(.kettle, in: context)?.entry?.kettle {
            if let t = k.tempControl { g.kettleTempControl = t }
            if let n = k.gooseneck { g.kettleGooseneck = n }
        }
        let machine = defaultItem(.machine, in: context)
        g.hasEspressoMachine = machine != nil
        g.espressoMachine = machine?.displayName ?? ""
        if let b = machine?.entry?.machine?.basketG { g.basketSize = b }
        if g != store.gear { store.gear = g }
    }

    /// Migrasi sekali dari profil fase 1 (UserDefaults) ke rak SwiftData.
    static func bootstrapIfEmpty(context: ModelContext, store: GearStore, catalog: [GearCatalogEntryDTO]) {
        guard items(context).isEmpty, store.gear.onboarded else { return }
        let g = store.gear
        let byID = Dictionary(catalog.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let now = Date().roundedToMillis
        func custom(_ kind: CatalogKind, _ model: String, grinder: GrinderSpec? = nil, machine: MachineSpec? = nil) -> GearCatalogEntryDTO {
            GearCatalogEntryDTO(id: "custom", kind: kind, brand: "", model: model, source: .user, lastUpdated: now,
                                grinder: grinder, machine: machine)
        }
        let anchors = (g.grinder.filterAnchor, g.grinder.espressoAnchor)

        // Grinder: R3 dari katalog kalau namanya cocok, selain itu entri sendiri dengan klik per putaran dari profil.
        if g.grinder.name.lowercased().contains("r3"), let r3 = byID["grinder.mhw3bomber.blade-r3"] {
            var e = r3
            e.model = g.grinder.name.replacingOccurrences(of: "MHW-3BOMBER ", with: "")
            context.insert(GearItem(entry: e, isCustom: false, isDefault: true))
        } else {
            context.insert(GearItem(entry: custom(.grinder, g.grinder.name,
                                                  grinder: GrinderSpec(adjustment: .clicks, stepsPerRotation: g.grinder.clicksPerRotation)),
                                    isCustom: true, isDefault: true))
        }
        if let v = byID["dripper.hario.v60-\(g.v60Size.rawValue)-\(g.v60Material.rawValue)"] {
            context.insert(GearItem(entry: v, isCustom: false, isDefault: true))
        } else {
            var e = custom(.dripper, "V60 \(g.v60Size.rawValue) \(g.v60Material.title)")
            e.dripper = DripperSpec(size: g.v60Size.rawValue, material: g.v60Material.rawValue)
            context.insert(GearItem(entry: e, isCustom: true, isDefault: true))
        }
        if g.hasSwitch, let s = byID["switch.hario.switch-\(g.switchSize.rawValue)"] {
            context.insert(GearItem(entry: s, isCustom: false, isDefault: true))
        }
        if let s = byID[g.scaleResolution == .gram ? "scale.generic.gram" : "scale.generic.tenth-timer"] {
            var e = s
            e.scale?.hasTimer = g.scaleHasTimer
            context.insert(GearItem(entry: e, isCustom: false, isDefault: true))
        }
        let kettleID = !g.kettleGooseneck ? "kettle.generic.regular" : (g.kettleTempControl ? "kettle.generic.gooseneck-temp" : "kettle.generic.gooseneck")
        if let k = byID[kettleID] { context.insert(GearItem(entry: k, isCustom: false, isDefault: true)) }
        if g.hasEspressoMachine {
            context.insert(GearItem(entry: custom(.machine, g.espressoMachine.isEmpty ? "Mesin espresso" : g.espressoMachine,
                                                  machine: MachineSpec(basketG: g.basketSize)), isCustom: true, isDefault: true))
        }
        try? context.save()
        applyDefaults(context: context, store: store)
        // Kalibrasi yang sudah diisi pengguna tetap dipakai.
        var after = store.gear
        (after.grinder.filterAnchor, after.grinder.espressoAnchor) = anchors
        store.gear = after
    }
}
