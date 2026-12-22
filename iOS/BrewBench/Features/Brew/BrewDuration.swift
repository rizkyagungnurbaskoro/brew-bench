import Foundation

/// What the save sheet proposes as a filter brew's duration. The timer is the only source, but a
/// timer that was started just to open the save sheet reads a couple of seconds, and that must
/// never be sent to BeanLog as if it were the brew time. Below the threshold nothing is proposed
/// (0 = "tidak dicatat"); the user can always enter the real time.
enum BrewDuration {
    static let minimumPlausible = 15

    /// Longest value the save sheet's stepper can show; an out-of-range timer (forgotten, left running) is not proposed.
    static let maximum = 1800

    static func suggested(elapsedSeconds: Int) -> Int {
        (minimumPlausible...maximum).contains(elapsedSeconds) ? elapsedSeconds : 0
    }
}
