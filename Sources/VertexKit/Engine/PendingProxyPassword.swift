import Foundation

/// The proxy password the user has typed that is not persisted yet.
///
/// The Settings sheet saves the password 600 ms after the last keystroke and
/// again when the sheet disappears. Quitting only hides the windows (the view
/// hierarchy is not torn down), so neither path is guaranteed to run before the
/// process exits: an edit made just before ⌘Q could be lost. The sheet records
/// every edit here and the app delegate flushes it synchronously on quit.
@MainActor
package enum PendingProxyPassword {
    private static var pending: String?

    /// The edit that still has to be persisted, if any. An empty string is a
    /// real edit: the user cleared the password.
    package static var value: String? { pending }

    package static func record(_ value: String) {
        pending = value
    }

    /// Forgets the pending edit once `value` is persisted. A newer edit made
    /// while that save was running stays pending.
    package static func clear(ifStill value: String) {
        if pending == value { pending = nil }
    }

    package static func reset() {
        pending = nil
    }

    /// Persists the pending edit synchronously. Only meant for the quit path,
    /// where the write must finish before the process exits. Returns `true`
    /// when nothing was pending or the save succeeded; a failed save stays
    /// pending.
    @discardableResult
    package static func flushForTermination(
        save: (String) -> Bool = { Preferences.setProxyPassword($0) }
    ) -> Bool {
        guard let value = pending else { return true }
        let saved = save(value)
        if saved { pending = nil }
        return saved
    }
}
