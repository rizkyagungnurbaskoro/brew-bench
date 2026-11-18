import XCTest
@testable import BrewBench

@MainActor
final class EngineTests: XCTestCase {
    private struct Golden: Decodable {
        let id: String
        let dose: Double
        let roast: String
        let strength: String
        let ratio: Double?
        let model: BrewModel
    }

    func testBundledEngineLoads() {
        let e = RecipeEngine.bundled()
        XCTAssertGreaterThan(e.version, 0)
        XCTAssertGreaterThanOrEqual(e.recipes.count, 20)
    }

    func testEveryRecipeBuildsForBasicCombos() {
        let e = RecipeEngine.bundled()
        for r in e.recipes {
            for roast in Roast.allCases {
                for dose in [15.0, 20.0, 25.0] {
                    let m = e.build(id: r.id, dose: dose, roast: roast, strength: .pas, ratio: nil)
                    XCTAssertNotNil(m, "\(r.id) \(roast) \(dose)")
                    XCTAssertFalse(m?.steps.isEmpty ?? true, "\(r.id) tanpa langkah")
                }
            }
        }
    }

    func testClickRanges() {
        let e = RecipeEngine.bundled()
        for r in e.recipes {
            guard let m = e.build(id: r.id, dose: 20, roast: .light, strength: .pas, ratio: nil) else { return XCTFail(r.id) }
            if m.isEspresso {
                XCTAssertTrue((20...45).contains(m.clicks), "\(r.id) \(m.clicks)")
            } else {
                XCTAssertTrue((88...130).contains(m.clicks), "\(r.id) \(m.clicks)")
            }
        }
    }

    /// Hasil engine harus sama dengan fixture yang dibuat engine/test.js.
    func testMatchesGoldenFixtures() throws {
        let url = try XCTUnwrap(Bundle(for: EngineTests.self).url(forResource: "golden", withExtension: "json"))
        let cases = try JSONDecoder().decode([Golden].self, from: Data(contentsOf: url))
        XCTAssertGreaterThan(cases.count, 50)
        let e = RecipeEngine.bundled()
        for c in cases {
            let m = try XCTUnwrap(e.build(id: c.id, dose: c.dose, roast: Roast(rawValue: c.roast) ?? .light,
                                          strength: Strength(rawValue: c.strength) ?? .pas, ratio: c.ratio))
            XCTAssertEqual(m.clicks, c.model.clicks, "\(c.id) klik")
            XCTAssertEqual(m.steps.count, c.model.steps.count, "\(c.id) jumlah langkah")
            XCTAssertEqual(m.finishText, c.model.finishText, "\(c.id) waktu")
            XCTAssertEqual(m.specs, c.model.specs, "\(c.id) spek")
        }
    }

    func testLearnContentDecodes() throws {
        let l = try XCTUnwrap(RecipeEngine.bundled().learnContent())
        XCTAssertFalse(l.techOrder.isEmpty)
        XCTAssertFalse(l.ratioV60.isEmpty)
        XCTAssertNotNil(l.knobs["v60"])
    }
}
