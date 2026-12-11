import Foundation
import SwiftData

/// Models of one BeanLog workspace store. They live in their own SwiftData container and
/// file (`WorkspaceDirectory`), never in the legacy Brew Bench store. Every record is keyed by
/// its BeanLog public UUID (lowercase).
enum WorkspaceSchema {
    static let models: [any PersistentModel.Type] = [
        BLRoaster.self, BLCoffee.self, BLBag.self, BLEquipment.self, BLRecipe.self, BLRecipeVersion.self,
        BLServerBrew.self, BLFavorite.self, BLLocalBrew.self, BLOperation.self, BLSyncState.self,
    ]
}

// MARK: - Server cache (authoritative copies from the change feed)

@Model final class BLRoaster {
    @Attribute(.unique) var id: String
    var rev: Int
    var name: String
    var country: String?
    var archivedAt: Date?
    /// Registered on this device; the server has not confirmed it yet.
    var isPendingLocal: Bool = false
    init(id: String, rev: Int, name: String) { self.id = id; self.rev = rev; self.name = name }
}

@Model final class BLCoffee {
    @Attribute(.unique) var id: String
    var rev: Int
    var name: String
    var roasterID: String?
    var country: String?
    var region: String?
    var producer: String?
    var variety: String?
    var process: String?
    var roastLevel: String?
    var personalNotes: String?
    var tastingNotes: [String] = []
    var isFavorite: Bool = false
    var defaultRestDays: Int?
    var preferredRecipeID: String?
    var preferredRecipeVersionID: String?
    var archivedAt: Date?
    var isPendingLocal: Bool = false
    init(id: String, rev: Int, name: String) { self.id = id; self.rev = rev; self.name = name }
}

@Model final class BLBag {
    @Attribute(.unique) var id: String
    var rev: Int
    var coffeeID: String
    /// `active`, `finished` or `cancelled` (server).
    var status: String
    var purchasedWeightMg: Int
    /// Ledger balance at the bag's last synchronized revision. Never written by the device.
    var remainingMg: Int
    var purchasedOn: String?
    var roastDate: String?
    var openedOn: String?
    var restDays: Int?
    var notes: String?
    var isPendingLocal: Bool = false
    init(id: String, rev: Int, coffeeID: String, status: String, purchasedWeightMg: Int, remainingMg: Int) {
        self.id = id; self.rev = rev; self.coffeeID = coffeeID; self.status = status
        self.purchasedWeightMg = purchasedWeightMg; self.remainingMg = remainingMg
    }
}

@Model final class BLEquipment {
    @Attribute(.unique) var id: String
    var rev: Int
    var category: String
    var name: String
    var archivedAt: Date?
    init(id: String, rev: Int, category: String, name: String) { self.id = id; self.rev = rev; self.category = category; self.name = name }
}

@Model final class BLRecipe {
    @Attribute(.unique) var id: String
    var rev: Int
    var name: String
    var method: String
    var coffeeID: String?
    var summary: String?
    var currentVersionID: String?
    var archivedAt: Date?
    init(id: String, rev: Int, name: String, method: String) { self.id = id; self.rev = rev; self.name = name; self.method = method }
}

@Model final class BLRecipeVersion {
    @Attribute(.unique) var id: String
    var rev: Int
    var recipeID: String
    var versionNumber: Int
    var doseMg: Int
    var waterMg: Int
    var waterTempC: Int?
    var grindSetting: String?
    var targetTimeS: Int?
    var notes: String?
    var stepsJSON: Data = Data()
    init(id: String, rev: Int, recipeID: String, versionNumber: Int, doseMg: Int, waterMg: Int) {
        self.id = id; self.rev = rev; self.recipeID = recipeID; self.versionNumber = versionNumber
        self.doseMg = doseMg; self.waterMg = waterMg
    }

    var steps: [BLRecipeStep] { (try? JSONDecoder().decode([BLRecipeStep].self, from: stepsJSON)) ?? [] }
}

/// A brew as the server has it: a completed `brew` (owns one deduction) or a
/// `brew_observation` (mobile brew outside the ledger, or imported history).
@Model final class BLServerBrew {
    @Attribute(.unique) var id: String
    var rev: Int
    /// `brew` or `brew_observation`.
    var entityType: String
    /// Brew status (`completed`, `voided`) or observation `stock_status`.
    var status: String
    /// `mobile`, `import` or `desktop` (completed brews made on the desktop).
    var origin: String
    var coffeeID: String?
    var coffeeName: String?
    var bagID: String?
    var recipeVersionID: String?
    var templateID: String?
    var templateName: String?
    var method: String?
    var doseMg: Int?
    var waterMg: Int?
    var brewTimeS: Int?
    var grind: String?
    var brewedAt: Date
    /// BeanLog 1-10 enjoyment, shown as such (never converted to stars).
    var enjoyment: Int?
    /// Original Brew Bench 1-5 rating of imported history.
    var rating5: Int?
    var tags: [String] = []
    var note: String?
    var stockConflict: String?
    var resolvedBrewID: String?
    /// For imported history: the original Brew Bench brew id (import provenance).
    var sourceID: String?
    var resolutionReason: String?
    init(id: String, rev: Int, entityType: String, status: String, origin: String, brewedAt: Date) {
        self.id = id; self.rev = rev; self.entityType = entityType; self.status = status; self.origin = origin; self.brewedAt = brewedAt
    }
}

@Model final class BLFavorite {
    @Attribute(.unique) var id: String
    var rev: Int
    var templateID: String?
    var recipeID: String?
    init(id: String, rev: Int) { self.id = id; self.rev = rev }
}

// MARK: - Device records

/// Local sync state of a brew made on this device.
enum LocalBrewState: String, Codable {
    /// Saved on the device; its `complete_brew` operation is queued.
    case pending
    /// The server recorded it (deducted from the bag, or kept without a bag).
    case synced
    /// Recorded on the server, but the bag could not give the dose: user action needed.
    case needsReconciliation
    /// The server refused it (nothing stored there); the brew stays here with the reason.
    case rejected
}

/// A brew made on this device. Kept for good: it is the device's own observation, and the
/// journal shows it with its sync state. Its id is the brew's public id on the server too,
/// so acknowledgement, re-bootstrap and import never create a second history entry.
@Model final class BLLocalBrew {
    @Attribute(.unique) var id: String
    var createdAt: Date
    var brewedAt: Date
    var coffeeID: String
    var coffeeName: String
    var bagID: String?
    var bagLabel: String?
    /// `template` (adaptive engine recipe) or `saved` (BeanLog recipe version).
    var recipeKind: String
    var templateID: String?
    var recipeName: String
    var recipeVersionID: String?
    var engineVersion: Int?
    /// Exact template run sent to the server (inputs and calculated parameters), verbatim.
    var templateRunJSON: Data?
    var doseMg: Int
    var ratio: Double
    var clicks: Int
    var seconds: Int
    var waterTempC: Int?
    var waterMg: Int?
    var grinderID: String?
    var grinderName: String?
    var brewerID: String?
    var brewerName: String?
    /// Brew Bench 1-5 stars (0 = unrated). Sent to BeanLog as its own `rating_5` when the
    /// server lists the `review_rating_5` feature (Phase 7E); never converted to BeanLog's
    /// 1-10 enjoyment.
    var rating5: Int = 0
    /// The stars the server is known to have (nil = unrated there): the compare-and-set base.
    var serverRating5: Int?
    var tags: [String] = []
    var note: String = ""
    var state: String = LocalBrewState.pending.rawValue
    var opID: String
    var outcomeCode: String?
    var outcomeDetail: String?
    /// `brew` (deducted) or `brew_observation` once the server answered.
    var serverEntityType: String?
    var conflictJSON: Data?
    /// Review values the server is known to have (the compare-and-set base for edits).
    var serverTags: [String] = []
    var serverNote: String?
    /// Set when a review edit met a concurrent change: the server's current values. The
    /// local text above is kept untouched until the user chooses.
    var reviewConflictJSON: Data?
    /// The user's text when they chose the BeanLog version in a conflict (never discarded).
    var discardedNote: String?
    /// Restore reconciliation (Phase 7E): the server had acknowledged this brew, but after a
    /// full re-bootstrap (server restored from a backup, or the brew deleted on the desktop)
    /// it is not there any more. Nothing is resent until the user chooses.
    var missingOnServer: Bool = false
    var missingDetectedAt: Date?
    /// The user's choice: `resent`, `resent_without_bag` or `kept_local`.
    var restoreResolution: String?
    /// The server reported this brew deleted (a tombstone): the phone keeps its own record, but
    /// it is never treated as lost in a restore and never offered for resending.
    var serverDeleted: Bool = false

    init(id: String, opID: String, brewedAt: Date, coffeeID: String, coffeeName: String, recipeKind: String,
         recipeName: String, doseMg: Int, ratio: Double, clicks: Int, seconds: Int) {
        self.id = id; self.opID = opID; self.createdAt = Date(); self.brewedAt = brewedAt
        self.coffeeID = coffeeID; self.coffeeName = coffeeName; self.recipeKind = recipeKind; self.recipeName = recipeName
        self.doseMg = doseMg; self.ratio = ratio; self.clicks = clicks; self.seconds = seconds
    }

    var stateValue: LocalBrewState { LocalBrewState(rawValue: state) ?? .pending }
    var hasReviewConflict: Bool { reviewConflictJSON != nil }
}

/// State of one queued operation.
enum OperationState: String, Codable {
    case pending, applied, recordedWithConflict, conflict, rejected
    /// A dependency was refused, so this operation was never sent.
    case blocked
}

/// One durable outbox entry. The op id is generated once, when the operation is created in
/// the same save as the local change, and is resent unchanged until the server answers.
@Model final class BLOperation {
    @Attribute(.unique) var opID: String
    var seq: Int
    var type: String
    var payloadJSON: Data
    var createdAt: Date
    /// Owner (`WorkspaceKey.directoryName`); checked before sending.
    var owner: String
    var entityID: String?
    var dependsOn: [String] = []
    var state: String = OperationState.pending.rawValue
    var attempts: Int = 0
    var nextAttemptAt: Date?
    var lastErrorCode: String?
    var lastErrorDetail: String?
    var resultJSON: Data?
    var finishedAt: Date?
    /// Restore reconciliation (Phase 7E): an applied registration whose entity is no longer
    /// on the server after a full re-bootstrap.
    var missingOnServer: Bool = false
    /// The user's choice for a missing registration: `reregistered` or `dismissed`.
    var reconciliation: String?

    init(opID: String, seq: Int, type: String, payloadJSON: Data, owner: String, entityID: String?, dependsOn: [String]) {
        self.opID = opID; self.seq = seq; self.type = type; self.payloadJSON = payloadJSON; self.createdAt = Date()
        self.owner = owner; self.entityID = entityID; self.dependsOn = dependsOn
    }

    var stateValue: OperationState { OperationState(rawValue: state) ?? .pending }
    var payload: JSONValue? { try? BLJSON.decoder.decode(JSONValue.self, from: payloadJSON) }
}

/// The workspace's sync bookkeeping (one row).
@Model final class BLSyncState {
    @Attribute(.unique) var singleton: String = "state"
    var owner: String
    var deviceID: String
    /// Opaque cursor of the last fully applied page. nil = bootstrap from the start.
    var cursor: String?
    var bootstrapping: Bool = true
    var serverRev: Int = 0
    var lastSyncAt: Date?
    var lastError: String?
    var nextSeq: Int = 1
    var registryTemplateIDs: [String] = []
    var registryMethods: [String] = []
    var registryEngineVersion: Int = 0
    var selectedCoffeeID: String?
    var selectedBagID: String?
    var rebootstrapCount: Int = 0
    /// Server clock minus device clock at the last meta call (seconds), for corrections
    /// such as "use the current time" when the device clock is the problem.
    var serverClockOffset: Double = 0
    /// Optional contract features the server listed in its last meta (e.g. `review_rating_5`).
    var serverFeatures: [String] = []
    /// Why the last full re-bootstrap happened (`epoch_changed`, `below_floor`,
    /// `ahead_of_server`, or nil when the server did not say), and when.
    var lastRebuildReason: String?
    var lastRebuildAt: Date?
    /// A full re-bootstrap started and its restore check has not run yet. Persisted, so an
    /// interrupted bootstrap (killed app, lost network) still gets the check when it completes.
    var needsFullCheck: Bool = false

    var supportsRating5: Bool { serverFeatures.contains(BLContract.featureRating5) }

    init(owner: String, deviceID: String = UUID().uuidString.lowercased()) {
        self.owner = owner
        self.deviceID = deviceID
    }

    func method(for templateID: String) -> String? {
        guard let i = registryTemplateIDs.firstIndex(of: templateID), i < registryMethods.count else { return nil }
        return registryMethods[i]
    }
}
