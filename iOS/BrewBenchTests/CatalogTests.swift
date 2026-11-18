import XCTest
import SwiftData
import BrewShared
@testable import BrewBench

@MainActor
final class GrindConverterTests: XCTestCase {
    private func grinder(_ spec: GrinderSpec, name: String = "Tes") -> Grinder {
        var g = Grinder()
        g.adopt(GearCatalogEntryDTO(id: "t.\(name)", kind: .grinder, brand: "", model: name, source: .verified,
                                    lastUpdated: Date(), grinder: spec))
        return g
    }

    func testR3IsIdentity() {
        let g = Grinder()
        let s = GrindConverter.convert(engineClicks: 108, method: .filter, grinder: g)
        XCTAssertEqual(s?.value, 108)
        XCTAssertEqual(g.settingText(engineClicks: 108, espresso: false), "108 klik")
        XCTAssertEqual(GrindConverter.basisNote(s, grinder: g), "Angka engine, sama dengan R3.")
    }

    func testMicronsConversionForKUltra() {
        let g = grinder(GrinderSpec(adjustment: .clicks, stepsPerRotation: 100, micronsPerStep: 20), name: "K-Ultra")
        let s = GrindConverter.convert(engineClicks: 108, method: .filter, grinder: g)
        XCTAssertEqual(s?.value ?? 0, 86.4, accuracy: 0.001)
        XCTAssertEqual(s?.basis, .microns)
        XCTAssertEqual(g.settingText(engineClicks: 108, espresso: false), "86 klik")
        // 2 klik R3 = 32 µm, sekitar 2 klik K-Ultra (20 µm).
        XCTAssertEqual(GrindConverter.changeText(engineDelta: -2, fromEngine: 108, method: .filter, grinder: g), "2 klik lebih halus")
    }

    func testRangeConversionForNumberedGrinder() {
        let g = grinder(GrinderSpec(adjustment: .numbered, totalSteps: 40,
                                    rangeFilter: CatalogRange(min: 21, max: 40), rangeEspresso: CatalogRange(min: 1, max: 20)))
        // Tengah rentang espresso engine (30 dari 20–40) ke tengah 1–20.
        XCTAssertEqual(GrindConverter.convert(engineClicks: 30, method: .espresso, grinder: g)?.value ?? 0, 10.5, accuracy: 0.001)
        XCTAssertEqual(g.settingText(engineClicks: 30, espresso: true), "setelan 11")
        XCTAssertEqual(g.settingText(engineClicks: 90, espresso: false), "setelan 21")
        XCTAssertTrue(GrindConverter.changeText(engineDelta: -4, fromEngine: 30, method: .espresso, grinder: g).hasPrefix("setelan "))
        XCTAssertTrue(GrindConverter.warnings(engineClicks: 30, method: .espresso, grinder: g).isEmpty)
        XCTAssertFalse(GrindConverter.warnings(engineClicks: 150, method: .filter, grinder: g).isEmpty, "di luar rentang filter")
    }

    func testSteplessAndUnknownGrinders() {
        let stepless = grinder(GrinderSpec(adjustment: .stepless, rangeFilter: CatalogRange(min: 2, max: 4)))
        XCTAssertEqual(stepless.settingText(engineClicks: 110, espresso: false), "sekitar 3,0")
        XCTAssertTrue(GrindConverter.changeText(engineDelta: 2, fromEngine: 110, method: .filter, grinder: stepless).contains("32 µm"))

        let unknown = grinder(GrinderSpec(adjustment: .clicks))
        XCTAssertNil(GrindConverter.convert(engineClicks: 108, method: .filter, grinder: unknown))
        XCTAssertEqual(unknown.settingText(engineClicks: 108, espresso: false), "108 klik R3")
    }

    func testCalibrationWinsOverSpecs() {
        var g = grinder(GrinderSpec(adjustment: .clicks, micronsPerStep: 20))
        g.espressoAnchor = .init(engine: 30, mine: 10)
        g.filterAnchor = .init(engine: 108, mine: 49)
        let s = GrindConverter.convert(engineClicks: 108, method: .filter, grinder: g)
        XCTAssertEqual(s?.basis, .calibration)
        XCTAssertEqual(s?.value ?? 0, 49, accuracy: 0.001)
        XCTAssertFalse(s?.approximate ?? true)
    }

    func testEspressoWarningForBrewOnlyGrinder() {
        let g = grinder(GrinderSpec(adjustment: .numbered, totalSteps: 31, canEspresso: false), name: "Ode")
        let w = GrindConverter.warnings(engineClicks: 30, method: .espresso, grinder: g)
        XCTAssertEqual(w.count, 1)
        XCTAssertTrue(w[0].contains("tidak dirancang untuk espresso"))
        XCTAssertTrue(GrindConverter.warnings(engineClicks: 108, method: .filter, grinder: g).isEmpty)
    }

    func testPlusMinusStepsByOneGrinderStep() {
        XCTAssertEqual(GrindConverter.engineClicksPerStep(Grinder()), 1)
        XCTAssertEqual(GrindConverter.engineClicksPerStep(grinder(GrinderSpec(micronsPerStep: 83))), 5)
        XCTAssertEqual(GrindConverter.engineClicksPerStep(grinder(GrinderSpec(micronsPerStep: 12.5))), 1)
    }

    func testScaleFormatRoundsToResolution() {
        XCTAssertEqual(ScaleFormat.grams(41.64, resolution: .tenth), "41,6")
        XCTAssertEqual(ScaleFormat.grams(42.0, resolution: .tenth), "42")
        XCTAssertEqual(ScaleFormat.grams(41.64, resolution: .gram), "42")
    }
}

final class BeanRulesTests: XCTestCase {
    private func adjust(roast: String? = nil, process: String? = nil, altitude: Int? = nil, days: Int? = nil, espresso: Bool = false) -> BeanRules.Adjustment {
        BeanRules.adjust(.init(roastLevel: roast, process: process, altitudeM: altitude, daysOffRoast: days, espresso: espresso))
    }

    func testNoDetailsMeansNoAdjustment() {
        XCTAssertTrue(adjust().isEmpty)
        XCTAssertTrue(adjust(roast: "light", process: "washed", altitude: 1500, days: 12).isEmpty, "engine sudah menangani light")
    }

    func testDarkerRoastsGoCoolerAndCoarser() {
        let md = adjust(roast: "medium-dark")
        XCTAssertEqual(md.tempDeltaC, -1)
        XCTAssertEqual(md.grindClicks, 2)
        let dark = adjust(roast: "Dark")
        XCTAssertEqual(dark.tempDeltaC, -2)
        XCTAssertEqual(dark.grindClicks, 3)
        XCTAssertEqual(dark.lines.count, 1)
    }

    func testDenseBeansGoHotterAndFiner() {
        let a = adjust(altitude: 2000)
        XCTAssertEqual(a.tempDeltaC, 1)
        XCTAssertEqual(a.grindClicks, -1)
        XCTAssertTrue(a.lines[0].contains("2000 m"))
    }

    func testProcessShortensContact() {
        XCTAssertEqual(adjust(process: "Natural").grindClicks, 1)
        let an = adjust(process: "anaerobic natural")
        XCTAssertEqual(an.grindClicks, 2, "anaerobik menang atas natural")
        XCTAssertEqual(an.tempDeltaC, -1)
        XCTAssertEqual(an.lines.count, 1)
    }

    func testFreshnessAffectsBloomForFilterAndExpectationsForEspresso() {
        XCTAssertEqual(adjust(days: 2).bloomDeltaSec, 15)
        let old = adjust(days: 40)
        XCTAssertEqual(old.bloomDeltaSec, -10)
        XCTAssertEqual(old.grindClicks, -1)
        let freshShot = adjust(days: 3, espresso: true)
        XCTAssertEqual(freshShot.bloomDeltaSec, 0)
        XCTAssertTrue(freshShot.lines[0].contains("7–21 hari"))
        XCTAssertEqual(adjust(days: 60, espresso: true).grindClicks, -1)
    }

    func testTotalsAreClampedAndEveryRuleExplainsItself() {
        let a = adjust(roast: "dark", process: "anaerobic", altitude: 1200, days: 2)
        XCTAssertEqual(a.grindClicks, BeanRules.grindLimit.upperBound)
        XCTAssertGreaterThanOrEqual(a.tempDeltaC, BeanRules.tempLimit.lowerBound)
        XCTAssertEqual(a.lines.count, 3)
    }

    func testEngineRoastMapping() {
        XCTAssertEqual(BeanRules.engineRoast(for: "medium-light"), "light")
        XCTAssertEqual(BeanRules.engineRoast(for: "medium dark"), "medium")
        XCTAssertNil(BeanRules.engineRoast(for: nil))
    }
}

@MainActor
final class CatalogSeedAndShelfTests: XCTestCase {
    func testBundledSeedIsSourcedAndHasNoThirdPartyBeans() throws {
        let seed = try XCTUnwrap(CatalogService.bundledSeed())
        XCTAssertEqual(Set(seed.gear.map(\.id)).count, seed.gear.count)
        for e in seed.gear where !e.id.contains(".generic.") {
            XCTAssertNotNil(e.sourceURL, e.id)
        }
        XCTAssertTrue(seed.beans.isEmpty, "data bean pihak ketiga tidak boleh dibundel di app")
        XCTAssertTrue(seed.gear.contains { $0.id == "grinder.mhw3bomber.blade-r3" })
    }

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(for: Bean.self, Brew.self, FavoriteRecipe.self, GearItem.self, CatalogCacheEntry.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        return ModelContext(container)
    }

    func testBootstrapMigratesPhaseOneProfileIntoShelf() throws {
        let context = try makeContext()
        let suite = "ShelfTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = GearStore(defaults: defaults)
        store.gear.onboarded = true
        store.gear.v60Material = .ceramic
        store.gear.grinder.filterAnchor = .init(engine: 108, mine: 110)
        let seed = try XCTUnwrap(CatalogService.bundledSeed())

        GearShelf.bootstrapIfEmpty(context: context, store: store, catalog: seed.gear)
        let items = GearShelf.items(context)
        XCTAssertEqual(GearShelf.defaultItem(.grinder, in: context)?.catalogID, "grinder.mhw3bomber.blade-r3")
        XCTAssertEqual(GearShelf.defaultItem(.dripper, in: context)?.catalogID, "dripper.hario.v60-02-ceramic")
        XCTAssertNotNil(GearShelf.defaultItem(.switchDripper, in: context))
        XCTAssertTrue(items.allSatisfy(\.isDefault))
        XCTAssertEqual(store.gear.grinder.filterAnchor.mine, 110, "kalibrasi lama tetap dipakai")
        XCTAssertEqual(store.gear.switchCapacityML, 360)

        // Sekali saja.
        GearShelf.bootstrapIfEmpty(context: context, store: store, catalog: seed.gear)
        XCTAssertEqual(GearShelf.items(context).count, items.count)
    }

    func testOneDefaultPerKindAndProfileFollowsDefault() throws {
        let context = try makeContext()
        let suite = "ShelfTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = GearStore(defaults: defaults)
        let seed = try XCTUnwrap(CatalogService.bundledSeed())
        let r3 = try XCTUnwrap(seed.gear.first { $0.id == "grinder.mhw3bomber.blade-r3" })
        let kUltra = try XCTUnwrap(seed.gear.first { $0.id == "grinder.1zpresso.k-ultra" })

        let a = GearShelf.add(r3, isCustom: false, context: context, store: store)
        let b = GearShelf.add(kUltra, isCustom: false, context: context, store: store)
        XCTAssertTrue(a.isDefault)
        XCTAssertFalse(b.isDefault)
        GearShelf.setDefault(b, context: context, store: store)
        XCTAssertFalse(a.isDefault)
        XCTAssertEqual(store.gear.grinder.catalogID, kUltra.id)
        XCTAssertEqual(store.gear.grinder.micronsPerStep, 20)
        XCTAssertEqual(store.gear.grinder.settingText(engineClicks: 108, espresso: false), "86 klik")

        GearShelf.remove(b, context: context, store: store)
        XCTAssertTrue(a.isDefault, "default pindah ke alat yang tersisa")
        XCTAssertEqual(store.gear.grinder.catalogID, r3.id)
    }

    func testCustomEntriesFromAnotherDeviceAreMerged() throws {
        let context = try makeContext()
        let service = CatalogService()
        let bean = Bean(name: "Kochere")
        context.insert(bean)
        let now = Date().roundedToMillis
        let detail = BeanCatalogEntryDTO(id: "x", roaster: "R", name: "Kochere", country: "Ethiopia", process: "washed",
                                         altitudeM: 2000, roastLevel: "medium-dark", source: .user, lastUpdated: now)
        let grinder = GearCatalogEntryDTO(id: "x", kind: .grinder, brand: "Rumah", model: "G1", source: .user, lastUpdated: now)
        service.apply([CustomCatalogItemDTO(id: bean.id, kind: .bean, bean: detail, updatedAt: now),
                       CustomCatalogItemDTO(kind: .grinder, gear: grinder, updatedAt: now)], in: context)
        XCTAssertEqual(bean.process, "washed")
        XCTAssertEqual(bean.altitudeM, 2000)
        XCTAssertEqual(bean.roast, "medium", "tingkat roast medium-dark masuk kelompok engine medium")
        XCTAssertEqual(GearShelf.items(context).filter(\.isCustom).count, 1)
    }
}
