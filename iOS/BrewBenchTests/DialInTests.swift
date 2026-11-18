import XCTest
@testable import BrewBench

@MainActor
final class DialInTests: XCTestCase {
    private let v60Window = TimeWindow(min: 180, max: 210)

    private func v60(_ tastes: Set<Taste>, rating: Int = 2, seconds: Double? = 195, temp: Double = 94, fixed: Bool = false) -> DialIn.Suggestion {
        DialIn.suggest(.init(method: .v60, tastes: tastes, rating: rating, dose: 18, ratio: 16, tempC: temp, fixedRatio: fixed,
                             totalSeconds: seconds, window: v60Window))
    }

    private func sw(_ tastes: Set<Taste>, seconds: Double? = 350) -> DialIn.Suggestion {
        DialIn.suggest(.init(method: .switchDripper, tastes: tastes, rating: 2, dose: 18, ratio: 16, tempC: 94,
                             totalSeconds: seconds, window: TimeWindow(min: 335, max: 365), steepSeconds: 270))
    }

    private func esp(_ tastes: Set<Taste>, seconds: Double, yield: Double = 36, rating: Int = 2) -> DialIn.Suggestion {
        DialIn.suggest(.init(method: .espresso, tastes: tastes, rating: rating, dose: 18, ratio: 2, tempC: 94,
                             totalSeconds: seconds, window: TimeWindow(min: 25, max: 30), yieldG: yield, targetYieldG: 36))
    }

    // MARK: V60

    func testV60SourFastGoesFiner() {
        let s = v60([.sour], seconds: 150)
        XCTAssertEqual(s.change, .grind(-2))
        XCTAssertTrue(s.why.contains("2:30"))
        XCTAssertEqual(s.explainer, .extraction)
    }

    func testV60SourOnTimeGoesHotterThenFiner() {
        XCTAssertEqual(v60([.sour]).change, .temp(2))
        XCTAssertEqual(v60([.sour], temp: 99).change, .grind(-1), "tidak melewati 100°C")
    }

    func testV60BitterSlowGoesCoarserElseCooler() {
        XCTAssertEqual(v60([.bitter], seconds: 240).change, .grind(2))
        XCTAssertEqual(v60([.bitter]).change, .temp(-2))
        XCTAssertEqual(v60([.bitter], temp: 88).change, .grind(1))
    }

    func testV60WeakUsesLessWaterUnlessFast() {
        XCTAssertEqual(v60([.weak], seconds: 150).change, .grind(-2))
        XCTAssertEqual(v60([.weak]).change, .ratio(-1))
        XCTAssertEqual(v60([.weak], fixed: true).change, .dose(1))
    }

    func testV60HarshGoesCoarser() {
        XCTAssertEqual(v60([.harsh], seconds: 240).change, .grind(2))
        XCTAssertEqual(v60([.harsh]).change, .grind(1))
    }

    func testV60SourAndBitterMeansUnevenExtraction() {
        if case .technique = v60([.sour, .bitter]).change {} else { XCTFail("harus saran teknik") }
    }

    func testV60GoodCupIsKept() {
        XCTAssertEqual(v60([.sweet, .balanced], rating: 5).change, .keep)
        XCTAssertEqual(v60([.sweet], rating: 2).change, .keep, "positif tapi nilai rendah: tidak ada aturan negatif yang aktif")
    }

    func testV60NoTasteFallsBackToTime() {
        XCTAssertEqual(v60([], seconds: 150).change, .grind(-1))
        XCTAssertEqual(v60([], seconds: 260).change, .grind(1))
        XCTAssertEqual(v60([], seconds: 195).change, .keep)
        XCTAssertEqual(v60([], seconds: nil).change, .keep)
    }

    func testEverySuggestionIsOneChangeWithAReason() {
        for t in Taste.allCases {
            for secs in [nil, 150.0, 195, 260] {
                let s = v60([t], seconds: secs)
                XCTAssertFalse(s.why.isEmpty, "\(t) \(String(describing: secs))")
                XCTAssertFalse(s.why.contains("\n"), "satu baris")
            }
        }
    }

    // MARK: Switch

    func testSwitchUsesSteepTimeFirst() {
        XCTAssertEqual(sw([.sour]).change, .steep(20))
        XCTAssertEqual(sw([.bitter]).change, .steep(-20))
        XCTAssertEqual(sw([.harsh]).change, .steep(-15))
        XCTAssertEqual(sw([.hollow]).change, .steep(15))
    }

    func testSwitchSlowDrawdownStillGoesCoarser() {
        XCTAssertEqual(sw([.harsh], seconds: 420).change, .grind(2))
        XCTAssertEqual(sw([.sour], seconds: 300).change, .grind(-2), "asam dan terlalu cepat: giling dulu")
    }

    func testValveShiftMovesStepsAfterOpening() {
        let steps = [
            Step(kind: "pour", t: 0, to: 54, tech: nil, title: "Bloom", note: "", dur: 10, amt: nil, sw: "tutup", temp: nil),
            Step(kind: "wait", t: 63, to: nil, tech: nil, title: "Steep", note: "", dur: nil, amt: nil, sw: "tutup", temp: nil),
            Step(kind: "action", t: 135, to: nil, tech: nil, title: "Buka", note: "", dur: nil, amt: nil, sw: "buka", temp: nil),
            Step(kind: "action", t: 210, to: nil, tech: nil, title: "Selesai", note: "", dur: nil, amt: nil, sw: nil, temp: nil),
        ]
        let later = StepAdjust.shiftValve(steps, by: 20)
        XCTAssertEqual(later.map(\.t), [0, 63, 155, 230])
        // Tidak boleh membuka katup sebelum langkah sebelumnya.
        let earlier = StepAdjust.shiftValve(steps, by: -200)
        XCTAssertEqual(earlier[2].t, 68)
        XCTAssertEqual(StepAdjust.shiftValve(steps, by: 0).map(\.t), steps.map(\.t))
    }

    // MARK: Espresso

    func testEspressoFastAndSourGrindsFiner() {
        let s = esp([.sour], seconds: 18)
        XCTAssertEqual(s.change, .grind(-1))
        XCTAssertEqual(s.explainer, .time)
    }

    func testEspressoSlowAndBitterGrindsCoarser() {
        XCTAssertEqual(esp([.bitter], seconds: 38).change, .grind(1))
    }

    func testEspressoFastButBitterIsChanneling() {
        let s = esp([.bitter], seconds: 18)
        if case .technique = s.change {} else { XCTFail("harus saran channeling") }
        XCTAssertEqual(s.explainer, .channeling)
    }

    func testEspressoOnTimeAdjustsYield() {
        XCTAssertEqual(esp([.sour], seconds: 28).change, .yield(2))
        XCTAssertEqual(esp([.bitter], seconds: 28).change, .yield(-2))
        XCTAssertEqual(esp([.weak], seconds: 28).change, .yield(-2))
    }

    func testEspressoYieldFarOffTargetIsFixedFirst() {
        let s = esp([.sour], seconds: 18, yield: 45)
        if case .technique(let t) = s.change { XCTAssertTrue(t.contains("36 g")) } else { XCTFail() }
        XCTAssertEqual(s.explainer, .ratio)
    }

    func testEspressoGoodShotIsKept() {
        XCTAssertEqual(esp([.sweet], seconds: 27, rating: 5).change, .keep)
    }

    // MARK: Pendukung

    func testTimeWindowParsing() {
        XCTAssertEqual(TimeWindow.parse("3:00 – 3:30"), TimeWindow(min: 180, max: 210))
        XCTAssertEqual(TimeWindow.parse("28 — 36 dtk"), TimeWindow(min: 28, max: 36))
        XCTAssertNil(TimeWindow.parse("sekitar 3 menit"))
    }

    func testTasteTagsIncludeLegacyNames() {
        XCTAssertEqual(Taste(tag: "Asam"), .sour)
        XCTAssertEqual(Taste(tag: "tipis"), .weak)
        XCTAssertEqual(Taste(tag: "Kering"), .harsh)
        XCTAssertNil(Taste(tag: "Cerah"))
    }

    func testBestBrewPrefersRatingThenRecency() {
        let a = Brew(recipeID: "x", recipeName: "x", dose: 15, roast: "light", ratio: 16, clicks: 100, seconds: 0, rating: 4,
                     brewedAt: Date(timeIntervalSince1970: 100))
        let b = Brew(recipeID: "x", recipeName: "x", dose: 15, roast: "light", ratio: 16, clicks: 100, seconds: 0, rating: 4,
                     brewedAt: Date(timeIntervalSince1970: 200))
        let c = Brew(recipeID: "x", recipeName: "x", dose: 15, roast: "light", ratio: 16, clicks: 100, seconds: 0, rating: 3)
        let unrated = Brew(recipeID: "x", recipeName: "x", dose: 15, roast: "light", ratio: 16, clicks: 100, seconds: 0, rating: 0)
        XCTAssertEqual(BeanTimelineView.best([a, c, b, unrated])?.brewedAt, b.brewedAt)
        XCTAssertNil(BeanTimelineView.best([unrated]))
    }
}
