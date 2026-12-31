import XCTest
@testable import BrewBench

@MainActor
final class BrewSessionTests: XCTestCase {
    private func step(_ t: Double, _ title: String) -> Step {
        Step(kind: "pour", t: t, to: nil, tech: nil, title: title, note: "", dur: nil, amt: nil, sw: nil, temp: nil)
    }
    private func session() -> BrewSession {
        BrewSession(steps: [step(0, "Bloom"), step(45, "Pour"), step(90, "Selesai")])
    }
    private func defaults() -> UserDefaults {
        let name = "BrewSessionTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        addTeardownBlock { d.removePersistentDomain(forName: name) }
        return d
    }

    func testElapsedIsWallClockNotTickCount() {
        let s = session()
        let t0 = Date(timeIntervalSince1970: 1_000)
        s.toggle(now: t0)
        s.tick(now: t0.addingTimeInterval(0.1))
        // Screen locked for a minute: a single later tick shows the real time.
        s.tick(now: t0.addingTimeInterval(61))
        XCTAssertEqual(s.elapsed, 61, accuracy: 0.001)
        XCTAssertEqual(s.currentIndex, 1)
    }

    func testPauseUsesTheRealTimeNotTheLastTick() {
        let s = session()
        let t0 = Date(timeIntervalSince1970: 1_000)
        s.toggle(now: t0)
        s.tick(now: t0.addingTimeInterval(1))
        s.toggle(now: t0.addingTimeInterval(30))
        XCTAssertEqual(s.elapsed, 30, accuracy: 0.001)
        s.tick(now: t0.addingTimeInterval(500))
        XCTAssertEqual(s.elapsed, 30, accuracy: 0.001, "paused stays paused")
    }

    func testRunningSessionResumesAfterTerminationWithRealElapsed() throws {
        let s = session()
        let t0 = Date(timeIntervalSince1970: 1_000)
        s.toggle(now: t0)
        s.toggle(now: t0.addingTimeInterval(20))      // paused at 20 s
        s.toggle(now: t0.addingTimeInterval(30))      // running again from 30 s on the wall clock
        let data = try JSONEncoder().encode(s.state)  // survives encoding to disk
        let back = try JSONDecoder().decode(BrewSessionState.self, from: data)

        let relaunched = session()
        relaunched.restore(back, now: t0.addingTimeInterval(30 + 50))
        XCTAssertTrue(relaunched.started)
        XCTAssertTrue(relaunched.running)
        XCTAssertEqual(relaunched.elapsed, 70, accuracy: 0.001)   // 20 accumulated + 50 since restart
        XCTAssertEqual(relaunched.currentIndex, 1)
    }

    func testPausedSessionResumesPaused() {
        let s = session()
        let t0 = Date(timeIntervalSince1970: 1_000)
        s.toggle(now: t0)
        s.toggle(now: t0.addingTimeInterval(33))
        let relaunched = session()
        relaunched.restore(s.state, now: t0.addingTimeInterval(9_000))
        XCTAssertFalse(relaunched.running)
        XCTAssertEqual(relaunched.elapsed, 33, accuracy: 0.001)
    }

    func testClockSetBackNeverGoesNegative() {
        let s = session()
        let t0 = Date(timeIntervalSince1970: 1_000)
        s.toggle(now: t0)
        s.tick(now: t0.addingTimeInterval(-500))
        XCTAssertEqual(s.elapsed, 0)
    }

    func testStateChangeCallbackFiresOnStartPauseResetOnly() {
        let s = session()
        var seen: [BrewSessionState] = []
        s.onStateChange = { seen.append($0) }
        let t0 = Date(timeIntervalSince1970: 1_000)
        s.toggle(now: t0)
        s.tick(now: t0.addingTimeInterval(1))
        s.toggle(now: t0.addingTimeInterval(2))
        s.reset()
        XCTAssertEqual(seen.count, 3)
        XCTAssertTrue(seen[0].running)
        XCTAssertFalse(seen[2].started)
    }

    func testStoreRoundTripAndExpiry() {
        let d = defaults()
        let now = Date(timeIntervalSince1970: 50_000)
        let brew = PersistedBrew(recipeID: "v60-1", savedVersionID: nil, highlight: nil, workspace: "wsA", savedAt: now,
                                 state: BrewSessionState(started: true, running: true, startedAt: now, accumulated: 5))
        BrewSessionStore.save(brew, defaults: d)
        XCTAssertEqual(BrewSessionStore.load(workspace: "wsA", now: now.addingTimeInterval(60), defaults: d), brew)
        XCTAssertNil(BrewSessionStore.load(workspace: "wsA", now: now.addingTimeInterval(BrewSessionStore.maxAge + 1), defaults: d))
        XCTAssertNil(BrewSessionStore.load(workspace: "wsA", now: now, defaults: d), "stale entry was removed")
    }

    func testAnotherAccountNeverInheritsTheBrew() {
        let d = defaults()
        let now = Date(timeIntervalSince1970: 50_000)
        let brew = PersistedBrew(recipeID: "v60-1", savedVersionID: nil, highlight: nil, workspace: "wsA", savedAt: now,
                                 state: BrewSessionState(started: true, running: false, startedAt: nil, accumulated: 12))
        BrewSessionStore.save(brew, defaults: d)
        XCTAssertNil(BrewSessionStore.load(workspace: "wsB", now: now, defaults: d))
        XCTAssertNil(BrewSessionStore.load(workspace: nil, now: now, defaults: d))
        XCTAssertNotNil(BrewSessionStore.load(workspace: "wsA", now: now, defaults: d), "A's brew is still there for A")
    }

    func testClearRemovesIt() {
        let d = defaults()
        let now = Date()
        BrewSessionStore.save(PersistedBrew(recipeID: "x", savedVersionID: nil, highlight: nil, workspace: nil, savedAt: now,
                                            state: BrewSessionState(started: true, running: true, startedAt: now, accumulated: 0)), defaults: d)
        BrewSessionStore.clear(defaults: d)
        XCTAssertNil(BrewSessionStore.load(workspace: nil, now: now, defaults: d))
    }

    func testClearOnlyRemovesTheOwnWorkspacesBrew() {
        let d = defaults()
        let now = Date()
        let brew = PersistedBrew(recipeID: "x", savedVersionID: nil, highlight: nil, workspace: "wsA", savedAt: now,
                                 state: BrewSessionState(started: true, running: true, startedAt: now, accumulated: 0))
        BrewSessionStore.save(brew, defaults: d)
        BrewSessionStore.clear(workspace: "wsB", defaults: d)
        XCTAssertNotNil(BrewSessionStore.load(workspace: "wsA", now: now, defaults: d), "B's cleanup leaves A's timer alone")
        BrewSessionStore.clear(workspace: "wsA", defaults: d)
        XCTAssertNil(BrewSessionStore.load(workspace: "wsA", now: now, defaults: d))
    }

    func testSuggestedDurationIsClampedToWhatTheStepperCanShow() {
        XCTAssertEqual(BrewDuration.suggested(elapsedSeconds: 14), 0)
        XCTAssertEqual(BrewDuration.suggested(elapsedSeconds: 15), 15)
        XCTAssertEqual(BrewDuration.suggested(elapsedSeconds: 1800), 1800)
        XCTAssertEqual(BrewDuration.suggested(elapsedSeconds: 1801), 0, "a forgotten timer is not proposed as the brew time")
        XCTAssertEqual(BrewDuration.suggested(elapsedSeconds: 40_000), 0)
    }
}
