import Foundation
import SwiftData

extension ModelContext {
    /// Undoes a failed, unsaved batch of changes.
    ///
    /// SwiftData's `rollback()` is not enough on its own: on iOS 17 the unsaved inserts stay
    /// visible and the next save (including autosave) writes them, so the user is told a brew
    /// failed to save and it later appears, or a retry duplicates it. And on every OS it does not
    /// revert edited properties. Callers pass the models they inserted (captured with
    /// `insertedModelsArray` before the failing save) and restore the few edited fields that
    /// matter (for example a sync cursor) themselves.
    func discardFailedInserts(_ inserted: [any PersistentModel]) {
        rollback()
        for model in inserted { delete(model) }
        if hasChanges { try? save() }
    }

    /// Saves, or removes what this batch inserted and rethrows.
    func saveOrDiscard(beforeSave: (() throws -> Void)? = nil) throws {
        let inserted = insertedModelsArray
        do {
            #if DEBUG
            if DebugFaults.consumeSaveFailure() { throw DebugFaults.InjectedSaveFailure() }
            #endif
            try beforeSave?()
            try save()
        } catch {
            discardFailedInserts(inserted)
            throw error
        }
    }
}

#if DEBUG
/// UI-test only (never compiled into Release): `-bbFailSaves N` makes the next N local saves
/// fail, so the failed-save recovery can be driven through the real screens.
enum DebugFaults {
    struct InjectedSaveFailure: Error {}
    private static var remaining: Int = UserDefaults.standard.integer(forKey: "bbFailSaves")
    static func consumeSaveFailure() -> Bool {
        guard remaining > 0 else { return false }
        remaining -= 1
        return true
    }
}
#endif
