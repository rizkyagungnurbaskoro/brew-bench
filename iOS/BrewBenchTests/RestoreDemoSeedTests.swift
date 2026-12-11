import XCTest
import SwiftData
@testable import BrewBench

/// Visual-inspection helper, skipped unless `SEED_RESTORE_DEMO=1`: writes a SYNTHETIC workspace
/// into the simulator app's own container in the state a restored server leaves it in (brews
/// and registrations acknowledged earlier, now missing), so `RestoreScreenshotUITests` can
/// screenshot the real screens. Never touches the legacy store.
@MainActor
final class RestoreDemoSeedTests: XCTestCase {
    func testSeedRestoreDemoWorkspace() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["SEED_RESTORE_DEMO"] != "1", "restore demo seed not requested")
        let key = WorkspaceKey(server: "https://beanlog.demo", accountID: "acc-demo", workspaceID: "ws-demo")
        try? WorkspaceDirectory.delete(key)
        let container = try WorkspaceDirectory.openContainer(for: key)
        let ctx = container.mainContext
        let w = BLWriter(key: key, context: ctx)
        let coffee = BLCoffee(id: "c-demo", rev: 2, name: "Gesha Sintetis"); ctx.insert(coffee)
        let bag = BLBag(id: "b-demo", rev: 2, coffeeID: "c-demo", status: "active", purchasedWeightMg: 250_000, remainingMg: 250_000); ctx.insert(bag)
        let st = BLSyncState(owner: key.directoryName, deviceID: "device-demo")
        st.bootstrapping = false; st.lastRebuildReason = "epoch_changed"; st.serverFeatures = ["review_rating_5"]; ctx.insert(st)
        try ctx.save()
        func draft(_ note: String, dose: Int, stars: Int, grinder: String? = nil) -> ConnectedBrewDraft {
            ConnectedBrewDraft(coffeeID: "c-demo", coffeeName: "Gesha Sintetis", bagID: "b-demo", bagLabel: "Bag 250 g", recipeKind: "template",
                               templateID: "hoffmann", recipeName: "Hoffmann V60", recipeVersionID: nil, engineVersion: 1, templateRun: nil,
                               method: "pour_over", brewedAt: Date().addingTimeInterval(-7200), doseMg: dose, ratio: 16.7, clicks: 24, seconds: 180,
                               waterTempC: 94, waterMg: 300_000, grinderID: grinder, grinderName: grinder == nil ? nil : "Grinder baru",
                               brewerID: nil, brewerName: nil, rating5: stars, tags: ["Manis"], note: note)
        }
        let a = try w.recordBrew(draft("setelah cadangan", dose: 20_000, stars: 4))
        let b = try w.recordBrew(draft("pakai grinder baru", dose: 18_000, stars: 5, grinder: "g-baru"))
        for l in [a, b] {
            l.state = LocalBrewState.synced.rawValue; l.serverEntityType = "brew"
            let op = try XCTUnwrap(try ctx.fetch(FetchDescriptor<BLOperation>()).first { $0.opID == l.opID })
            op.state = OperationState.applied.rawValue
            l.missingOnServer = true; l.missingDetectedAt = Date()
        }
        // A coffee registered on the phone earlier that the restored server does not have.
        let reg = BLOperation(opID: "op-reg-demo", seq: 99, type: "register_coffee",
                              payloadJSON: Data(#"{"coffee_id":"c-lost","name":"Kopi dari HP","tasting_notes":["plum"]}"#.utf8),
                              owner: key.directoryName, entityID: "c-lost", dependsOn: [])
        reg.state = OperationState.applied.rawValue; reg.missingOnServer = true
        ctx.insert(reg)
        try ctx.save()
        let registry = WorkspaceRegistry()
        registry.remember(WorkspaceRecord(key: key, email: "demo@beanlog.test", displayName: "Akun demo", workspaceName: "Demo", lastSignedInAt: Date()))
        registry.active = key
    }
}
