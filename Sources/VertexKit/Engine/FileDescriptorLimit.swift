import Darwin
import Foundation

/// Raises the process file-descriptor limit before libtorrent opens sockets.
///
/// The inherited soft limit varies by launch context: a stock macOS login can
/// hand an app 256 while `launchctl limit maxfiles` reports 256, yet the same
/// machine may give 1,048,575 to processes started from a terminal. Because
/// `connections_limit` is several hundred, an app that inherits the low value
/// silently fails `accept()` with EMFILE long before libtorrent's own ceiling
/// is reached, which reads as "peers stopped connecting".
///
/// Raising the soft limit to `connections_limit + slack` makes the configured
/// ceiling actually reachable when the hard limit allows it. The call is a
/// no-op when the inherited limit is already higher, and failure is non-fatal:
/// the app keeps working, it just cannot support as many peers.
package enum FileDescriptorLimit {
    /// Keeps a margin for files, pipes and the rest of the process.
    package static let extraDescriptors: rlim_t = 128

    /// Darwin defines RLIM_INFINITY as 0x7fffffffffffffff, which Swift does not
    /// import; compare against the same value explicitly.
    package static let infinity: rlim_t = rlim_t(Int64.max)

    /// New soft limit, or nil when the current one is already enough. An
    /// unlimited soft limit is the highest value, so it is never lowered.
    package static func raisedLimit(soft: rlim_t, hard: rlim_t, desiredDescriptors: Int) -> rlim_t? {
        let requested = rlim_t(max(desiredDescriptors, 0)) + extraDescriptors
        let target = min(requested, hard)
        return target > soft ? target : nil
    }

    /// Returns the effective soft limit after the attempt.
    @discardableResult
    package static func raise(desiredDescriptors: Int) -> rlim_t? {
        var current = rlimit()
        guard getrlimit(RLIMIT_NOFILE, &current) == 0 else { return nil }

        guard
            let target = raisedLimit(
                soft: current.rlim_cur,
                hard: current.rlim_max,
                desiredDescriptors: desiredDescriptors
            )
        else { return current.rlim_cur }
        var updated = current
        updated.rlim_cur = target
        guard setrlimit(RLIMIT_NOFILE, &updated) == 0 else { return current.rlim_cur }
        return target
    }
}
