import Foundation

// Keeping the Mac from idle sleep while there is work to finish (opt-in).
extension TorrentEngine {
    /// How long a download may go without data before it stops counting: a
    /// torrent with no peers must not keep the Mac awake all night.
    nonisolated static let sleepGracePeriod: TimeInterval = 300

    /// A file check, or a download that received data recently. Paused and
    /// queued torrents never count. Pure, so the policy is testable.
    nonisolated static func shouldPreventSleep(
        torrents: [Torrent],
        lastReceived: [String: Date],
        now: Date
    ) -> Bool {
        torrents.contains { torrent in
            guard !torrent.paused else { return false }
            if torrent.stateCode == LibtorrentStateCode.checkingFiles.rawValue
                || torrent.stateCode == LibtorrentStateCode.checkingResumeData.rawValue
            {
                return true
            }
            guard !torrent.finished, let last = lastReceived[torrent.id] else { return false }
            return now.timeIntervalSince(last) < sleepGracePeriod
        }
    }

    /// Called after every poll: takes or releases the system activity.
    func refreshSleepAssertion(torrents: [Torrent], now: Date = Date()) {
        var received: [String: Date] = [:]
        for torrent in torrents {
            received[torrent.id] = torrent.downloadRate > 0 ? now : lastReceivedData[torrent.id]
        }
        lastReceivedData = received

        let wanted =
            Preferences.userDefaults.bool(forKey: PrefKey.preventSleep)
            && Self.shouldPreventSleep(torrents: torrents, lastReceived: received, now: now)
        if !wanted {
            releaseSleepAssertion()
        } else if sleepActivity == nil {
            sleepActivity = beginSleepActivity()
        }
    }

    func releaseSleepAssertion() {
        guard let activity = sleepActivity else { return }
        sleepActivity = nil
        endSleepActivity(activity)
    }
}
