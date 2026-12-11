import Foundation
import SwiftData

/// Restore reconciliation (Phase 7E).
///
/// When BeanLog is restored from a backup, brews and registrations it had acknowledged after
/// that backup are gone from the server, and every device gets `410` and bootstraps again.
/// This phone still has the evidence: its brews (`BLLocalBrew`, kept for good) and its
/// answered operations (`BLOperation`, never pruned). After a full re-bootstrap, anything
/// the server had acknowledged but no longer has is flagged as *missing*, and nothing is
/// resent automatically: the user decides per item (a brew may also have been deleted on
/// the desktop on purpose, or its stock corrected by hand after the restore).
///
/// A resend can never deduct twice: it carries the brew's own public id, which the server
/// refuses as `already_exists` if it has the brew after all; and only a flagged brew can be
/// resent, after which it is pending again and no longer flagged.
enum BLRestore {
    /// What an acknowledged item is now: its state decides whether it should be on the server.
    static let acknowledgedBrewStates: Set<String> = [LocalBrewState.synced.rawValue, LocalBrewState.needsReconciliation.rawValue]
    static let registrationTypes: Set<String> = ["register_coffee", "register_bag"]

    /// Reasons that mean the server's history was replaced (a restore or reset), so records it
    /// no longer has were probably lost. `below_floor` (compaction) and `cursor_invalid` only
    /// lose tombstones; a missing record there was deleted, not lost. An older server that gives
    /// no reason is treated as a restore (the safe side: the user is asked, nothing is resent).
    static func isRestoreReason(_ reason: String?) -> Bool {
        reason == nil || reason == "epoch_changed" || reason == "ahead_of_server"
    }

    /// After a pull. `fullCheck` (a re-bootstrap just completed, so the cache is the whole
    /// server state): flag what is missing. Otherwise only clear flags of items that are back.
    /// Returns how many items are flagged now. Saves once.
    @MainActor
    @discardableResult
    static func reconcile(context: ModelContext, fullCheck: Bool, now: Date) throws -> Int {
        let serverBrewIDs = Set(try context.fetch(FetchDescriptor<BLServerBrew>()).map(\.id))
        let coffeeIDs = Set(try context.fetch(FetchDescriptor<BLCoffee>(predicate: #Predicate { $0.isPendingLocal == false })).map(\.id))
        let bagIDs = Set(try context.fetch(FetchDescriptor<BLBag>(predicate: #Predicate { $0.isPendingLocal == false })).map(\.id))
        var flagged = 0
        for local in try context.fetch(FetchDescriptor<BLLocalBrew>()) {
            let present = serverBrewIDs.contains(local.id)
            if present {
                if local.missingOnServer { local.missingOnServer = false; local.missingDetectedAt = nil }
            } else if fullCheck, !local.serverDeleted, acknowledgedBrewStates.contains(local.state), local.restoreResolution != "kept_local" {
                if !local.missingOnServer { local.missingOnServer = true; local.missingDetectedAt = now }
            }
            if local.missingOnServer { flagged += 1 }
        }
        let applied = OperationState.applied.rawValue
        for op in try context.fetch(FetchDescriptor<BLOperation>(predicate: #Predicate { $0.state == applied })) {
            guard registrationTypes.contains(op.type), let entity = op.entityID else { continue }
            let present = op.type == "register_coffee" ? coffeeIDs.contains(entity) : bagIDs.contains(entity)
            if present {
                op.missingOnServer = false
            } else if fullCheck, op.reconciliation == nil {
                op.missingOnServer = true
            }
            if op.missingOnServer { flagged += 1 }
        }
        try context.save()
        return flagged
    }

    @MainActor
    static func missingBrews(_ context: ModelContext) -> [BLLocalBrew] {
        let d = FetchDescriptor<BLLocalBrew>(predicate: #Predicate { $0.missingOnServer == true }, sortBy: [SortDescriptor(\.brewedAt)])
        return (try? context.fetch(d)) ?? []
    }

    @MainActor
    static func missingRegistrations(_ context: ModelContext) -> [BLOperation] {
        let d = FetchDescriptor<BLOperation>(predicate: #Predicate { $0.missingOnServer == true }, sortBy: [SortDescriptor(\.seq)])
        return (try? context.fetch(d)) ?? []
    }

    @MainActor
    static func missingCount(_ context: ModelContext) -> Int { missingBrews(context).count + missingRegistrations(context).count }
}

/// What the user may do with a missing brew right now.
struct BLResendOptions: Equatable {
    /// Send it again with its bag (the server deducts once, or records a stock conflict).
    var withBag: Bool
    /// Send it again without stock tracking (the stock was corrected by hand, or the bag is gone).
    var withoutBag: Bool
    /// Its coffee is not on the server and was not registered from this phone.
    var coffeeMissing: Bool
    /// Optional references of the old operation (saved recipe version, grinder, brewer) that no
    /// longer exist and would be left out of the resend.
    var droppedReferences: [String] = []
}

extension BLWriter {
    private func coffeeAvailable(_ id: String) throws -> Bool {
        try context.fetchCount(FetchDescriptor<BLCoffee>(predicate: #Predicate { $0.id == id })) > 0
    }
    private func bagAvailable(_ id: String) throws -> Bool {
        try context.fetchCount(FetchDescriptor<BLBag>(predicate: #Predicate { $0.id == id })) > 0
    }

    /// Available on the server, or re-registered from this phone and queued.
    func resendOptions(_ local: BLLocalBrew) throws -> BLResendOptions {
        let coffee = try coffeeAvailable(local.coffeeID)
        let bag = try local.bagID.map(bagAvailable) ?? false
        return BLResendOptions(withBag: coffee && bag, withoutBag: coffee, coffeeMissing: !coffee,
                               droppedReferences: try missingReferences(local))
    }

    /// Optional references the old payload names that the (restored) server does not have.
    private func missingReferences(_ local: BLLocalBrew) throws -> [String] {
        var gone: [String] = []
        if let v = local.recipeVersionID, try context.fetchCount(FetchDescriptor<BLRecipeVersion>(predicate: #Predicate { $0.id == v })) == 0 { gone.append("recipe_version_id") }
        for (key, id) in [("grinder_id", local.grinderID), ("brewer_id", local.brewerID)] {
            guard let id else { continue }
            if try context.fetchCount(FetchDescriptor<BLEquipment>(predicate: #Predicate { $0.id == id })) == 0 { gone.append(key) }
        }
        return gone
    }

    /// Sends a missing brew again: same brew id (so the server can never record it twice),
    /// a new operation, its current review and stars. `withoutBag` records it without stock
    /// tracking; the user chose that explicitly.
    func resendMissing(_ local: BLLocalBrew, withoutBag: Bool) throws {
        guard local.missingOnServer else { return }
        let options = try resendOptions(local)
        guard withoutBag ? options.withoutBag : options.withBag else { throw BLRestoreError.dependencyMissing }
        let oldID = local.opID
        guard let old = try context.fetch(FetchDescriptor<BLOperation>(predicate: #Predicate { $0.opID == oldID })).first,
              case .object(var payload)? = old.payload else { throw BLRestoreError.noEvidence }
        if let review = Self.reviewPayload(tags: local.tags, note: local.note, stars: local.rating5,
                                           sendStars: try state().supportsRating5) {
            payload["review"] = review
        } else { payload.removeValue(forKey: "review") }
        // A recipe version, grinder or brewer created after the backup no longer exists: the
        // server would answer `missing_dependency` forever. They are optional snapshots, so
        // they are left out and the rest of the brew is sent as it was.
        for key in try missingReferences(local) {
            payload.removeValue(forKey: key)
            if key == "recipe_version_id" { local.recipeVersionID = nil }
            if key == "grinder_id" { local.grinderID = nil }
            if key == "brewer_id" { local.brewerID = nil }
        }
        var deps: [String] = []
        if let c = try pendingRegistration(of: local.coffeeID) { deps.append(c) }
        if withoutBag {
            payload.removeValue(forKey: "bag_id")
        } else if let bag = local.bagID, let b = try pendingRegistration(of: bag), !deps.contains(b) {
            deps.append(b)
        }
        let op = try enqueue("complete_brew", .object(payload), entityID: local.id, dependsOn: deps)
        local.opID = op.opID
        local.state = LocalBrewState.pending.rawValue
        local.outcomeCode = nil
        local.outcomeDetail = nil
        local.conflictJSON = nil
        local.serverTags = []
        local.serverNote = nil
        local.serverRating5 = nil
        local.missingOnServer = false
        local.missingDetectedAt = nil
        local.restoreResolution = withoutBag ? "resent_without_bag" : "resent"
        try commit()
    }

    /// Keeps a missing brew on this phone only; it is never resent and not flagged again.
    func keepMissingLocally(_ local: BLLocalBrew) throws {
        guard local.missingOnServer else { return }
        local.missingOnServer = false
        local.missingDetectedAt = nil
        local.restoreResolution = "kept_local"
        try commit()
    }

    /// Registers a missing coffee or bag again from this phone's own registration: same ids,
    /// same values (nothing invented). A coffee whose roaster is on the server again names it
    /// instead of creating it twice. A bag's coffee, if it is missing too, is registered first.
    func reregister(_ op: BLOperation) throws {
        guard op.missingOnServer, BLRestore.registrationTypes.contains(op.type), let entity = op.entityID,
              case .object(var payload)? = op.payload else { return }
        var deps: [String] = []
        if op.type == "register_coffee" {
            if case .object(let roaster)? = payload["roaster"], let rid = roaster["create"]?["id"]?.stringValue,
               try context.fetchCount(FetchDescriptor<BLRoaster>(predicate: #Predicate { $0.id == rid && $0.isPendingLocal == false })) > 0 {
                payload["roaster"] = .object(["id": .string(rid)])
            }
            let coffee = BLCoffee(id: entity, rev: 0, name: payload["name"]?.stringValue ?? "")
            coffee.roasterID = payload["roaster"]?["id"]?.stringValue ?? payload["roaster"]?["create"]?["id"]?.stringValue
            if case .array(let notes)? = payload["tasting_notes"] { coffee.tastingNotes = notes.compactMap(\.stringValue) }
            coffee.isPendingLocal = true
            context.insert(coffee)
            if case .object(let bag)? = payload["bag"], let bid = bag["id"]?.stringValue {
                context.insert(Self.pendingBag(id: bid, coffeeID: entity, bag: bag))
            }
        } else {
            guard let coffeeID = payload["coffee_id"]?.stringValue else { return }
            if try !coffeeAvailable(coffeeID) {
                let applied = OperationState.applied.rawValue
                let registration = try context.fetch(FetchDescriptor<BLOperation>(predicate: #Predicate { $0.state == applied }))
                    .first { $0.type == "register_coffee" && $0.entityID == coffeeID && $0.missingOnServer }
                guard let registration else { throw BLRestoreError.dependencyMissing }
                try reregister(registration)
            }
            if let c = try pendingRegistration(of: coffeeID) { deps.append(c) }
            if case .object(let bag)? = payload["bag"] { context.insert(Self.pendingBag(id: entity, coffeeID: coffeeID, bag: bag)) }
        }
        _ = try enqueue(op.type, .object(payload), entityID: entity, dependsOn: deps)
        op.missingOnServer = false
        op.reconciliation = "reregistered"
        try commit()
    }

    /// The user does not want a missing registration back.
    func dismissMissing(_ op: BLOperation) throws {
        guard op.missingOnServer else { return }
        op.missingOnServer = false
        op.reconciliation = "dismissed"
        try commit()
    }

    private static func pendingBag(id: String, coffeeID: String, bag: [String: JSONValue]) -> BLBag {
        let b = BLBag(id: id, rev: 0, coffeeID: coffeeID, status: "active",
                      purchasedWeightMg: bag["purchased_weight_mg"]?.intValue ?? 0, remainingMg: 0)
        b.roastDate = bag["roast_date"]?.stringValue
        b.isPendingLocal = true
        return b
    }
}

enum BLRestoreError: LocalizedError {
    case dependencyMissing, noEvidence
    var errorDescription: String? {
        switch self {
        case .dependencyMissing: return L10n.BeanLog.restoreDependencyMissing
        case .noEvidence: return L10n.BeanLog.unexpected
        }
    }
}
