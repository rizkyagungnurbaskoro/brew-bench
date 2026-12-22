import Foundation
import SwiftData

/// Synchronises one workspace store with BeanLog (contract v1).
///
/// Push: queued operations in creation order, at most 50 per batch, dependencies first, each
/// with its original op id (a lost response is answered on resend with `replayed: true`).
///
/// Pull: the change feed page by page. A page and its cursor are applied in **one**
/// `ModelContext.save()`; if that save fails the context is rolled back and the cursor stays
/// where it was, so nothing is skipped and nothing half-applied survives. `410
/// cursor_expired` rebuilds the cached server state from a fresh bootstrap while every local
/// brew and every queued operation stays untouched (and is resent with the same op id).
@MainActor
final class BLSyncCoordinator {
    let key: WorkspaceKey
    let context: ModelContext
    private let api: BLSyncAPI
    private let deviceLabel: String
    private let now: () -> Date
    var pageSize = 200
    /// Test seam: called right before a page is saved; throwing simulates a persistence failure.
    var beforePageSave: (() throws -> Void)?
    private(set) var isRunning = false

    struct Report: Equatable {
        var pushed = 0
        var applied = 0
        var pages = 0
        var rebootstrapped = false
        /// Restore reconciliation: acknowledged items found missing after a re-bootstrap.
        var missingFound = 0
        var error: BLError?
    }

    init(key: WorkspaceKey, context: ModelContext, api: BLSyncAPI, deviceLabel: String = "Brew Bench iPhone",
         now: @escaping () -> Date = { Date() }) {
        self.key = key
        self.context = context
        self.api = api
        self.deviceLabel = deviceLabel
        self.now = now
    }

    // MARK: State

    func state() throws -> BLSyncState {
        if let s = try context.fetch(FetchDescriptor<BLSyncState>()).first {
            guard s.owner == key.directoryName else { throw WorkspaceError.ownerMismatch }
            return s
        }
        let s = BLSyncState(owner: key.directoryName)
        context.insert(s)
        try context.save()
        return s
    }

    // MARK: Run

    /// One full round: meta check, push, pull, acknowledge. Never throws: the report says
    /// what happened, and transient failures leave everything queued.
    /// Retries of an operation the server answers `missing_dependency` (a coffee, bag or
    /// equipment that does not exist there) before it is reported instead of retried.
    static let maxMissingDependencyAttempts = 8

    /// `force`: a manual sync sends waiting operations now instead of after their backoff.
    @discardableResult
    func sync(force: Bool = false) async -> Report {
        var report = Report()
        guard !isRunning else { return report }
        isRunning = true
        defer { isRunning = false }
        do {
            let st = try state()
            if force { try clearBackoff() }
            let meta = try await api.meta()
            guard meta.workspaceID.lowercased() == key.workspaceID.lowercased() else { throw BLError.foreignOrigin }
            st.registryTemplateIDs = meta.templates.map(\.templateID)
            st.registryMethods = meta.templates.map(\.method)
            st.registryEngineVersion = meta.recipeEngineVersion
            st.serverFeatures = (meta.features ?? []).sorted()
            st.serverClockOffset = meta.serverTime.timeIntervalSince(now())
            try context.save()
            // A push that cannot finish (a refused request, a server error) never stops the
            // desktop's changes from arriving; its error is reported after the pull.
            var pushError: Error?
            do { report.pushed = try await push() } catch let e as BLError {
                switch e {
                case .sessionEnded, .foreignOrigin, .contractUnsupported: throw e
                default: pushError = e
                }
            }
            let pulled = try await pull()
            report.applied = pulled.applied
            report.pages = pulled.pages
            report.rebootstrapped = pulled.rebootstrapped
            // The restore check runs once per completed re-bootstrap (the flag survives an
            // interrupted one) and only for reasons that mean "the server's history was
            // replaced". Compaction and cursor corruption lose tombstones, not records.
            let check = st.needsFullCheck && BLRestore.isRestoreReason(st.lastRebuildReason)
            report.missingFound = try BLRestore.reconcile(context: context, fullCheck: check, now: now())
            st.needsFullCheck = false
            st.lastSyncAt = now()
            st.lastError = nil
            try context.save()
            if let cursor = st.cursor { try? await api.ack(deviceID: st.deviceID, cursor: cursor) }
            if let pushError { throw pushError }
        } catch let e as BLError {
            report.error = e
            recordError(e.errorDescription)
        } catch {
            report.error = .network(error.localizedDescription)
            recordError(error.localizedDescription)
        }
        return report
    }

    private func recordError(_ text: String?) {
        context.rollback()
        if let st = try? state() { st.lastError = text; try? context.save() }
    }

    // MARK: Pull

    func pull() async throws -> (applied: Int, pages: Int, rebootstrapped: Bool) {
        var applied = 0, pages = 0, rebootstrapped = false
        while true {
            let st = try state()
            let page: BLChangePage
            do {
                page = try await api.changes(cursor: st.cursor, limit: pageSize)
            } catch BLError.cursorExpired(let reason) {
                guard !rebootstrapped else { throw BLError.cursorExpired(reason: reason) }
                st.lastRebuildReason = reason
                st.lastRebuildAt = now()
                try resetServerCache()
                rebootstrapped = true
                continue
            } catch BLError.cursorInvalid {
                // A cursor of another workspace can only come from a bug; start over safely.
                guard !rebootstrapped else { throw BLError.cursorInvalid }
                st.lastRebuildReason = "cursor_invalid"
                st.lastRebuildAt = now()
                try resetServerCache()
                rebootstrapped = true
                continue
            }
            try apply(page)
            applied += page.changes.count
            pages += 1
            if !page.hasMore { return (applied, pages, rebootstrapped) }
        }
    }

    /// Applies one page and advances the cursor in a single save, or changes nothing.
    func apply(_ page: BLChangePage) throws {
        let st = try state()
        let (cursor, rev, bootstrapping) = (st.cursor, st.serverRev, st.bootstrapping)
        do {
            for change in page.changes { try applyChange(change) }
            st.cursor = page.nextCursor
            st.serverRev = page.serverRev
            st.bootstrapping = page.bootstrap && page.hasMore
            try beforePageSave?()
            try context.save()
        } catch {
            // `rollback()` neither removes the inserts (iOS 17) nor restores edits (every OS): a
            // later save would store the cursor of a page that was never applied and skip it.
            let pending = context.insertedModelsArray
            st.cursor = cursor; st.serverRev = rev; st.bootstrapping = bootstrapping
            context.discardFailedInserts(pending)
            throw error
        }
    }

    /// Forget every cached server entity (never local brews, pending registrations or the
    /// outbox) and bootstrap again from the start.
    func resetServerCache() throws {
        let saved = try state()
        let (cursor, bootstrapping, check, count) = (saved.cursor, saved.bootstrapping, saved.needsFullCheck, saved.rebootstrapCount)
        do {
            try context.delete(model: BLServerBrew.self)
            try context.delete(model: BLEquipment.self)
            try context.delete(model: BLRecipe.self)
            try context.delete(model: BLRecipeVersion.self)
            try context.delete(model: BLFavorite.self)
            try context.delete(model: BLCoffee.self, where: #Predicate<BLCoffee> { $0.isPendingLocal == false })
            try context.delete(model: BLRoaster.self, where: #Predicate<BLRoaster> { $0.isPendingLocal == false })
            try context.delete(model: BLBag.self, where: #Predicate<BLBag> { $0.isPendingLocal == false })
            let st = try state()
            st.cursor = nil
            st.bootstrapping = true
            st.needsFullCheck = true
            st.rebootstrapCount += 1
            try context.save()
        } catch {
            let pending = context.insertedModelsArray
            saved.cursor = cursor; saved.bootstrapping = bootstrapping
            saved.needsFullCheck = check; saved.rebootstrapCount = count
            context.discardFailedInserts(pending)
            throw error
        }
    }

    private func first<T: PersistentModel>(_ type: T.Type, _ predicate: Predicate<T>) throws -> T? {
        var d = FetchDescriptor<T>(predicate: predicate)
        d.fetchLimit = 1
        return try context.fetch(d).first
    }

    private func applyChange(_ c: BLChange) throws {
        let id = c.id.lowercased()
        if c.deleted {
            switch c.type {
            case "roaster": if let o = try first(BLRoaster.self, #Predicate { $0.id == id }) { context.delete(o) }
            case "coffee": if let o = try first(BLCoffee.self, #Predicate { $0.id == id }) { context.delete(o) }
            case "bag": if let o = try first(BLBag.self, #Predicate { $0.id == id }) { context.delete(o) }
            case "equipment": if let o = try first(BLEquipment.self, #Predicate { $0.id == id }) { context.delete(o) }
            case "recipe": if let o = try first(BLRecipe.self, #Predicate { $0.id == id }) { context.delete(o) }
            case "recipe_version": if let o = try first(BLRecipeVersion.self, #Predicate { $0.id == id }) { context.delete(o) }
            case "brew", "brew_observation":
                if let o = try first(BLServerBrew.self, #Predicate { $0.id == id }) { context.delete(o) }
                // Deleted on purpose on the server: our record stays, but it is not "lost".
                if let l = try first(BLLocalBrew.self, #Predicate { $0.id == id }) { l.serverDeleted = true; l.missingOnServer = false }
            case "recipe_favorite": if let o = try first(BLFavorite.self, #Predicate { $0.id == id }) { context.delete(o) }
            default: break // unknown types are ignored (forward compatible)
            }
            return
        }
        guard let data = c.data else { return }
        switch c.type {
        case "roaster":
            let d = try data.decode(BLRoasterData.self)
            let o = try first(BLRoaster.self, #Predicate { $0.id == id }) ?? insert(BLRoaster(id: id, rev: d.rev, name: d.name))
            o.rev = d.rev; o.name = d.name; o.country = d.country; o.archivedAt = d.archivedAt; o.isPendingLocal = false
        case "coffee":
            let d = try data.decode(BLCoffeeData.self)
            let o = try first(BLCoffee.self, #Predicate { $0.id == id }) ?? insert(BLCoffee(id: id, rev: d.rev, name: d.name))
            o.rev = d.rev; o.name = d.name; o.roasterID = d.roasterID?.lowercased(); o.country = d.country; o.region = d.region
            o.producer = d.producer; o.variety = d.variety; o.process = d.process; o.roastLevel = d.roastLevel
            o.personalNotes = d.personalNotes; o.tastingNotes = d.tastingNotes; o.isFavorite = d.isFavorite
            o.defaultRestDays = d.defaultRestDays; o.archivedAt = d.archivedAt
            o.preferredRecipeID = d.preferredRecipe?.recipeID.lowercased()
            o.preferredRecipeVersionID = d.preferredRecipe?.recipeVersionID?.lowercased()
            o.isPendingLocal = false
        case "bag":
            let d = try data.decode(BLBagData.self)
            let o = try first(BLBag.self, #Predicate { $0.id == id }) ?? insert(BLBag(id: id, rev: d.rev, coffeeID: d.coffeeID.lowercased(), status: d.status,
                                                                                         purchasedWeightMg: d.purchasedWeightMg, remainingMg: d.remainingMg))
            o.rev = d.rev; o.coffeeID = d.coffeeID.lowercased(); o.status = d.status; o.purchasedWeightMg = d.purchasedWeightMg
            o.remainingMg = d.remainingMg; o.purchasedOn = d.purchasedOn; o.roastDate = d.roastDate; o.openedOn = d.openedOn
            o.restDays = d.restDays; o.notes = d.notes; o.isPendingLocal = false
        case "equipment":
            let d = try data.decode(BLEquipmentData.self)
            let o = try first(BLEquipment.self, #Predicate { $0.id == id }) ?? insert(BLEquipment(id: id, rev: d.rev, category: d.category, name: d.name))
            o.rev = d.rev; o.category = d.category; o.name = [d.brand, d.name].compactMap { $0 }.joined(separator: " "); o.archivedAt = d.archivedAt
            if d.brand == nil { o.name = d.name }
        case "recipe":
            let d = try data.decode(BLRecipeData.self)
            let o = try first(BLRecipe.self, #Predicate { $0.id == id }) ?? insert(BLRecipe(id: id, rev: d.rev, name: d.name, method: d.method))
            o.rev = d.rev; o.name = d.name; o.method = d.method; o.coffeeID = d.coffeeID?.lowercased(); o.summary = d.description
            o.currentVersionID = d.currentVersionID?.lowercased(); o.archivedAt = d.archivedAt
        case "recipe_version":
            let d = try data.decode(BLRecipeVersionData.self)
            let o = try first(BLRecipeVersion.self, #Predicate { $0.id == id })
                ?? insert(BLRecipeVersion(id: id, rev: d.rev, recipeID: d.recipeID.lowercased(), versionNumber: d.versionNumber, doseMg: d.doseMg, waterMg: d.waterMg))
            o.rev = d.rev; o.recipeID = d.recipeID.lowercased(); o.versionNumber = d.versionNumber; o.doseMg = d.doseMg; o.waterMg = d.waterMg
            o.waterTempC = d.waterTempC; o.grindSetting = d.grindSetting; o.targetTimeS = d.targetTimeS; o.notes = d.notes
            o.stepsJSON = (try? JSONEncoder().encode(d.steps)) ?? Data()
        case "brew":
            let d = try data.decode(BLBrewData.self)
            let o = try serverBrew(id, rev: d.rev, type: "brew", status: d.status, origin: "desktop", brewedAt: d.brewedAt)
            o.status = d.status; o.coffeeID = d.coffeeID.lowercased(); o.bagID = d.bagID.lowercased(); o.recipeVersionID = d.recipeVersionID?.lowercased()
            o.method = d.method; o.doseMg = d.doseMg; o.waterMg = d.waterMg; o.brewTimeS = d.brewTimeS; o.grind = d.grindSetting
            o.brewedAt = d.brewedAt; o.enjoyment = d.review?.enjoyment; o.tags = d.review?.observedNotes ?? []; o.note = d.review?.notes
            o.rating5 = d.review?.rating5
            o.templateID = d.templateRun?.templateID
            try reconcileLocal(id: id, entityType: "brew", tags: o.tags, note: o.note, rating5: o.rating5)
        case "brew_observation":
            let d = try data.decode(BLObservationData.self)
            let o = try serverBrew(id, rev: d.rev, type: "brew_observation", status: d.stockStatus, origin: d.origin, brewedAt: d.brewedAt)
            o.status = d.stockStatus; o.origin = d.origin; o.coffeeID = d.coffeeID?.lowercased(); o.coffeeName = d.coffeeName
            o.bagID = d.bagID?.lowercased(); o.recipeVersionID = d.recipeVersionID?.lowercased(); o.templateID = d.templateID
            o.templateName = d.templateName; o.method = d.method; o.doseMg = d.doseMg; o.waterMg = d.waterMg; o.brewTimeS = d.brewTimeS
            o.grind = d.grindSetting ?? d.grindClicks.map { "\($0) klik" }; o.brewedAt = d.brewedAt; o.enjoyment = d.enjoyment
            o.rating5 = d.rating5; o.tags = d.tags; o.note = d.note; o.stockConflict = d.stockConflict
            o.resolvedBrewID = d.resolvedBrewID?.lowercased(); o.resolutionReason = d.resolutionReason
            o.sourceID = d.source?["source_id"]?.stringValue?.lowercased()
            try reconcileLocal(id: id, entityType: "brew_observation", tags: d.tags, note: d.note, rating5: d.rating5,
                               stockStatus: d.stockStatus)
        case "recipe_favorite":
            let d = try data.decode(BLFavoriteData.self)
            let o = try first(BLFavorite.self, #Predicate { $0.id == id }) ?? insert(BLFavorite(id: id, rev: d.rev))
            o.rev = d.rev; o.templateID = d.templateID; o.recipeID = d.recipeID?.lowercased()
        default:
            break
        }
    }

    private func insert<T: PersistentModel>(_ o: T) -> T { context.insert(o); return o }

    private func serverBrew(_ id: String, rev: Int, type: String, status: String, origin: String, brewedAt: Date) throws -> BLServerBrew {
        if let o = try first(BLServerBrew.self, #Predicate { $0.id == id }) {
            o.rev = rev; o.entityType = type
            return o
        }
        return insert(BLServerBrew(id: id, rev: rev, entityType: type, status: status, origin: origin, brewedAt: brewedAt))
    }

    /// The server's copy of a brew made here: learn the authoritative state and the review
    /// the server has (the next edit's base).
    ///
    /// A review field is adopted from the server only when the phone has not changed it since it
    /// last agreed with the server (three-way: our value equals the last known server value),
    /// nothing of ours is unsent, no conflict is open, and the server's history was not just
    /// replaced by a restore (then the phone's newer text is kept). Whatever the phone holds that
    /// the server lacks (stars that never left a 7D phone, text newer than a restored backup) is
    /// queued as an ordinary compare-and-set edit against the server's value, never overwritten.
    private func reconcileLocal(id: String, entityType: String, tags: [String], note: String?, rating5: Int?,
                                stockStatus: String? = nil) throws {
        guard let local = try first(BLLocalBrew.self, #Predicate { $0.id == id }) else { return }
        let st = try state()
        let unsent = [OperationState.pending.rawValue, OperationState.blocked.rawValue, OperationState.rejected.rawValue]
        let waiting = try context.fetch(FetchDescriptor<BLOperation>(predicate: #Predicate { $0.entityID == id && unsent.contains($0.state) }))
            .contains { $0.type == "review_brew" || $0.type == "complete_brew" }
        let restoring = st.needsFullCheck && BLRestore.isRestoreReason(st.lastRebuildReason)
        let stars = st.supportsRating5
        if !waiting, !local.hasReviewConflict, local.stateValue != .pending, !restoring {
            if local.tags == local.serverTags { local.tags = tags }
            if (local.note.isEmpty ? nil : local.note) == local.serverNote { local.note = note ?? "" }
            if stars, (local.rating5 == 0 ? nil : local.rating5) == local.serverRating5 { local.rating5 = rating5 ?? 0 }
        }
        local.serverEntityType = entityType
        local.serverTags = tags
        local.serverNote = note
        local.serverRating5 = rating5
        // It is on the server (again): nothing to reconcile.
        local.missingOnServer = false
        local.missingDetectedAt = nil
        if local.stateValue == .pending || local.stateValue == .rejected {
            // The operation's answer was lost but the server has the brew.
            local.state = (stockStatus == "pending" ? LocalBrewState.needsReconciliation : .synced).rawValue
        } else if local.stateValue == .needsReconciliation, let s = stockStatus, s.hasPrefix("resolved") {
            local.state = LocalBrewState.synced.rawValue
            local.outcomeCode = s
        }
        if !waiting, !local.hasReviewConflict, !local.serverDeleted,
           local.stateValue == .synced || local.stateValue == .needsReconciliation {
            try BLWriter(key: key, context: context).queueReviewDiff(local)
        }
    }

    // MARK: Push

    /// Sends due operations. Returns how many were answered.
    func push() async throws -> Int {
        var answered = 0
        while true {
            let batch = try nextBatch()
            if batch.isEmpty { try context.save(); return answered }
            let st = try state()
            let envelope = BLOperationBatch(deviceID: st.deviceID, deviceLabel: deviceLabel, operations: try batch.map { op in
                guard op.owner == key.directoryName else { throw WorkspaceError.ownerMismatch }
                guard let payload = op.payload else { throw BLError.decoding }
                return BLOperationEnvelope(opID: op.opID, type: op.type, payload: payload)
            })
            let result: BLOperationBatchResult
            do {
                result = try await api.operations(envelope)
            } catch BLError.invalidOperations(let indices, let code, let detail) {
                // The server validates the whole envelope before applying anything: nothing
                // was applied. Refuse exactly the operations it named; the others are sent
                // again (same op ids) in the next round.
                for i in indices where batch.indices.contains(i) {
                    refuseLocally(batch[i], code: code ?? "validation_error", detail: detail)
                    answered += 1
                }
                try context.save()
                continue
            } catch BLError.tooLarge where batch.count > 1 {
                // Over the request limit together: send them one at a time.
                soloNext.formUnion(batch.map(\.opID))
                continue
            } catch BLError.tooLarge {
                refuseLocally(batch[0], code: "too_large", detail: L10n.BeanLog.tooLarge)
                try context.save()
                answered += 1
                continue
            } catch let e as BLError {
                switch e {
                case .sessionEnded, .foreignOrigin:
                    throw e
                case .http(status: 422, _, _) where batch.count > 1:
                    // Refused as a request without naming an operation: find out which one
                    // by sending them alone; an unnamed refusal of one op is not a verdict on it.
                    soloNext.formUnion(batch.map(\.opID))
                    continue
                default:
                    // Lost connection, busy server, an unexpected answer: nothing is known
                    // about the outcome, so every operation stays pending with its op id and
                    // is resent after a bounded backoff (replay-safe).
                    for op in batch { schedule(op, retryAfter: e.retryAfter, code: e.isTransient ? "transport" : "server_error",
                                               detail: e.errorDescription) }
                    try context.save()
                    throw e
                }
            }
            let byID = Dictionary(result.results.map { ($0.opID.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
            for op in batch {
                guard let r = byID[op.opID] else { continue }
                try handle(r, for: op)
                answered += 1
            }
            try context.save()
            // Stop when this round made no progress (everything left is waiting).
            if batch.allSatisfy({ $0.stateValue == .pending }) { return answered }
        }
    }

    /// Due operations in creation order, a dependency always before its dependants; an
    /// operation whose dependency was refused is blocked instead of sent.
    /// Operations of a refused batch, sent one per batch until each has an answer.
    private var soloNext: Set<String> = []

    func nextBatch() throws -> [BLOperation] {
        let pendingRaw = OperationState.pending.rawValue
        var d = FetchDescriptor<BLOperation>(predicate: #Predicate { $0.state == pendingRaw }, sortBy: [SortDescriptor(\.seq)])
        d.fetchLimit = 500
        let pending = try context.fetch(d)
        let all = try context.fetch(FetchDescriptor<BLOperation>())
        let stateOf = Dictionary(all.map { ($0.opID, $0.stateValue) }, uniquingKeysWith: { a, _ in a })
        // `already_exists` means the entity is there (ours): dependants may go ahead.
        let exists = Set(all.filter { $0.stateValue == .conflict && $0.lastErrorCode == "already_exists" }.map(\.opID))
        var batch: [BLOperation] = []
        var inBatch = Set<String>()
        let t = now()
        for op in pending {
            if batch.count == BLContract.maxOperationsPerBatch { break }
            var ready = true
            for dep in op.dependsOn {
                switch stateOf[dep] {
                case .applied?, .recordedWithConflict?, nil: continue // nil: acknowledged and pruned
                case .pending? where inBatch.contains(dep): continue
                case .pending?: ready = false
                case .conflict? where exists.contains(dep): continue
                case .rejected?, .conflict?, .blocked?:
                    op.state = OperationState.blocked.rawValue
                    op.lastErrorCode = "dependency_failed"
                    op.lastErrorDetail = L10n.BeanLog.dependencyFailed
                    op.finishedAt = t
                    // The record it belongs to must show that too (never "pending" forever).
                    try applyOutcome(.refused(op, code: "dependency_failed", detail: L10n.BeanLog.dependencyFailed), for: op)
                    ready = false
                }
                if !ready { break }
            }
            guard ready, op.stateValue == .pending else { continue }
            if let at = op.nextAttemptAt, at > t { continue }
            if soloNext.contains(op.opID) {
                // Send alone (a dependency, if any, was answered or is sent alone first).
                if !batch.isEmpty { break }
                soloNext.remove(op.opID)
                return [op]
            }
            batch.append(op)
            inBatch.insert(op.opID)
        }
        return batch
    }

    /// Bounded exponential backoff: 5 s, 10 s, 20 s ... at most 30 min; never sooner than the
    /// server's `retry_after_s`.
    static func backoff(attempts: Int, retryAfter: Int?) -> TimeInterval {
        let exp = min(1800.0, 5.0 * pow(2.0, Double(max(0, attempts - 1))))
        return max(exp, Double(retryAfter ?? 0))
    }

    /// A permanent local refusal (the server named it invalid, or it can never be sent).
    private func refuseLocally(_ op: BLOperation, code: String, detail: String?) {
        op.state = OperationState.rejected.rawValue
        op.lastErrorCode = code
        op.lastErrorDetail = detail
        op.finishedAt = now()
        try? applyOutcome(.refused(op, code: code, detail: detail), for: op)
    }

    private func clearBackoff() throws {
        let p = OperationState.pending.rawValue
        for op in try context.fetch(FetchDescriptor<BLOperation>(predicate: #Predicate { $0.state == p })) { op.nextAttemptAt = nil }
        soloNext.removeAll()
    }

    private func schedule(_ op: BLOperation, retryAfter: Int?, code: String, detail: String?) {
        op.attempts += 1
        op.nextAttemptAt = now().addingTimeInterval(Self.backoff(attempts: op.attempts, retryAfter: retryAfter))
        op.lastErrorCode = code
        op.lastErrorDetail = detail
    }

    private func handle(_ r: BLOperationResult, for op: BLOperation) throws {
        op.resultJSON = try? BLJSON.encode(r.conflict ?? .null)
        switch r.outcome {
        case .retry:
            schedule(op, retryAfter: r.retryAfterS, code: r.error?.code ?? "retry", detail: r.error?.detail)
            if r.error?.code == "missing_dependency", op.attempts >= Self.maxMissingDependencyAttempts {
                // Something it refers to does not exist on the server (deleted on the desktop,
                // or never registered): report it instead of retrying forever.
                refuseLocally(op, code: "missing_dependency", detail: r.error?.detail)
            }
            return
        case .applied: op.state = OperationState.applied.rawValue
        case .recordedWithConflict: op.state = OperationState.recordedWithConflict.rawValue
        case .conflict: op.state = OperationState.conflict.rawValue
        case .rejected: op.state = OperationState.rejected.rawValue
        }
        op.finishedAt = now()
        op.lastErrorCode = r.error?.fieldCodes.first(where: { $0 == "date_in_future" })
            ?? r.error?.code ?? r.conflict?["code"]?.stringValue ?? r.conflict?["type"]?.stringValue
        op.lastErrorDetail = r.error?.detail
        try applyOutcome(r, for: op)
    }

    /// What an answer means for the local record it belongs to.
    private func applyOutcome(_ r: BLOperationResult, for op: BLOperation) throws {
        guard let entity = op.entityID else { return }
        switch op.type {
        case "complete_brew":
            guard let local = try first(BLLocalBrew.self, #Predicate { $0.id == entity }) else { return }
            local.outcomeCode = op.lastErrorCode
            local.outcomeDetail = op.lastErrorDetail
            switch r.outcome {
            case .applied:
                local.state = LocalBrewState.synced.rawValue
                local.serverEntityType = r.entity?.type
                local.serverTags = local.tags
                local.serverNote = local.note.isEmpty ? nil : local.note
                local.serverRating5 = op.payload?["review"]?["rating_5"]?.intValue
            case .recordedWithConflict:
                local.state = LocalBrewState.needsReconciliation.rawValue
                local.serverEntityType = r.entity?.type ?? "brew_observation"
                local.conflictJSON = try? BLJSON.encode(r.conflict ?? .null)
                local.serverTags = local.tags
                local.serverNote = local.note.isEmpty ? nil : local.note
                local.serverRating5 = op.payload?["review"]?["rating_5"]?.intValue
            case .conflict where r.conflict?["code"]?.stringValue == "already_exists" || op.lastErrorCode == "already_exists":
                // The server already has this brew id: it is ours (same public id). The feed
                // carries its authoritative state; never resend it as a second brew.
                local.state = LocalBrewState.synced.rawValue
            case .conflict, .rejected:
                local.state = LocalBrewState.rejected.rawValue
            case .retry:
                break
            }
        case "review_brew":
            guard let local = try first(BLLocalBrew.self, #Predicate { $0.id == entity }) else { return }
            let sent = op.payload?["review"]
            switch r.outcome {
            case .applied:
                if let tags = sent?["observed_notes"], case .array(let a) = tags { local.serverTags = a.compactMap(\.stringValue) }
                if let n = sent?["notes"] { local.serverNote = n.stringValue }
                if let r = sent?["rating_5"] { local.serverRating5 = r.intValue }
            case .conflict:
                // A concurrent change of the same field: nothing was applied. The user's text
                // stays exactly as typed; the server's current value is kept for the choice.
                local.reviewConflictJSON = try? BLJSON.encode(r.conflict ?? .null)
            default:
                local.outcomeDetail = op.lastErrorDetail
            }
        case "register_coffee":
            if r.outcome == .applied, let c = try first(BLCoffee.self, #Predicate { $0.id == entity }) { c.isPendingLocal = false }
        case "register_bag":
            // Stays "waiting for the server" until the feed brings the bag with its balance.
            break
        default:
            break
        }
    }

    // MARK: Queries for the UI

    func pendingCount() -> Int {
        let p = OperationState.pending.rawValue
        return (try? context.fetchCount(FetchDescriptor<BLOperation>(predicate: #Predicate { $0.state == p }))) ?? 0
    }
}
