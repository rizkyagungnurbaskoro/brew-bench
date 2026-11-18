import XCTest
@testable import BrewBench

@MainActor
final class GearTests: XCTestCase {
    func testDefaultGrinderIsIdentity() {
        let g = Grinder()
        XCTAssertTrue(g.isIdentity)
        for c in [0, 20, 30, 100, 108, 130] { XCTAssertEqual(g.mine(fromEngine: c), c) }
    }

    func testTwoAnchorCalibrationIsLinear() {
        var g = Grinder()
        g.espressoAnchor = .init(engine: 30, mine: 10)
        g.filterAnchor = .init(engine: 108, mine: 49)
        XCTAssertFalse(g.isIdentity)
        XCTAssertEqual(g.mine(fromEngine: 30), 10)
        XCTAssertEqual(g.mine(fromEngine: 108), 49)
        XCTAssertEqual(g.mine(fromEngine: 69), 30) // tengah-tengah, dibulatkan
        XCTAssertEqual(g.mine(fromEngine: 0), 0)   // tidak pernah negatif
    }

    func testDegenerateAnchorsFallBackToSlopeOne() {
        var g = Grinder()
        g.espressoAnchor = .init(engine: 50, mine: 55)
        g.filterAnchor = .init(engine: 50, mine: 70)
        XCTAssertEqual(g.mine(fromEngine: 60), 65)
    }

    func testRotationTextUsesClicksPerRotation() {
        var g = Grinder()
        XCTAssertEqual(g.rotationText(100), "1 putaran + 40 klik")
        XCTAssertEqual(g.rotationText(30), "30 klik")
        g.clicksPerRotation = 40
        XCTAssertEqual(g.rotationText(100), "2 putaran + 20 klik")
    }

    func testGearDecodesMissingFieldsWithDefaults() throws {
        let g = try JSONDecoder().decode(Gear.self, from: Data(#"{"basketSize": 20, "grinder": {"shortName": "X"}}"#.utf8))
        XCTAssertEqual(g.basketSize, 20)
        XCTAssertEqual(g.grinder.shortName, "X")
        XCTAssertEqual(g.grinder.name, Grinder().name)
        XCTAssertEqual(g.v60Size, .s02)
        XCTAssertFalse(g.onboarded)
    }

    func testGearStorePersists() throws {
        let suite = "GearTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removeObject(forKey: "gear.v1"); defaults.removePersistentDomain(forName: suite) }
        let a = GearStore(defaults: defaults)
        a.gear.basketSize = 15
        a.gear.v60Material = .ceramic
        a.gear.onboarded = true
        let b = GearStore(defaults: defaults)
        XCTAssertEqual(b.gear, a.gear)
    }

    func testPerMethodDoseIsSeparateAndClamped() {
        let app = AppState()
        let (oldFilter, oldEsp) = (app.dose, app.espDose)
        defer { app.dose = oldFilter; app.espDose = oldEsp }
        app.setDose(15, espresso: false)
        app.setDose(18, espresso: true)
        XCTAssertEqual(app.dose(espresso: false), 15)
        XCTAssertEqual(app.dose(espresso: true), 18)
        app.setDose(99, espresso: true)
        XCTAssertEqual(app.espDose, AppState.espDoseRange.upperBound)
        app.setDose(1, espresso: false)
        XCTAssertEqual(app.dose, AppState.filterDoseRange.lowerBound)
    }

    func testGearHints() throws {
        let e = RecipeEngine.bundled()
        let v60 = try XCTUnwrap(e.build(id: "hoffmann", dose: 15, roast: .light, strength: .pas, ratio: nil))
        let sw = try XCTUnwrap(e.build(id: "slowSwitch", dose: 15, roast: .light, strength: .pas, ratio: nil))
        let esp = try XCTUnwrap(e.build(id: "espModern", dose: 18, roast: .light, strength: .pas, ratio: nil))

        var g = Gear()
        g.v60Material = .ceramic
        g.hasSwitch = false
        g.kettleTempControl = false
        XCTAssertTrue(GearHints.prep(for: v60, dose: 15, gear: g).contains { $0.contains("keramik") })
        XCTAssertTrue(GearHints.prep(for: v60, dose: 15, gear: g).contains { $0.contains("pengatur suhu") })
        XCTAssertFalse(GearHints.prep(for: v60, dose: 15, gear: g).contains { $0.contains("Hario Switch") })
        XCTAssertTrue(GearHints.prep(for: sw, dose: 15, gear: g).contains { $0.contains("Hario Switch") })

        g.basketSize = 18
        g.hasEspressoMachine = true
        XCTAssertTrue(GearHints.prep(for: esp, dose: 18, gear: g).isEmpty)
        XCTAssertTrue(GearHints.prep(for: esp, dose: 14, gear: g).contains { $0.contains("basket lo 18 g") })
    }
}
