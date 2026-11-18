import XCTest
import SwiftData
@testable import BrewBench

@MainActor
final class DataTests: XCTestCase {
    func testBeanDTORoundTrip() {
        let b = Bean(name: "Tropi Frutty", roaster: "Two Hands Full", roast: "light",
                     roastDate: DateOnly.date("2026-11-01"), notes: ["jeruk"], recipeIDs: ["classic"])
        let dto = b.toDTO()
        XCTAssertEqual(dto.roastDate, "2026-11-01")
        let copy = Bean(dto: dto)
        XCTAssertEqual(copy.id, b.id)
        XCTAssertEqual(copy.notes, ["jeruk"])
        XCTAssertFalse(copy.needsSync)
    }

    func testTouchMarksDirty() {
        let b = Bean(name: "X")
        b.needsSync = false
        b.touch()
        XCTAssertTrue(b.needsSync)
    }

    func testSeedIsIdempotent() throws {
        UserDefaults.standard.removeObject(forKey: "seeded.beans.v1")
        let container = try ModelContainer(for: Bean.self, Brew.self, FavoriteRecipe.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        SeedData.seedBeansIfNeeded(ctx)
        let first = try ctx.fetchCount(FetchDescriptor<Bean>())
        XCTAssertGreaterThan(first, 0)
        UserDefaults.standard.removeObject(forKey: "seeded.beans.v1")
        SeedData.seedBeansIfNeeded(ctx)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Bean>()), first)
    }

    func testRatioFormatting() {
        XCTAssertEqual(fmtRatio(16), "1:16")
        XCTAssertEqual(fmtRatio(16.67), "1:16.7")
        XCTAssertEqual(fmtClock(185), "3:05")
    }
}
