import XCTest
@testable import BrewBench

final class BrewTimelineTests: XCTestCase {
    private func step(_ t: Double, _ title: String) -> Step {
        Step(kind: "pour", t: t, to: nil, tech: nil, title: title, note: "", dur: nil, amt: nil, sw: nil, temp: nil)
    }

    private var timeline: BrewTimeline {
        BrewTimeline(steps: [step(0, "Bloom"), step(45, "Pour 1"), step(90, "Selesai")])
    }

    func testIndexAtTimes() {
        XCTAssertEqual(timeline.index(at: 0), 0)
        XCTAssertEqual(timeline.index(at: 44.9), 0)
        XCTAssertEqual(timeline.index(at: 45), 1)
        XCTAssertEqual(timeline.index(at: 500), 2)
    }

    func testDoneOnlyAtLastStep() {
        XCTAssertFalse(timeline.isDone(at: 89))
        XCTAssertTrue(timeline.isDone(at: 90))
    }

    func testNextStep() {
        XCTAssertEqual(timeline.next(after: nil)?.title, "Bloom")
        XCTAssertEqual(timeline.next(after: 0)?.title, "Pour 1")
        XCTAssertNil(timeline.next(after: 2))
    }

    func testProgress() {
        XCTAssertEqual(timeline.progress(at: 22.5), 0.5, accuracy: 0.001)
        XCTAssertEqual(timeline.progress(at: 500), 1, accuracy: 0.001)
    }
}
