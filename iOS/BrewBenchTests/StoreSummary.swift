import Foundation
import SwiftData
@testable import BrewBench

/// A schema-independent summary of a workspace store, limited to fields that exist in both the
/// Phase 7D and the Phase 7E models. Used to prove a 7D store survives the 7E upgrade unchanged.
@MainActor
enum StoreSummary {
    static func make(_ c: ModelContext) throws -> [String: Any] {
        func b64(_ d: Data?) -> String { d?.base64EncodedString() ?? "" }
        func iso(_ d: Date?) -> String { d.map { String(Int($0.timeIntervalSince1970)) } ?? "" }
        var out: [String: Any] = [:]
        out["roasters"] = try c.fetch(FetchDescriptor<BLRoaster>()).sorted { $0.id < $1.id }.map {
            ["id": $0.id, "rev": $0.rev, "name": $0.name, "pending": $0.isPendingLocal] as [String: Any] }
        out["coffees"] = try c.fetch(FetchDescriptor<BLCoffee>()).sorted { $0.id < $1.id }.map {
            ["id": $0.id, "rev": $0.rev, "name": $0.name, "roaster": $0.roasterID ?? "", "notes": $0.tastingNotes,
             "fav": $0.isFavorite, "pending": $0.isPendingLocal, "personal": $0.personalNotes ?? ""] as [String: Any] }
        out["bags"] = try c.fetch(FetchDescriptor<BLBag>()).sorted { $0.id < $1.id }.map {
            ["id": $0.id, "rev": $0.rev, "coffee": $0.coffeeID, "status": $0.status, "purchased": $0.purchasedWeightMg,
             "remaining": $0.remainingMg, "pending": $0.isPendingLocal, "roast": $0.roastDate ?? ""] as [String: Any] }
        out["serverBrews"] = try c.fetch(FetchDescriptor<BLServerBrew>()).sorted { $0.id < $1.id }.map {
            ["id": $0.id, "rev": $0.rev, "type": $0.entityType, "status": $0.status, "origin": $0.origin, "coffee": $0.coffeeID ?? "",
             "bag": $0.bagID ?? "", "dose": $0.doseMg ?? -1, "enjoyment": $0.enjoyment ?? -1, "rating5": $0.rating5 ?? -1,
             "tags": $0.tags, "note": $0.note ?? "", "source": $0.sourceID ?? "", "at": iso($0.brewedAt)] as [String: Any] }
        out["localBrews"] = try c.fetch(FetchDescriptor<BLLocalBrew>()).sorted { $0.id < $1.id }.map {
            ["id": $0.id, "op": $0.opID, "state": $0.state, "coffee": $0.coffeeID, "bag": $0.bagID ?? "", "dose": $0.doseMg,
             "rating5": $0.rating5, "tags": $0.tags, "note": $0.note, "serverTags": $0.serverTags, "serverNote": $0.serverNote ?? "",
             "outcome": $0.outcomeCode ?? "", "conflict": b64($0.conflictJSON), "reviewConflict": b64($0.reviewConflictJSON),
             "discarded": $0.discardedNote ?? "", "run": b64($0.templateRunJSON), "seconds": $0.seconds, "clicks": $0.clicks,
             "at": iso($0.brewedAt), "template": $0.templateID ?? "", "serverType": $0.serverEntityType ?? ""] as [String: Any] }
        out["operations"] = try c.fetch(FetchDescriptor<BLOperation>()).sorted { $0.opID < $1.opID }.map {
            ["op": $0.opID, "seq": $0.seq, "type": $0.type, "state": $0.state, "owner": $0.owner, "entity": $0.entityID ?? "",
             "deps": $0.dependsOn, "attempts": $0.attempts, "payload": b64($0.payloadJSON), "error": $0.lastErrorCode ?? "",
             "result": b64($0.resultJSON)] as [String: Any] }
        out["syncState"] = try c.fetch(FetchDescriptor<BLSyncState>()).map {
            ["owner": $0.owner, "device": $0.deviceID, "cursor": $0.cursor ?? "", "bootstrapping": $0.bootstrapping,
             "serverRev": $0.serverRev, "nextSeq": $0.nextSeq, "templates": $0.registryTemplateIDs, "coffee": $0.selectedCoffeeID ?? "",
             "bag": $0.selectedBagID ?? "", "rebootstraps": $0.rebootstrapCount] as [String: Any] }
        return out
    }
}
