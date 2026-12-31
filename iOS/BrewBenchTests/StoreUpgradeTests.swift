import XCTest
import SwiftData
@testable import BrewBench

/// A workspace store written by the real Phase 7D build (synthetic data, generated once and
/// kept as a fixture: `Resources/ws7d_*`) is opened by the Phase 7E schema. Everything must
/// survive unchanged, the new fields must take their defaults, and sync must keep working.
@MainActor
final class StoreUpgradeTests: XCTestCase {
    private let key = WorkspaceKey(server: "https://beanlog.fixture", accountID: "acc-7d", workspaceID: "ws-7d")

    private func fixtureBase() throws -> URL {
        let bundle = Bundle(for: StoreUpgradeTests.self)
        func res(_ name: String, _ ext: String) throws -> URL {
            try XCTUnwrap(bundle.url(forResource: name, withExtension: ext), "\(name).\(ext) missing from the test bundle")
        }
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("ws7d-\(UUID().uuidString)")
        let dir = base.appendingPathComponent("BeanLog/v1/\(key.directoryName)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: try res("ws7d_workspace", "store"), to: dir.appendingPathComponent("workspace.store"))
        try FileManager.default.copyItem(at: try res("ws7d_owner", "json"), to: dir.appendingPathComponent("owner.json"))
        return base
    }

    private func expected() throws -> NSDictionary {
        let url = try XCTUnwrap(Bundle(for: StoreUpgradeTests.self).url(forResource: "ws7d_expected", withExtension: "json"))
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? NSDictionary)
    }

    func testPhase7DStoreSurvivesTheUpgradeUnchanged() async throws {
        let base = try fixtureBase()
        defer { try? FileManager.default.removeItem(at: base) }
        let want = try expected()
        // Sanity: the fixture really is a populated 7D store.
        XCTAssertEqual((want["localBrews"] as? [Any])?.count, 5)
        XCTAssertEqual((want["operations"] as? [Any])?.count, 7)

        for pass in 1...2 { // the second open proves the migrated store reopens cleanly
            let container = try WorkspaceDirectory.openContainer(for: key, base: base)
            let ctx = container.mainContext
            let got = NSDictionary(dictionary: try StoreSummary.make(ctx))
            for k in want.allKeys as! [String] {
                XCTAssertEqual(got[k] as? NSObject, want[k] as? NSObject, "pass \(pass): \(k) changed in the upgrade")
            }
            // New 7E fields take their defaults on every existing row.
            for l in try ctx.fetch(FetchDescriptor<BLLocalBrew>()) {
                XCTAssertFalse(l.missingOnServer); XCTAssertNil(l.missingDetectedAt); XCTAssertNil(l.restoreResolution)
                XCTAssertFalse(l.serverDeleted); XCTAssertNil(l.serverRating5)
            }
            for o in try ctx.fetch(FetchDescriptor<BLOperation>()) { XCTAssertFalse(o.missingOnServer); XCTAssertNil(o.reconciliation) }
            let st = try XCTUnwrap(try ctx.fetch(FetchDescriptor<BLSyncState>()).first)
            XCTAssertTrue(st.serverFeatures.isEmpty); XCTAssertNil(st.lastRebuildReason); XCTAssertFalse(st.needsFullCheck)
        }
    }

    func testUpgradedStoreKeepsSyncingWithTheSameOperationIDs() async throws {
        let base = try fixtureBase()
        defer { try? FileManager.default.removeItem(at: base) }
        let container = try WorkspaceDirectory.openContainer(for: key, base: base)
        let ctx = container.mainContext
        let pending = try ctx.fetch(FetchDescriptor<BLOperation>()).filter { $0.stateValue == .pending }
        XCTAssertEqual(pending.count, 3, "one unsent brew, one queued review edit, one coffee registration made by the 7D build")
        let ids = Set(pending.map(\.opID))
        let maxSeq = try ctx.fetch(FetchDescriptor<BLOperation>()).map(\.seq).max() ?? 0
        let api = StubSyncAPI()
        api.workspaceID = "ws-7d"
        let sync = BLSyncCoordinator(key: key, context: ctx, api: api)
        let report = await sync.sync(force: true)
        XCTAssertNil(report.error)
        XCTAssertEqual(Set(api.sent.map(\.opID)), ids, "exactly the operations queued by the 7D build are sent, with their original ids")
        // A new write after the upgrade continues the outbox sequence.
        let w = BLWriter(key: key, context: ctx)
        let l = try XCTUnwrap(try ctx.fetch(FetchDescriptor<BLLocalBrew>()).first { $0.note == "sudah sinkron" })
        l.note = "diubah setelah upgrade"
        try w.queueReviewDiff(l)
        try ctx.save()
        let newest = try ctx.fetch(FetchDescriptor<BLOperation>()).filter { !ids.contains($0.opID) && $0.stateValue == .pending }
        XCTAssertEqual(newest.count, 1)
        XCTAssertGreaterThan(try XCTUnwrap(newest.first).seq, maxSeq)
        // The server later reports the cursor: the 7D cursor is still accepted as the starting point.
        XCTAssertEqual(try sync.state().deviceID, "device-7d")
    }
}
