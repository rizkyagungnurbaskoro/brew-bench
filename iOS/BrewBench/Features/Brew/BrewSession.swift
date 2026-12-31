import Foundation
import UIKit
import AudioToolbox

/// Timer brew. Waktu dihitung dari jam sistem, bukan dari jumlah tick, jadi tetap akurat
/// walau app sempat tertahan.
@MainActor
final class BrewSession: ObservableObject {
    let timeline: BrewTimeline
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var running = false
    @Published private(set) var started = false
    @Published var soundOn = true

    private var startedAt: Date?
    private var accumulated: Double = 0
    /// Called after every start, pause and reset (not per tick) so the anchors can be persisted.
    var onStateChange: ((BrewSessionState) -> Void)?
    private var lastIndex: Int?
    private var lastCue: Int?

    init(steps: [Step]) {
        timeline = BrewTimeline(steps: steps)
    }

    var currentIndex: Int? { timeline.index(at: elapsed) }
    var isDone: Bool { started && timeline.isDone(at: elapsed) }

    var state: BrewSessionState {
        BrewSessionState(started: started, running: running, startedAt: startedAt, accumulated: accumulated)
    }

    /// Continue an interrupted session from its wall-clock anchors. A running timer keeps
    /// counting the real time that passed while the app was away; a clock set back never
    /// makes it negative.
    func restore(_ s: BrewSessionState, now: Date = Date()) {
        started = s.started
        running = s.running && s.startedAt != nil
        startedAt = running ? s.startedAt : nil
        accumulated = max(0, s.accumulated)
        elapsed = running ? accumulated + max(0, now.timeIntervalSince(s.startedAt ?? now)) : accumulated
        lastIndex = timeline.index(at: elapsed)
        lastCue = nil
    }

    func toggle(now: Date = Date()) {
        if running {
            // Pause at the real time, not at the last tick.
            if let startedAt { elapsed = accumulated + max(0, now.timeIntervalSince(startedAt)) }
            accumulated = elapsed
            startedAt = nil
            running = false
        } else {
            started = true
            startedAt = now
            running = true
            lastIndex = timeline.index(at: elapsed)
            feedback()
        }
        onStateChange?(state)
    }

    func reset() {
        lastCue = nil
        running = false
        started = false
        startedAt = nil
        accumulated = 0
        elapsed = 0
        lastIndex = nil
        onStateChange?(state)
    }

    func pause() {
        if running { toggle() }
    }

    func tick(now: Date = Date()) {
        guard running, let startedAt else { return }
        elapsed = accumulated + max(0, now.timeIntervalSince(startedAt))
        let idx = timeline.index(at: elapsed)
        if let idx, idx != lastIndex {
            lastIndex = idx
            lastCue = nil
            feedback()
        }
        // Hitung mundur 3-2-1 sebelum langkah berikutnya: getar ringan (dan bunyi pelan) tiap detik.
        if let left = timeline.secondsToNext(at: elapsed) {
            let sec = Int(left.rounded(.up))
            if (1...3).contains(sec), sec != lastCue {
                lastCue = sec
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                if soundOn { AudioServicesPlaySystemSound(1103) }
            }
        }
    }

    private func feedback() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if soundOn { AudioServicesPlaySystemSound(1057) }
    }
}
