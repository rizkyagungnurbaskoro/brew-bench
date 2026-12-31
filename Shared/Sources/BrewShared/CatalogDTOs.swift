import Foundation

// MARK: - Katalog alat dan bean
//
// Tambahan aditif: DTO baru untuk /v1/catalog. Tidak mengubah DTO sync yang sudah ada.
// Semua spesifikasi opsional: nilai yang tidak diketahui dibiarkan nil, bukan ditebak.

public enum CatalogKind: String, Codable, Sendable, CaseIterable {
    case grinder, dripper
    case switchDripper = "switch"
    case scale, kettle, machine, bean
}

/// Asal entri. `verified` = dikurasi dan dicek oleh kami dari dokumentasi pabrikan,
/// `community` = dari sumber pihak ketiga (ulasan, toko, coffeeDB), `user` = dibuat pengguna.
public enum CatalogSource: String, Codable, Sendable, CaseIterable {
    case verified, community, user
}

public struct CatalogRange: Codable, Sendable, Equatable, Hashable {
    public var min: Double
    public var max: Double
    public init(min: Double, max: Double) {
        self.min = min
        self.max = max
    }
    public func contains(_ v: Double) -> Bool { v >= min && v <= max }
}

/// Cara grinder disetel.
public enum GrinderAdjustment: String, Codable, Sendable {
    case clicks, numbered, stepless
}

public struct GrinderSpec: Codable, Sendable, Equatable, Hashable {
    public var burrType: String?
    public var adjustment: GrinderAdjustment?
    /// Klik atau langkah per satu putaran penuh.
    public var stepsPerRotation: Int?
    /// Jumlah langkah total di skala (untuk grinder bernomor).
    public var totalSteps: Int?
    /// Perkiraan pergeseran burr per langkah, dalam mikron.
    public var micronsPerStep: Double?
    /// Rentang setelan untuk filter (V60, Switch) dalam satuan grinder ini.
    public var rangeFilter: CatalogRange?
    /// Rentang setelan untuk espresso dalam satuan grinder ini.
    public var rangeEspresso: CatalogRange?
    /// false kalau grinder tidak dirancang untuk espresso; nil kalau tidak diketahui.
    public var canEspresso: Bool?

    public init(burrType: String? = nil, adjustment: GrinderAdjustment? = nil, stepsPerRotation: Int? = nil, totalSteps: Int? = nil,
                micronsPerStep: Double? = nil, rangeFilter: CatalogRange? = nil, rangeEspresso: CatalogRange? = nil, canEspresso: Bool? = nil) {
        self.burrType = burrType
        self.adjustment = adjustment
        self.stepsPerRotation = stepsPerRotation
        self.totalSteps = totalSteps
        self.micronsPerStep = micronsPerStep
        self.rangeFilter = rangeFilter
        self.rangeEspresso = rangeEspresso
        self.canEspresso = canEspresso
    }
}

public struct DripperSpec: Codable, Sendable, Equatable, Hashable {
    /// "01", "02", "03".
    public var size: String?
    /// "plastic", "ceramic", "glass", "metal".
    public var material: String?
    public var capacityML: Int?
    /// Kapasitas menurut pabrikan, misalnya "1–4 cangkir".
    public var cups: String?
    public var maxDoseG: Int?
    /// Perkiraan waktu drawdown dalam detik.
    public var drawdownSeconds: CatalogRange?

    public init(size: String? = nil, material: String? = nil, capacityML: Int? = nil, cups: String? = nil,
                maxDoseG: Int? = nil, drawdownSeconds: CatalogRange? = nil) {
        self.size = size
        self.material = material
        self.capacityML = capacityML
        self.cups = cups
        self.maxDoseG = maxDoseG
        self.drawdownSeconds = drawdownSeconds
    }
}

public struct ScaleSpec: Codable, Sendable, Equatable, Hashable {
    /// Ketelitian baca dalam gram (0.1 atau 0.01).
    public var resolutionG: Double?
    public var hasTimer: Bool?
    public var bluetooth: Bool?
    public var capacityG: Int?
    public init(resolutionG: Double? = nil, hasTimer: Bool? = nil, bluetooth: Bool? = nil, capacityG: Int? = nil) {
        self.resolutionG = resolutionG
        self.hasTimer = hasTimer
        self.bluetooth = bluetooth
        self.capacityG = capacityG
    }
}

public struct KettleSpec: Codable, Sendable, Equatable, Hashable {
    public var tempControl: Bool?
    public var minC: Double?
    public var maxC: Double?
    public var gooseneck: Bool?
    public var capacityL: Double?
    public init(tempControl: Bool? = nil, minC: Double? = nil, maxC: Double? = nil, gooseneck: Bool? = nil, capacityL: Double? = nil) {
        self.tempControl = tempControl
        self.minC = minC
        self.maxC = maxC
        self.gooseneck = gooseneck
        self.capacityL = capacityL
    }
}

public struct MachineSpec: Codable, Sendable, Equatable, Hashable {
    public var portafilterMM: Int?
    public var basketG: Int?
    public var pressureBar: Double?
    public var preinfusion: Bool?
    public var pid: Bool?
    public var flowProfiling: Bool?
    public init(portafilterMM: Int? = nil, basketG: Int? = nil, pressureBar: Double? = nil, preinfusion: Bool? = nil,
                pid: Bool? = nil, flowProfiling: Bool? = nil) {
        self.portafilterMM = portafilterMM
        self.basketG = basketG
        self.pressureBar = pressureBar
        self.preinfusion = preinfusion
        self.pid = pid
        self.flowProfiling = flowProfiling
    }
}

public struct GearCatalogEntryDTO: Codable, Sendable, Identifiable, Equatable, Hashable {
    public var id: String
    public var kind: CatalogKind
    public var brand: String
    public var model: String
    public var source: CatalogSource
    public var sourceURL: String?
    /// Teks atribusi atau lisensi yang wajib ditampilkan, kalau ada.
    public var attribution: String?
    public var license: String?
    public var lastUpdated: Date
    /// Catatan kurasi: dari mana angka diambil dan apa yang belum pasti.
    public var notes: String?
    public var grinder: GrinderSpec?
    public var dripper: DripperSpec?
    public var scale: ScaleSpec?
    public var kettle: KettleSpec?
    public var machine: MachineSpec?

    public init(id: String, kind: CatalogKind, brand: String, model: String, source: CatalogSource, sourceURL: String? = nil,
                attribution: String? = nil, license: String? = nil, lastUpdated: Date, notes: String? = nil,
                grinder: GrinderSpec? = nil, dripper: DripperSpec? = nil, scale: ScaleSpec? = nil,
                kettle: KettleSpec? = nil, machine: MachineSpec? = nil) {
        self.id = id
        self.kind = kind
        self.brand = brand
        self.model = model
        self.source = source
        self.sourceURL = sourceURL
        self.attribution = attribution
        self.license = license
        self.lastUpdated = lastUpdated
        self.notes = notes
        self.grinder = grinder
        self.dripper = dripper
        self.scale = scale
        self.kettle = kettle
        self.machine = machine
    }

    public var displayName: String { brand.isEmpty ? model : "\(brand) \(model)" }
}

public struct BeanCatalogEntryDTO: Codable, Sendable, Identifiable, Equatable, Hashable {
    public var id: String
    public var roaster: String
    public var name: String
    public var country: String?
    public var region: String?
    /// washed, natural, honey, anaerobic, wet-hulled, atau teks lain.
    public var process: String?
    public var variety: String?
    public var altitudeM: Int?
    /// light, medium-light, medium, medium-dark, dark.
    public var roastLevel: String?
    public var tastingNotes: [String]
    public var certifications: [String]
    public var source: CatalogSource
    public var sourceURL: String?
    public var attribution: String?
    public var license: String?
    public var lastUpdated: Date

    public init(id: String, roaster: String, name: String, country: String? = nil, region: String? = nil, process: String? = nil,
                variety: String? = nil, altitudeM: Int? = nil, roastLevel: String? = nil, tastingNotes: [String] = [],
                certifications: [String] = [], source: CatalogSource, sourceURL: String? = nil, attribution: String? = nil,
                license: String? = nil, lastUpdated: Date) {
        self.id = id
        self.roaster = roaster
        self.name = name
        self.country = country
        self.region = region
        self.process = process
        self.variety = variety
        self.altitudeM = altitudeM
        self.roastLevel = roastLevel
        self.tastingNotes = tastingNotes
        self.certifications = certifications
        self.source = source
        self.sourceURL = sourceURL
        self.attribution = attribution
        self.license = license
        self.lastUpdated = lastUpdated
    }

    enum CodingKeys: String, CodingKey {
        case id, roaster, name, country, region, process, variety, altitudeM, roastLevel, tastingNotes, certifications
        case source, sourceURL, attribution, license, lastUpdated
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        roaster = try c.decodeIfPresent(String.self, forKey: .roaster) ?? ""
        name = try c.decode(String.self, forKey: .name)
        country = try c.decodeIfPresent(String.self, forKey: .country)
        region = try c.decodeIfPresent(String.self, forKey: .region)
        process = try c.decodeIfPresent(String.self, forKey: .process)
        variety = try c.decodeIfPresent(String.self, forKey: .variety)
        altitudeM = try c.decodeIfPresent(Int.self, forKey: .altitudeM)
        roastLevel = try c.decodeIfPresent(String.self, forKey: .roastLevel)
        tastingNotes = try c.decodeIfPresent([String].self, forKey: .tastingNotes) ?? []
        certifications = try c.decodeIfPresent([String].self, forKey: .certifications) ?? []
        source = try c.decode(CatalogSource.self, forKey: .source)
        sourceURL = try c.decodeIfPresent(String.self, forKey: .sourceURL)
        attribution = try c.decodeIfPresent(String.self, forKey: .attribution)
        license = try c.decodeIfPresent(String.self, forKey: .license)
        lastUpdated = try c.decode(Date.self, forKey: .lastUpdated)
    }
}

public struct CatalogPage<Item: Codable & Sendable>: Codable, Sendable {
    public var items: [Item]
    public var page: Int
    public var per: Int
    public var total: Int
    public var hasMore: Bool
    /// Teks atribusi yang wajib tampil untuk data di halaman ini (misalnya coffeeDB).
    public var attributions: [String]
    public init(items: [Item], page: Int, per: Int, total: Int, hasMore: Bool, attributions: [String] = []) {
        self.items = items
        self.page = page
        self.per = per
        self.total = total
        self.hasMore = hasMore
        self.attributions = attributions
    }
}

public struct CatalogVersionDTO: Codable, Sendable, Equatable {
    public var version: Int
    public var updatedAt: Date
    public var gearCount: Int
    public var beanCount: Int
    /// Penyedia yang aktif, misalnya ["seed", "user"] atau ["seed", "coffeedb", "user"].
    public var providers: [String]
    public init(version: Int, updatedAt: Date, gearCount: Int, beanCount: Int, providers: [String]) {
        self.version = version
        self.updatedAt = updatedAt
        self.gearCount = gearCount
        self.beanCount = beanCount
        self.providers = providers
    }
}

/// Bentuk file catalog_seed.json (server dan app memakai file yang sama).
public struct CatalogSeedDTO: Codable, Sendable {
    public var version: Int
    public var updatedAt: Date
    public var gear: [GearCatalogEntryDTO]
    public var beans: [BeanCatalogEntryDTO]
    public init(version: Int, updatedAt: Date, gear: [GearCatalogEntryDTO], beans: [BeanCatalogEntryDTO]) {
        self.version = version
        self.updatedAt = updatedAt
        self.gear = gear
        self.beans = beans
    }
}

// MARK: - Entri buatan pengguna (privat per akun)

/// Alat atau bean yang dibuat pengguna sendiri. Hanya terlihat oleh akun pemiliknya.
/// Aturan sync sama dengan data lain: last-write-wins per `updatedAt`, hapus = soft delete.
public struct CustomCatalogItemDTO: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var kind: CatalogKind
    public var gear: GearCatalogEntryDTO?
    public var bean: BeanCatalogEntryDTO?
    public var updatedAt: Date
    public var deletedAt: Date?
    public init(id: UUID = UUID(), kind: CatalogKind, gear: GearCatalogEntryDTO? = nil, bean: BeanCatalogEntryDTO? = nil,
                updatedAt: Date = Date(), deletedAt: Date? = nil) {
        self.id = id
        self.kind = kind
        self.gear = gear
        self.bean = bean
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}

public struct CustomCatalogSyncRequest: Codable, Sendable {
    public var since: Date?
    public var items: [CustomCatalogItemDTO]
    public init(since: Date?, items: [CustomCatalogItemDTO]) {
        self.since = since
        self.items = items
    }
}

public struct CustomCatalogSyncResponse: Codable, Sendable {
    public var serverTime: Date
    public var items: [CustomCatalogItemDTO]
    public init(serverTime: Date, items: [CustomCatalogItemDTO]) {
        self.serverTime = serverTime
        self.items = items
    }
}
