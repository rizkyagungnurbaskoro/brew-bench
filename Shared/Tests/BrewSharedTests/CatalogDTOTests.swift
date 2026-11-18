import XCTest
@testable import BrewShared

final class CatalogDTOTests: XCTestCase {
    func testGearEntryRoundTripKeepsUnknownSpecsNil() throws {
        let e = GearCatalogEntryDTO(id: "g", kind: .grinder, brand: "B", model: "M", source: .verified, sourceURL: "https://x",
                                    lastUpdated: Date(timeIntervalSince1970: 1_700_000_000),
                                    grinder: GrinderSpec(adjustment: .clicks, stepsPerRotation: 60))
        let data = try BrewJSON.makeEncoder().encode(e)
        let back = try BrewJSON.makeDecoder().decode(GearCatalogEntryDTO.self, from: data)
        XCTAssertEqual(back, e)
        XCTAssertNil(back.grinder?.micronsPerStep)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("micronsPerStep"), "nil tidak dikirim")
    }

    func testSwitchKindUsesShortRawValue() throws {
        XCTAssertEqual(CatalogKind.switchDripper.rawValue, "switch")
        XCTAssertEqual(try JSONDecoder().decode(CatalogKind.self, from: Data(#""switch""#.utf8)), .switchDripper)
    }

    func testBeanEntryToleratesMissingArrays() throws {
        let json = #"{"id":"b","name":"Kochere","source":"community","lastUpdated":1700000000000}"#
        let b = try BrewJSON.makeDecoder().decode(BeanCatalogEntryDTO.self, from: Data(json.utf8))
        XCTAssertEqual(b.roaster, "")
        XCTAssertTrue(b.tastingNotes.isEmpty)
        XCTAssertTrue(b.certifications.isEmpty)
    }

    func testCatalogPageAndCustomSyncRoundTrip() throws {
        let page = CatalogPage(items: [CustomCatalogItemDTO(kind: .scale, gear: GearCatalogEntryDTO(id: "s", kind: .scale, brand: "", model: "S", source: .user, lastUpdated: Date()))],
                               page: 1, per: 50, total: 1, hasMore: false, attributions: ["Data bean dari coffeeDB (coffeedb.pro)"])
        let back = try BrewJSON.makeDecoder().decode(CatalogPage<CustomCatalogItemDTO>.self, from: BrewJSON.makeEncoder().encode(page))
        XCTAssertEqual(back.items.first?.gear?.model, "S")
        XCTAssertEqual(back.attributions.count, 1)
    }
}
