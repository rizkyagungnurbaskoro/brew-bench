import Foundation
import SwiftData

/// What the brew screen hands over for a BeanLog-connected brew.
struct ConnectedBrewDraft {
    var coffeeID: String
    var coffeeName: String
    var bagID: String?
    var bagLabel: String?
    /// `template` or `saved`.
    var recipeKind: String
    var templateID: String?
    var recipeName: String
    var recipeVersionID: String?
    var engineVersion: Int?
    var templateRun: JSONValue?
    var method: String?
    var brewedAt: Date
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
    var rating5: Int
    var tags: [String]
    var note: String
}

/// Writes local records together with their outbox operation. Each public method performs
/// exactly one `save()`: the local change and its operation are durable together, or neither
/// is (the context is rolled back and the error is thrown to the caller, who keeps the draft).
@MainActor
struct BLWriter {
    let key: WorkspaceKey
    let context: ModelContext
    /// Test seam: called before the save; throwing simulates a full disk or a store error.
    var beforeSave: (() throws -> Void)? = nil

    static func newID() -> String { UUID().uuidString.lowercased() }

    /// User text as BeanLog can store it: NUL characters (never meaningful, refused by the
    /// server for the whole batch) are removed, surrounding whitespace trimmed.
    static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{0}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func clean(_ tags: [String]) -> [String] { tags.map { clean($0) }.filter { !$0.isEmpty } }

    func state() throws -> BLSyncState {
        if let s = try context.fetch(FetchDescriptor<BLSyncState>()).first {
            guard s.owner == key.directoryName else { throw WorkspaceError.ownerMismatch }
            return s
        }
        let s = BLSyncState(owner: key.directoryName)
        context.insert(s)
        return s
    }

    func enqueue(_ type: String, _ payload: JSONValue, entityID: String?, dependsOn: [String]) throws -> BLOperation {
        let st = try state()
        let op = BLOperation(opID: Self.newID(), seq: st.nextSeq, type: type, payloadJSON: try BLJSON.encode(payload),
                             owner: key.directoryName, entityID: entityID, dependsOn: dependsOn)
        st.nextSeq += 1
        context.insert(op)
        return op
    }

    func commit() throws {
        do {
            try beforeSave?()
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// The registration operation that creates `entityID`, unless the server confirmed it.
    /// A refused registration is returned too: whatever depends on it is then blocked and
    /// explained instead of being retried against an entity that will never exist.
    func pendingRegistration(of entityID: String) throws -> String? {
        let done = [OperationState.applied.rawValue, OperationState.recordedWithConflict.rawValue]
        let ops = try context.fetch(FetchDescriptor<BLOperation>(predicate: #Predicate { !done.contains($0.state) }))
        for op in ops.sorted(by: { $0.seq > $1.seq }) where op.type == "register_coffee" || op.type == "register_bag" {
            if op.entityID == entityID { return op.opID }
            if op.type == "register_coffee", op.payload?["bag"]?["id"]?.stringValue == entityID { return op.opID }
            if op.type == "register_coffee", op.payload?["roaster"]?["create"]?["id"]?.stringValue == entityID { return op.opID }
        }
        return nil
    }

    // MARK: Brews

    @discardableResult
    func recordBrew(_ draft: ConnectedBrewDraft) throws -> BLLocalBrew {
        var d = draft
        d.tags = Self.clean(d.tags)
        d.note = Self.clean(d.note)
        let brewID = Self.newID()
        var payload: [String: JSONValue] = [
            "brew_id": .string(brewID),
            "coffee_id": .string(d.coffeeID),
            "brewed_at": .string(BLJSON.formatDate(d.brewedAt)),
            "dose_mg": .int(d.doseMg),
        ]
        if let bag = d.bagID { payload["bag_id"] = .string(bag) }
        if let v = d.recipeVersionID { payload["recipe_version_id"] = .string(v) }
        if let run = d.templateRun { payload["template"] = run }
        if let m = d.method { payload["method"] = .string(m) }
        if let w = d.waterMg { payload["water_mg"] = .int(w) }
        if let t = d.waterTempC { payload["water_temp_c"] = .int(t) }
        if d.clicks > 0 { payload["grind_clicks"] = .int(d.clicks) }
        if d.seconds > 0 { payload["brew_time_s"] = .int(d.seconds) }
        if let g = d.grinderID { payload["grinder_id"] = .string(g) }
        if let b = d.brewerID { payload["brewer_id"] = .string(b) }
        // Quick review: tags, note and, on servers that store it, Brew Bench's own 1-5
        // stars as `rating_5` (never converted to BeanLog's 1-10 enjoyment).
        let note = d.note
        let stars = (1...5).contains(d.rating5) ? d.rating5 : 0
        if let review = Self.reviewPayload(tags: d.tags, note: note, stars: stars, sendStars: try state().supportsRating5) {
            payload["review"] = review
        }

        var deps: [String] = []
        if let c = try pendingRegistration(of: d.coffeeID) { deps.append(c) }
        if let bag = d.bagID, let b = try pendingRegistration(of: bag), !deps.contains(b) { deps.append(b) }
        let op = try enqueue("complete_brew", .object(payload), entityID: brewID, dependsOn: deps)

        let local = BLLocalBrew(id: brewID, opID: op.opID, brewedAt: d.brewedAt, coffeeID: d.coffeeID, coffeeName: d.coffeeName,
                                recipeKind: d.recipeKind, recipeName: d.recipeName, doseMg: d.doseMg, ratio: d.ratio,
                                clicks: d.clicks, seconds: d.seconds)
        local.bagID = d.bagID; local.bagLabel = d.bagLabel; local.templateID = d.templateID
        local.recipeVersionID = d.recipeVersionID; local.engineVersion = d.engineVersion
        local.templateRunJSON = try d.templateRun.map { try BLJSON.encode($0) }
        local.waterTempC = d.waterTempC; local.waterMg = d.waterMg
        local.grinderID = d.grinderID; local.grinderName = d.grinderName; local.brewerID = d.brewerID; local.brewerName = d.brewerName
        local.rating5 = d.rating5; local.tags = d.tags; local.note = note
        context.insert(local)
        try commit()
        return local
    }

    /// The quick review of a `complete_brew` (nil when there is nothing to send). Stars go
    /// only to servers listing `review_rating_5`; 0 means unrated and is not sent.
    static func reviewPayload(tags: [String], note: String, stars: Int, sendStars: Bool) -> JSONValue? {
        var review: [String: JSONValue] = [:]
        if !tags.isEmpty { review["observed_notes"] = .array(tags.map(JSONValue.string)) }
        if !note.isEmpty { review["notes"] = .string(note) }
        if sendStars, (1...5).contains(stars) { review["rating_5"] = .int(stars) }
        return review.isEmpty ? nil : .object(review)
    }

    /// Brew Bench 1-5 stars (0 = unrated). Sent as `rating_5` with a compare-and-set base when
    /// the server stores them (Phase 7E); otherwise kept on the device only. Never converted.
    func setRating(_ local: BLLocalBrew, stars: Int) throws {
        try editReview(local, tags: local.tags, note: local.note, stars: stars)
    }

    /// Queue a review edit with a per-field compare-and-set base: the server's last-known
    /// values. Own queued edits chain (the previous edit's values become the next base).
    /// `stars` nil leaves the rating as it is.
    func editReview(_ local: BLLocalBrew, tags rawTags: [String], note rawNote: String, stars rawStars: Int? = nil) throws {
        local.tags = Self.clean(rawTags)
        local.note = Self.clean(rawNote)
        if let rawStars { local.rating5 = min(5, max(0, rawStars)) }
        try queueReviewDiff(local)
        try commit()
    }

    /// Queues one compare-and-set `review_brew` for whatever the phone holds that the server (or
    /// the queue ahead of it) does not: tags, note and, when the server stores them, stars. The
    /// base is the value the server is known to have, chained across queued edits. Does not save.
    func queueReviewDiff(_ local: BLLocalBrew) throws {
        var review: [String: JSONValue] = [:]
        var base: [String: JSONValue] = [:]
        let (baseTags, baseNote, baseStars) = try queuedReviewBase(local)
        if local.tags != baseTags {
            review["observed_notes"] = .array(local.tags.map(JSONValue.string))
            base["observed_notes"] = .array(baseTags.map(JSONValue.string))
        }
        if (local.note.isEmpty ? nil : local.note) != baseNote {
            review["notes"] = local.note.isEmpty ? .null : .string(local.note)
            base["notes"] = .optional(baseNote)
        }
        let wanted: Int? = local.rating5 == 0 ? nil : local.rating5
        if try state().supportsRating5, wanted != baseStars {
            review["rating_5"] = wanted.map(JSONValue.int) ?? .null
            base["rating_5"] = baseStars.map(JSONValue.int) ?? .null
        }
        if !review.isEmpty {
            _ = try enqueue("review_brew", .object(["brew_id": .string(local.id), "review": .object(review), "base": .object(base)]),
                            entityID: local.id, dependsOn: [local.opID])
        }
    }

    /// The base for a new review edit: the newest queued (unanswered) edit's values, else the
    /// values the server is known to have.
    private func queuedReviewBase(_ local: BLLocalBrew) throws -> ([String], String?, Int?) {
        var tags = local.serverTags
        var note = local.serverNote
        var stars = local.serverRating5
        let id = local.id
        let p = OperationState.pending.rawValue
        let ops = try context.fetch(FetchDescriptor<BLOperation>(predicate: #Predicate { $0.entityID == id && $0.state == p },
                                                                 sortBy: [SortDescriptor(\.seq)]))
        for op in ops {
            if op.type == "complete_brew", let r = op.payload?["review"] {
                if case .array(let a)? = r["observed_notes"] { tags = a.compactMap(\.stringValue) } else { tags = [] }
                note = r["notes"]?.stringValue
                stars = r["rating_5"]?.intValue
            } else if op.type == "complete_brew" {
                tags = []; note = nil; stars = nil
            } else if op.type == "review_brew", let r = op.payload?["review"] {
                if case .array(let a)? = r["observed_notes"] { tags = a.compactMap(\.stringValue) }
                if let n = r["notes"] { note = n.stringValue }
                if let v = r["rating_5"] { stars = v.intValue }
            }
        }
        return (tags, note, stars)
    }

    /// Explicit resolution of a review conflict. `keepMine` re-sends the user's text with the
    /// server's current value as base; otherwise the BeanLog value is adopted and the user's
    /// text is kept in `discardedNote` (never destroyed).
    func resolveReviewConflict(_ local: BLLocalBrew, keepMine: Bool) throws {
        guard let data = local.reviewConflictJSON, let conflict = try? BLJSON.decoder.decode(JSONValue.self, from: data) else { return }
        let current = conflict["current"]
        if case .array(let a)? = current?["observed_notes"] { local.serverTags = a.compactMap(\.stringValue) }
        if let n = current?["notes"] { local.serverNote = n.stringValue }
        if let r = current?["rating_5"] { local.serverRating5 = r.intValue }
        local.reviewConflictJSON = nil
        if keepMine {
            try editReview(local, tags: local.tags, note: local.note, stars: local.rating5)
        } else {
            // The phone's text is always kept when it differs from what is adopted.
            let adopted = local.serverNote ?? ""
            if !local.note.isEmpty, local.note != adopted { local.discardedNote = local.note }
            if !local.tags.isEmpty, local.tags != local.serverTags {
                let lost = local.tags.filter { !local.serverTags.contains($0) }.joined(separator: ", ")
                if !lost.isEmpty { local.discardedNote = [local.discardedNote, "Tag: " + lost].compactMap { $0 }.joined(separator: "\n") }
            }
            local.note = local.serverNote ?? ""
            local.tags = local.serverTags
            if current?["rating_5"] != nil { local.rating5 = local.serverRating5 ?? 0 }
            try commit()
        }
    }

    /// A brew refused as dated in the future: keep it, correct the time and send it again as
    /// a new operation (the refused one stays in the outbox history; the brew id is kept).
    /// With `withoutBag` (the bag no longer exists on the server) the brew is sent without
    /// stock tracking; the user chose that explicitly. The time is corrected with the server's
    /// clock offset, so a wrong device clock does not refuse it again.
    func resendWithCurrentTime(_ local: BLLocalBrew, now: Date? = nil, withoutBag: Bool = false) throws {
        guard local.stateValue == .rejected, let oldID = Optional(local.opID),
              let old = try context.fetch(FetchDescriptor<BLOperation>(predicate: #Predicate { $0.opID == oldID })).first,
              case .object(var payload)? = old.payload else { return }
        let offset = (try? context.fetch(FetchDescriptor<BLSyncState>()).first?.serverClockOffset) ?? 0
        let at = now ?? Date().addingTimeInterval(offset)
        let brewedAt = old.lastErrorCode == "date_in_future" ? at : local.brewedAt
        payload["brewed_at"] = .string(BLJSON.formatDate(brewedAt))
        // Review edits queued behind the refused operation were never sent: the resend
        // carries the current text, and those edits are retired.
        if let review = Self.reviewPayload(tags: local.tags, note: local.note, stars: local.rating5,
                                           sendStars: try state().supportsRating5) {
            payload["review"] = review
        } else { payload.removeValue(forKey: "review") }
        if withoutBag { payload.removeValue(forKey: "bag_id"); local.bagID = nil }
        let blocked = OperationState.blocked.rawValue
        for dependant in try context.fetch(FetchDescriptor<BLOperation>(predicate: #Predicate { $0.state == blocked }))
        where dependant.type == "review_brew" && dependant.entityID == local.id {
            dependant.lastErrorCode = "superseded"
        }
        let op = try enqueue("complete_brew", .object(payload), entityID: local.id, dependsOn: old.dependsOn)
        local.brewedAt = brewedAt
        local.opID = op.opID
        local.state = LocalBrewState.pending.rawValue
        local.outcomeCode = nil
        local.outcomeDetail = nil
        try commit()
    }

    // MARK: Coffees and bags

    struct NewBag {
        var weightG: Int
        var roastDate: Date?
    }

    @discardableResult
    func registerCoffee(name rawName: String, roasterID: String?, newRoasterName rawRoaster: String?, tastingNotes rawNotes: [String],
                        bag: NewBag?) throws -> BLCoffee {
        let name = Self.clean(rawName)
        let newRoasterName = rawRoaster.map { Self.clean($0) }
        let tastingNotes = Self.clean(rawNotes)
        let coffeeID = Self.newID()
        var payload: [String: JSONValue] = ["coffee_id": .string(coffeeID), "name": .string(name)]
        var deps: [String] = []
        if let roasterID {
            payload["roaster"] = .object(["id": .string(roasterID)])
            if let r = try pendingRegistration(of: roasterID) { deps.append(r) }
        } else if let newRoasterName, !newRoasterName.isEmpty {
            let rid = Self.newID()
            payload["roaster"] = .object(["create": .object(["id": .string(rid), "name": .string(newRoasterName)])])
            let roaster = BLRoaster(id: rid, rev: 0, name: newRoasterName)
            roaster.isPendingLocal = true
            context.insert(roaster)
        }
        if !tastingNotes.isEmpty { payload["tasting_notes"] = .array(tastingNotes.map(JSONValue.string)) }
        let coffee = BLCoffee(id: coffeeID, rev: 0, name: name)
        coffee.roasterID = roasterID
        coffee.tastingNotes = tastingNotes
        coffee.isPendingLocal = true
        context.insert(coffee)
        if let bag {
            let bagID = Self.newID()
            payload["bag"] = bagPayload(id: bagID, bag)
            context.insert(pendingBag(id: bagID, coffeeID: coffeeID, bag))
        }
        _ = try enqueue("register_coffee", .object(payload), entityID: coffeeID, dependsOn: deps)
        try commit()
        return coffee
    }

    @discardableResult
    func registerBag(coffeeID: String, _ bag: NewBag) throws -> BLBag {
        let bagID = Self.newID()
        var deps: [String] = []
        if let c = try pendingRegistration(of: coffeeID) { deps.append(c) }
        _ = try enqueue("register_bag", .object(["coffee_id": .string(coffeeID), "bag": bagPayload(id: bagID, bag)]),
                        entityID: bagID, dependsOn: deps)
        let b = pendingBag(id: bagID, coffeeID: coffeeID, bag)
        context.insert(b)
        try commit()
        return b
    }

    private func bagPayload(id: String, _ bag: NewBag) -> JSONValue {
        var b: [String: JSONValue] = ["id": .string(id), "purchased_weight_mg": .int(bag.weightG * 1000)]
        if let d = bag.roastDate, let text = DateOnly.string(d) { b["roast_date"] = .string(text) }
        return .object(b)
    }

    private func pendingBag(id: String, coffeeID: String, _ bag: NewBag) -> BLBag {
        // Not stock: the server has not confirmed this bag; the shelf labels it as pending.
        let b = BLBag(id: id, rev: 0, coffeeID: coffeeID, status: "active", purchasedWeightMg: bag.weightG * 1000, remainingMg: 0)
        b.roastDate = DateOnly.string(bag.roastDate)
        b.isPendingLocal = true
        return b
    }

    // MARK: Selection

    func select(coffeeID: String?, bagID: String?) throws {
        let st = try state()
        st.selectedCoffeeID = coffeeID
        st.selectedBagID = bagID
        try commit()
    }
}

/// Stock as the shelf shows it: the server-confirmed balance and the local, unconfirmed use.
enum BLStock {
    struct View: Equatable {
        /// False for a bag registered here and not yet in the server's feed: no stock claim.
        var confirmed: Bool
        var confirmedMg: Int
        var pendingMg: Int
        var pendingBrews: Int
        var estimateMg: Int { confirmedMg - pendingMg }
        var mightNotCover: Bool { confirmed && estimateMg < 0 }
    }

    @MainActor
    static func view(for bag: BLBag, localBrews: [BLLocalBrew]) -> View {
        let pending = localBrews.filter { $0.bagID == bag.id && $0.stateValue == .pending }
        return View(confirmed: !bag.isPendingLocal, confirmedMg: bag.isPendingLocal ? 0 : bag.remainingMg,
                    pendingMg: pending.reduce(0) { $0 + $1.doseMg }, pendingBrews: pending.count)
    }

    static func grams(_ mg: Int) -> String {
        let g = Double(mg) / 1000
        return g == g.rounded() ? "\(Int(g)) g" : String(format: "%.1f g", g)
    }
}
