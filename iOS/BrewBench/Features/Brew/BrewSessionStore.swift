import Foundation

/// What the timer needs to carry on after the app was terminated: wall-clock anchors only.
/// `elapsed` is always derived (`accumulated + now - startedAt`), never counted in ticks.
struct BrewSessionState: Codable, Hashable {
    var started: Bool
    var running: Bool
    var startedAt: Date?
    var accumulated: Double
}

/// An unfinished brew on disk (non-secret UserDefaults): which recipe and the timer anchors.
/// Dose, roast, grind and bean come back from the app's own persisted state, the coffee and bag
/// from the open BeanLog workspace. `workspace` ties it to the account that started it, so another
/// account never inherits it. It is removed when the brew is saved, skipped or closed.
struct PersistedBrew: Codable, Hashable {
    var recipeID: String
    var savedVersionID: String?
    var highlight: String?
    var workspace: String?
    var savedAt: Date
    var state: BrewSessionState
}

enum BrewSessionStore {
    static let key = "brew.activeSession.v1"
    /// A brew older than this is a forgotten one, not an interrupted one.
    static let maxAge: TimeInterval = 6 * 3600

    static func save(_ brew: PersistedBrew, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(brew) else { return }
        defaults.set(data, forKey: key)
    }

    /// The interrupted brew for this workspace, or nil (and the stale entry removed).
    static func load(workspace: String?, now: Date = Date(), defaults: UserDefaults = .standard) -> PersistedBrew? {
        guard let data = defaults.data(forKey: key), let brew = try? JSONDecoder().decode(PersistedBrew.self, from: data) else { return nil }
        let age = now.timeIntervalSince(brew.savedAt)
        guard brew.workspace == workspace, age < maxAge, brew.state.started else {
            if brew.workspace == workspace || age >= maxAge { defaults.removeObject(forKey: key) }
            return nil
        }
        return brew
    }

    static func clear(defaults: UserDefaults = .standard) { defaults.removeObject(forKey: key) }

    /// Removes the saved brew only when it belongs to `workspace` (another account's timer is not ours to delete).
    static func clear(workspace: String?, defaults: UserDefaults = .standard) {
        guard let data = defaults.data(forKey: key), let brew = try? JSONDecoder().decode(PersistedBrew.self, from: data) else { return }
        if brew.workspace == workspace { defaults.removeObject(forKey: key) }
    }
}
