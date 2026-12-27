import CTorrent
import Darwin
import Foundation

package enum PrefKey {
    package static let downloadPath = "downloadPath"
    package static let downloadLimitKB = "downloadLimitKB"
    package static let uploadLimitKB = "uploadLimitKB"
    package static let listenPort = "listenPort"
    package static let maxActiveTorrents = "maxActiveTorrents"
    /// Hard ceiling on simultaneous peer connections in libtorrent. It used to
    /// be a constant in the bridge; on a file-descriptor-starved process the
    /// default is unreachable, so it must be tunable.
    package static let connectionsLimit = "connectionsLimit"
    package static let bindAddress = "bindAddress"
    /// Interface that carried `bindAddress`, used to propose its new address.
    package static let bindInterfaceName = "bindInterfaceName"
    package static let dhtEnabled = "dhtEnabled"
    package static let pexEnabled = "pexEnabled"
    package static let lsdEnabled = "lsdEnabled"
    package static let upnpEnabled = "upnpEnabled"
    package static let utpEnabled = "utpEnabled"
    package static let startPaused = "startPaused"
    package static let sequentialDefault = "sequentialDefault"
    package static let seedRatioLimit = "seedRatioLimit"
    package static let seedTimeLimitHours = "seedTimeLimitHours"
    package static let notificationsEnabled = "notificationsEnabled"
    package static let preventSleep = "preventSleep"
    package static let appearance = "appearance"
    package static let proxyEnabled = "proxyEnabled"
    package static let proxyHost = "proxyHost"
    package static let proxyPort = "proxyPort"
    package static let proxyUser = "proxyUser"
    package static let proxyPassword = "proxyPassword"
    package static let proxyAllowDHT = "proxyAllowDHT"
    package static let watchFolderEnabled = "watchFolderEnabled"
    package static let watchFolderPath = "watchFolderPath"
    package static let moveCompletedEnabled = "moveCompletedEnabled"
    package static let moveCompletedPath = "moveCompletedPath"
    package static let menuBarExtraEnabled = "menuBarExtraEnabled"
    package static let altSpeedEnabled = "altSpeedEnabled"
    package static let altDownloadLimitKB = "altDownloadLimitKB"
    package static let altUploadLimitKB = "altUploadLimitKB"
    /// Store the SOCKS5 password in a 0600 file instead of the Keychain, to
    /// avoid access prompts after rebuilds. Default: Keychain.
    package static let proxyPasswordInFile = "proxyPasswordInFile"
    /// Interface state (filter, sorting, inspector width) not registered as defaults
    /// (`uiDensity` is registered in `PrefDefault.dictionary` below). A missing
    /// value falls back to the view's own default.
    package static let uiDensity = "uiDensity"
    package static let uiFilter = "uiFilter"
    package static let uiSort = "uiSort"
    package static let uiSortAscending = "uiSortAscending"
    package static let uiInspectorWidth = "uiInspectorWidth"
    package static let uiFileSort = "uiFileSort"
    package static let uiFileSortAscending = "uiFileSortAscending"
    /// Per-torrent rate limits, persisted by the app because libtorrent does not
    /// serialize them in the resume data. Dynamic state, not a default: it is
    /// deliberately absent from `PrefDefault.dictionary`.
    package static let torrentLimits = "torrentLimits"
    package static let ratioSatisfiedIDs = "ratioSatisfiedIDs"
    package static let queueOrder = "queueOrder"
}

package enum Preferences {
    package static var userDefaults: UserDefaults {
        if let suite = ProcessInfo.processInfo.environment["VERTEX_DEFAULTS_SUITE"],
            !suite.isEmpty,
            let custom = UserDefaults(suiteName: suite)
        {
            return custom
        }
        return .standard
    }

    package static var suggestedDownloadPath: String {
        if let override = ProcessInfo.processInfo.environment["VERTEX_DOWNLOADS_DIR"],
            !override.isEmpty
        {
            return URL(fileURLWithPath: override, isDirectory: true).path
        }
        if let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            return downloads.appendingPathComponent("Vertex", isDirectory: true).path
        }
        return URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Downloads/Vertex", isDirectory: true)
            .path
    }

    package static func registerDefaults() {
        userDefaults.register(defaults: PrefDefault.dictionary)
    }

    package static func resolvedDownloadPath(_ raw: String?, fallback: String? = nil) -> String {
        let fallbackPath = fallback ?? suggestedDownloadPath
        let requested = raw ?? ""
        let pointer = requested.withCString { requestedPointer in
            fallbackPath.withCString { fallbackPointer in
                vt_normalize_save_path(requestedPointer, fallbackPointer)
            }
        }
        guard let pointer else {
            return requested.isEmpty ? fallbackPath : requested
        }
        defer { vt_free_string(pointer) }
        return String(cString: pointer)
    }

    /// Maximum KB/s value that can be represented without overflowing the C bridge.
    package static let maximumLimitKB = Int(Int32.max) / 1024

    /// Whether a speed-limit value is valid for the C bridge.
    package static func isValidLimitKB(_ value: Int) -> Bool {
        (0...maximumLimitKB).contains(value)
    }

    /// Converts a KB/s preference into bytes/s for the C bridge, avoiding Int32 overflow.
    package static func limitBytes(fromKB kb: Int) -> Int32 {
        let clampedKB = min(max(kb, 0), maximumLimitKB)
        return Int32(clampedKB * 1024)
    }

    /// Per-torrent limits. Speeds are in KB/s, zero meaning unlimited. For the
    /// seed limits nil follows the general setting and zero means no limit. An
    /// entry that changes nothing is never stored.
    package struct TorrentLimit: Codable, Equatable, Sendable {
        package var downloadKB: Int
        package var uploadKB: Int
        package var ratio: Double?
        package var seedHours: Int?

        package init(downloadKB: Int = 0, uploadKB: Int = 0, ratio: Double? = nil, seedHours: Int? = nil) {
            self.ratio = ratio.map(Preferences.clampedSeedRatio)
            self.seedHours = seedHours.map(Preferences.clampedSeedHours)
            self.downloadKB = min(max(downloadKB, 0), Preferences.maximumLimitKB)
            self.uploadKB = min(max(uploadKB, 0), Preferences.maximumLimitKB)
        }

        package var isUnlimited: Bool { downloadKB == 0 && uploadKB == 0 && ratio == nil && seedHours == nil }

        /// Stored values are untrusted: pass them through the initializer again.
        var clamped: TorrentLimit {
            TorrentLimit(downloadKB: downloadKB, uploadKB: uploadKB, ratio: ratio, seedHours: seedHours)
        }
    }

    /// Reads the persisted per-torrent limits, discarding anything that does not
    /// round-trip through `TorrentLimit` (corrupted JSON, out-of-range values).
    package static func torrentLimits() -> [String: TorrentLimit] {
        guard let data = userDefaults.data(forKey: PrefKey.torrentLimits),
            let decoded = try? JSONDecoder().decode([String: TorrentLimit].self, from: data)
        else { return [:] }
        var sanitized: [String: TorrentLimit] = [:]
        for (id, limit) in decoded {
            let clamped = limit.clamped
            if !clamped.isUnlimited { sanitized[id] = clamped }
        }
        return sanitized
    }

    /// Stores (or removes, with `nil`/unlimited) the limit for one torrent.
    package static func setTorrentLimit(_ limit: TorrentLimit?, keyedBy id: String) {
        var all = torrentLimits()
        if let limit, !limit.isUnlimited {
            all[id] = limit.clamped
        } else {
            all.removeValue(forKey: id)
        }
        persistTorrentLimits(all)
    }

    /// Torrents the seed limit has already dealt with (see
    /// `TorrentEngine.ratioLimitSatisfiedIDs`).
    package static func ratioSatisfiedIDs() -> Set<String> {
        Set(userDefaults.stringArray(forKey: PrefKey.ratioSatisfiedIDs) ?? [])
    }

    package static func setRatioSatisfiedIDs(_ ids: Set<String>) {
        userDefaults.set(ids.sorted(), forKey: PrefKey.ratioSatisfiedIDs)
    }

    package static func queueOrder() -> [String] {
        userDefaults.stringArray(forKey: PrefKey.queueOrder) ?? []
    }

    package static func setQueueOrder(_ ids: [String]) {
        userDefaults.set(ids, forKey: PrefKey.queueOrder)
    }

    /// Drops limits owned by torrents that no longer exist.
    package static func pruneTorrentLimits(keeping ids: Set<String>) {
        let all = torrentLimits()
        let kept = all.filter { ids.contains($0.key) }
        if kept.count != all.count {
            persistTorrentLimits(kept)
        }
    }

    private static func persistTorrentLimits(_ limits: [String: TorrentLimit]) {
        guard let data = try? JSONEncoder().encode(limits) else { return }
        userDefaults.set(data, forKey: PrefKey.torrentLimits)
    }

    /// Upper bound for the active-torrent limit. Beyond this the setting stops
    /// being a limit and becomes a way to break the queue.
    package static let maximumActiveTorrents = 1000

    /// Whether an active-torrent limit is valid (0 = unlimited).
    package static func isValidActiveLimit(_ value: Int) -> Bool {
        (0...maximumActiveTorrents).contains(value)
    }

    /// Upper bound for simultaneous peer connections. Above this libtorrent's
    /// own bookkeeping (and the process' file descriptors) becomes the limit.
    package static let maximumConnections = 2000

    /// Whether a connections limit is valid (must be positive: 0 would mean
    /// "no connections" in libtorrent, not "unlimited").
    package static func isValidConnectionsLimit(_ value: Int) -> Bool {
        (1...maximumConnections).contains(value)
    }

    /// Raises RLIMIT_NOFILE so the configured connection ceiling is reachable.
    /// Returns the effective soft limit, or nil when it could not be read.
    @discardableResult
    package static func raiseFileDescriptorLimit() -> rlim_t? {
        let configured = Int(userDefaults.integer(forKey: PrefKey.connectionsLimit))
        let connections =
            isValidConnectionsLimit(configured) ? configured : PrefDefault.connectionsLimit
        return FileDescriptorLimit.raise(desiredDescriptors: connections)
    }

    /// Upper bound for the seed time limit, in hours (0 = unlimited).
    package static let maximumSeedHours = 10_000

    package static func isValidSeedHours(_ value: Int) -> Bool {
        (0...maximumSeedHours).contains(value)
    }

    package static func clampedSeedHours(_ value: Int) -> Int {
        min(max(value, 0), maximumSeedHours)
    }

    /// Upper bound for the automatic seed ratio limit (0 = unlimited).
    package static let maximumSeedRatio = 100.0

    /// Whether a seed ratio limit is valid (0 = unlimited).
    package static func isValidSeedRatio(_ value: Double) -> Bool {
        value.isFinite && (0...maximumSeedRatio).contains(value)
    }

    /// Clamps a seed ratio limit to the valid range, treating NaN/negative as 0.
    package static func clampedSeedRatio(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), maximumSeedRatio)
    }

    /// Whether a port can be used for TCP/UDP listening.
    package static func isValidPort(_ value: Int) -> Bool {
        (1...65535).contains(value)
    }

    /// Valid TCP/UDP port, falling back to the BitTorrent default.
    package static func validPort(_ value: Int) -> Int32 {
        isValidPort(value) ? Int32(value) : 6881
    }

    /// Whether a value is a literal IPv4 address suitable for binding.
    /// Rejects: 0.0.0.0, loopback (127.x), link-local (169.254.x),
    /// short forms (e.g. "192.168.1"), leading zeros (e.g. "192.168.001.001"),
    /// and IPv6. Only dotted-quad octets 0-255 without leading zeros are accepted.
    package static func isValidIPv4(_ value: String) -> Bool {
        let parts = value.split(separator: ".")
        guard parts.count == 4 else { return false }

        var address = in_addr()
        // inet_pton validates the syntax; we also enforce canonical form
        guard value.withCString({ inet_pton(AF_INET, $0, &address) }) == 1 else { return false }

        // Reject non-canonical forms (leading zeros, short forms)
        for part in parts {
            if part.hasPrefix("0") && part.count > 1 { return false }
            guard let octet = Int(part), (0...255).contains(octet) else { return false }
        }

        // Reject special ranges
        guard let first = Int(parts[0]),
            let second = Int(parts[1])
        else { return false }
        if first == 0 { return false }  // 0.0.0.0
        if first == 127 { return false }  // 127.x loopback
        if first == 169 && second == 254 { return false }  // 169.254.x link-local
        if first >= 224 { return false }  // multicast and reserved/broadcast

        return true
    }

    /// Normalizes the interface-binding preference. Anything that is not a
    /// literal IPv4 address falls back to an empty string, which means "bind to
    /// every interface".
    /// Address of a bound interface that is intentionally unavailable
    /// (RFC 5737 TEST-NET-3): binding to it makes the bridge's guard pause
    /// the session and report listening as unavailable, instead of silently
    /// degrading to every interface.
    package static let unavailableBindAddress = "203.0.113.9"

    /// Bind address for a freshly created session. A persisted value that
    /// is not a literal IPv4 address (hand-edited or corrupt defaults) must
    /// fail closed: map it to `unavailableBindAddress` rather than to ""
    /// (all interfaces), mirroring the runtime rule that an invalid edit
    /// keeps the previous binding instead of unbinding.
    package static func startupBindAddress(_ raw: String?) -> String {
        let value = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            return ""
        }
        return isValidIPv4(value) ? value : unavailableBindAddress
    }

    package static var downloadPath: String {
        resolvedDownloadPath(userDefaults.string(forKey: PrefKey.downloadPath))
    }

    /// The download path exactly as stored, without normalizing it. Reading a
    /// view's initial value must not touch the filesystem: `resolvedDownloadPath`
    /// calls into the bridge, which stats the path.
    package static var rawDownloadPath: String {
        userDefaults.string(forKey: PrefKey.downloadPath) ?? PrefDefault.downloadPath
    }

    /// Normalizes the watch-folder path without falling back to the downloads
    /// directory when empty: an empty string means no watch folder is chosen.
    package static func normalizedWatchFolderPath(_ raw: String?) -> String {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let expanded = (trimmed as NSString).expandingTildeInPath
        var url = URL(fileURLWithPath: expanded).standardizedFileURL
        if url.pathExtension.lowercased() == "torrent" {
            url = url.deletingLastPathComponent().standardizedFileURL
        }
        return url.path
    }

    package static var startPaused: Bool {
        userDefaults.bool(forKey: PrefKey.startPaused)
    }

    package static var sequentialDefault: Bool {
        userDefaults.bool(forKey: PrefKey.sequentialDefault)
    }

    package static var appSupportDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["VERTEX_DATA_DIR"],
            !override.isEmpty
        {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let base =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Vertex", isDirectory: true)
    }

    package static var resumeDirectory: URL {
        appSupportDirectory.appendingPathComponent("resume", isDirectory: true)
    }

    /// Cached SOCKS5 password. Reading the Keychain can block, and with an
    /// ad-hoc signature macOS may even show an access prompt, so the read never
    /// happens on the main thread: `warmProxyPasswordCache()` fills this once on
    /// the session actor and every later access is lock-protected memory.
    private static let proxyPasswordLock = NSLock()
    /// Guarded by `proxyPasswordLock`: every access below takes the lock.
    nonisolated(unsafe) private static var cachedProxyPassword: String?
    /// True once the Keychain read completed (even when there is no item). A
    /// failed read leaves it false, so the engine can retry instead of serving
    /// an empty password for the whole process.
    nonisolated(unsafe) private static var proxyPasswordLoaded = false
    /// True while an explicit non-empty user edit lives in memory before (or
    /// despite) backend persistence, preventing background Keychain retries
    /// from overwriting the user's input without falsely marking a cold
    /// Keychain cache as loaded when the field is empty.
    nonisolated(unsafe) private static var userProxyPasswordOverride = false

    /// The SOCKS5 password for the current configuration. Never touches the
    /// Keychain: it returns the cached value, or the not-yet-migrated plaintext
    /// while the cache is still cold.
    package static var proxyPassword: String {
        proxyPasswordLock.lock()
        let cached = cachedProxyPassword
        proxyPasswordLock.unlock()
        if let cached {
            return cached
        }
        return userDefaults.string(forKey: PrefKey.proxyPassword) ?? ""
    }

    /// Reads the Keychain item once, migrating the legacy plaintext password.
    /// Must be called off the main thread: `SessionController.create` does it on
    /// the session actor before building the configuration, so the first
    /// snapshot already contains the password.
    package static func warmProxyPasswordCache() {
        proxyPasswordLock.lock()
        let alreadySatisfied = proxyPasswordLoaded || userProxyPasswordOverride
        proxyPasswordLock.unlock()
        if alreadySatisfied { return }

        ProxyPasswordStore.withIOQueue {
            proxyPasswordLock.lock()
            let satisfiedInsideQueue = proxyPasswordLoaded || userProxyPasswordOverride
            proxyPasswordLock.unlock()
            if satisfiedInsideQueue { return }

            let defaults = userDefaults
            let legacy = defaults.string(forKey: PrefKey.proxyPassword) ?? ""

            let resolved: String?
            switch ProxyPasswordStore.readUnlocked() {
            case .success(let value):
                resolved = value
            case .failure:
                // Locked keychain, denied prompt or a different signature: do not
                // cache "no password" forever. The cache stays cold, `proxyPassword`
                // keeps the legacy fallback and the engine retries later.
                return
            }

            var value = resolved
            if (value ?? "").isEmpty, !legacy.isEmpty {
                // One-time migration through ProxyPasswordStore (serialized on
                // ioQueue and honoring proxyPasswordInFile). A failed write must
                // not lose the value, so the plaintext stays until persisted.
                guard ProxyPasswordStore.writeUnlocked(legacy) else { return }
                value = legacy
            }
            if !legacy.isEmpty {
                defaults.removeObject(forKey: PrefKey.proxyPassword)
            }

            proxyPasswordLock.lock()
            if !userProxyPasswordOverride {
                cachedProxyPassword = value ?? ""
                proxyPasswordLoaded = true
            }
            proxyPasswordLock.unlock()
        }
    }

    /// Updates only the in-memory proxy password cache so an immediate settings
    /// flush on `@MainActor` sees the edited password while persistence runs on
    /// a background thread.
    package static func updateCachedProxyPassword(_ value: String) {
        proxyPasswordLock.lock()
        if !value.isEmpty {
            cachedProxyPassword = value
            userProxyPasswordOverride = true
        } else if proxyPasswordLoaded {
            cachedProxyPassword = ""
            userProxyPasswordOverride = false
        } else {
            cachedProxyPassword = nil
            userProxyPasswordOverride = false
        }
        proxyPasswordLock.unlock()
    }

    static func commitCachedProxyPasswordFromIOQueue(_ value: String) {
        userDefaults.removeObject(forKey: PrefKey.proxyPassword)
        proxyPasswordLock.lock()
        cachedProxyPassword = value
        proxyPasswordLoaded = true
        userProxyPasswordOverride = false
        proxyPasswordLock.unlock()
    }

    #if DEBUG
        package static func resetProxyPasswordCacheForTesting() {
            proxyPasswordLock.lock()
            cachedProxyPassword = nil
            proxyPasswordLoaded = false
            userProxyPasswordOverride = false
            proxyPasswordLock.unlock()
        }
    #endif

    /// Whether the Keychain read for the proxy password has completed.
    package static var isProxyPasswordCacheLoaded: Bool {
        proxyPasswordLock.lock()
        defer { proxyPasswordLock.unlock() }
        return proxyPasswordLoaded
    }

    /// Whether the user has set a non-empty in-memory password override in the
    /// current session that must not be overwritten by a late Keychain warm.
    package static var hasUserProxyPasswordOverride: Bool {
        proxyPasswordLock.lock()
        defer { proxyPasswordLock.unlock() }
        return userProxyPasswordOverride
    }

    /// One-time migration of the old plaintext password, kept for callers that
    /// only need the side effect. An existing keychain item always wins: a stale
    /// UserDefaults value must not overwrite it.
    package static func migrateLegacyProxyPassword() {
        warmProxyPasswordCache()
    }

    @discardableResult
    package static func setProxyPassword(_ value: String) -> Bool {
        ProxyPasswordStore.withIOQueue {
            let saved = ProxyPasswordStore.writeUnlocked(value)
            if saved {
                // Clearing or replacing the password must not leave the legacy
                // plaintext value behind: proxyPassword would fall back to it.
                commitCachedProxyPasswordFromIOQueue(value)
            } else if value.isEmpty {
                proxyPasswordLock.lock()
                if !proxyPasswordLoaded {
                    cachedProxyPassword = nil
                    userProxyPasswordOverride = false
                }
                proxyPasswordLock.unlock()
            }
            return saved
        }
    }

    /// Moves the cached password to the selected backend after the user changes
    /// the storage preference. Runs off the main thread (Keychain/file I/O).
    @discardableResult
    package static func migrateProxyPasswordStorage(toFile: Bool, value: String) -> Bool {
        ProxyPasswordStore.migratePassword(value, toFile: toFile)
    }
}

/// Single source of truth for preference defaults. `registerDefaults()` feeds
/// them to `UserDefaults`, and the views use the same constants as the initial
/// value of their `@AppStorage` properties.
package enum PrefDefault {
    package static var downloadPath: String { Preferences.suggestedDownloadPath }
    package static let downloadLimitKB = 0
    package static let uploadLimitKB = 0
    package static let listenPort = 6881
    /// 0 = every torrent at once. A positive value caps the torrents that are
    /// actively downloading or seeding; the others wait in the queue.
    package static let maxActiveTorrents = 0
    /// Simultaneous peer connection ceiling. 400 matches the previous hardcoded
    /// bridge value, so upgrades keep the same behaviour until the user changes
    /// it.
    package static let connectionsLimit = 400
    /// Empty means every interface. Otherwise a literal IPv4 address, usually
    /// the tunnel address, so the client only exchanges traffic through it.
    package static let bindAddress = ""
    package static let bindInterfaceName = ""
    package static let dhtEnabled = true
    package static let pexEnabled = true
    package static let lsdEnabled = true
    package static let upnpEnabled = true
    package static let utpEnabled = true
    package static let startPaused = false
    package static let sequentialDefault = false
    /// 0 = seed indefinitely; a positive value pauses a finished torrent once
    /// its share ratio reaches this threshold.
    package static let seedRatioLimit = 0.0
    package static let seedTimeLimitHours = 0
    /// Optional native macOS notification when a download finishes (active when
    /// the app bundle is signed with a trusted signing certificate).
    package static let notificationsEnabled = false
    package static let preventSleep = false
    /// Follow the system appearance unless the user chose otherwise: opening a
    /// light-mode Mac into a dark window is a surprising default.
    package static let appearance = "system"
    package static let uiDensity = ListDensity.comfortable.rawValue
    package static let proxyEnabled = false
    package static let proxyHost = "127.0.0.1"
    package static let proxyPort = 1080
    package static let proxyUser = ""
    package static let proxyPassword = ""
    package static let proxyPasswordInFile = false
    package static let proxyAllowDHT = false
    package static let watchFolderEnabled = false
    package static let watchFolderPath = ""
    package static let moveCompletedEnabled = false
    package static let moveCompletedPath = ""
    package static let menuBarExtraEnabled = true
    package static let altSpeedEnabled = false
    package static let altDownloadLimitKB = 1000
    package static let altUploadLimitKB = 150

    package static var dictionary: [String: Any] {
        [
            PrefKey.downloadPath: downloadPath,
            PrefKey.downloadLimitKB: downloadLimitKB,
            PrefKey.uploadLimitKB: uploadLimitKB,
            PrefKey.listenPort: listenPort,
            PrefKey.maxActiveTorrents: maxActiveTorrents,
            PrefKey.connectionsLimit: connectionsLimit,
            PrefKey.bindAddress: bindAddress,
            PrefKey.bindInterfaceName: bindInterfaceName,
            PrefKey.dhtEnabled: dhtEnabled,
            PrefKey.pexEnabled: pexEnabled,
            PrefKey.lsdEnabled: lsdEnabled,
            PrefKey.upnpEnabled: upnpEnabled,
            PrefKey.utpEnabled: utpEnabled,
            PrefKey.startPaused: startPaused,
            PrefKey.sequentialDefault: sequentialDefault,
            PrefKey.seedRatioLimit: seedRatioLimit,
            PrefKey.seedTimeLimitHours: seedTimeLimitHours,
            PrefKey.notificationsEnabled: notificationsEnabled,
            PrefKey.preventSleep: preventSleep,
            PrefKey.appearance: appearance,
            PrefKey.uiDensity: uiDensity,
            PrefKey.proxyEnabled: proxyEnabled,
            PrefKey.proxyHost: proxyHost,
            PrefKey.proxyPort: proxyPort,
            PrefKey.proxyUser: proxyUser,
            PrefKey.proxyPassword: proxyPassword,
            PrefKey.proxyPasswordInFile: proxyPasswordInFile,
            PrefKey.proxyAllowDHT: proxyAllowDHT,
            PrefKey.watchFolderEnabled: watchFolderEnabled,
            PrefKey.watchFolderPath: watchFolderPath,
            PrefKey.menuBarExtraEnabled: menuBarExtraEnabled,
            PrefKey.altSpeedEnabled: altSpeedEnabled,
            PrefKey.altDownloadLimitKB: altDownloadLimitKB,
            PrefKey.altUploadLimitKB: altUploadLimitKB,
        ]
    }
}

package struct SessionConfiguration: Sendable, Equatable {
    package var downloadPath: String
    package var resumePath: String
    package var port: Int32
    /// Active-torrent limit enforced by libtorrent's auto-manager (0 = none).
    package var maxActive: Int32
    /// Simultaneous peer connection ceiling applied to the session.
    package var connectionsLimit: Int32
    package var downloadLimit: Int32
    package var uploadLimit: Int32
    /// Share ratio threshold at which finished torrents are paused (0 = none).
    package var seedRatioLimit: Double
    package var seedTimeLimitHours: Int
    package var dht: Bool
    package var pex: Bool
    package var lsd: Bool
    package var upnp: Bool
    package var utp: Bool
    /// Local address the session is pinned to; empty means every interface.
    package var bindAddress: String
    package var proxyEnabled: Bool
    package var proxyHost: String
    package var proxyPort: Int32
    package var proxyUser: String
    package var proxyPassword: String
    package var proxyAllowDHT: Bool

    package init(
        downloadPath: String,
        resumePath: String,
        port: Int32,
        maxActive: Int32 = 0,
        connectionsLimit: Int32 = 400,
        downloadLimit: Int32 = 0,
        uploadLimit: Int32 = 0,
        seedRatioLimit: Double = 0,
        seedTimeLimitHours: Int = 0,
        dht: Bool = false,
        pex: Bool = false,
        lsd: Bool = false,
        upnp: Bool = false,
        utp: Bool = true,
        bindAddress: String = "",
        proxyEnabled: Bool = false,
        proxyHost: String = "127.0.0.1",
        proxyPort: Int32 = 1080,
        proxyUser: String = "",
        proxyPassword: String = "",
        proxyAllowDHT: Bool = false
    ) {
        self.downloadPath = downloadPath
        self.resumePath = resumePath
        self.port = port
        self.maxActive = maxActive
        self.connectionsLimit = connectionsLimit
        self.downloadLimit = downloadLimit
        self.uploadLimit = uploadLimit
        self.seedRatioLimit = seedRatioLimit
        self.seedTimeLimitHours = seedTimeLimitHours
        self.dht = dht
        self.pex = pex
        self.lsd = lsd
        self.upnp = upnp
        self.utp = utp
        self.bindAddress = bindAddress
        self.proxyEnabled = proxyEnabled
        self.proxyHost = proxyHost
        self.proxyPort = proxyPort
        self.proxyUser = proxyUser
        self.proxyPassword = proxyPassword
        self.proxyAllowDHT = proxyAllowDHT
    }
}

extension TorrentEngine {
    /// LOW #9: validate all persisted preferences at startup. If a value has the
    /// wrong type or falls outside the expected range, reset it to the default
    /// so a corrupted plist or a migration bug cannot silently break the engine.
    nonisolated package static func validateAllPreferences() {
        let defaults = Preferences.userDefaults

        // port
        let rawPort = defaults.integer(forKey: PrefKey.listenPort)
        let port = Preferences.validPort(rawPort)
        if Int(port) != rawPort {
            defaults.set(Int(port), forKey: PrefKey.listenPort)
        }

        // limits
        let rawDownloadLimit = defaults.integer(forKey: PrefKey.downloadLimitKB)
        let rawUploadLimit = defaults.integer(forKey: PrefKey.uploadLimitKB)
        let downloadLimit = Preferences.limitBytes(fromKB: rawDownloadLimit)
        let uploadLimit = Preferences.limitBytes(fromKB: rawUploadLimit)
        if !Preferences.isValidLimitKB(rawDownloadLimit) {
            defaults.set(Int(downloadLimit) / 1024, forKey: PrefKey.downloadLimitKB)
        }
        if !Preferences.isValidLimitKB(rawUploadLimit) {
            defaults.set(Int(uploadLimit) / 1024, forKey: PrefKey.uploadLimitKB)
        }

        // alternate (reduced speed) limits
        let rawAltDownloadLimit = defaults.integer(forKey: PrefKey.altDownloadLimitKB)
        let rawAltUploadLimit = defaults.integer(forKey: PrefKey.altUploadLimitKB)
        let altDownloadLimit = Preferences.limitBytes(fromKB: rawAltDownloadLimit)
        let altUploadLimit = Preferences.limitBytes(fromKB: rawAltUploadLimit)
        if !Preferences.isValidLimitKB(rawAltDownloadLimit) {
            defaults.set(Int(altDownloadLimit) / 1024, forKey: PrefKey.altDownloadLimitKB)
        }
        if !Preferences.isValidLimitKB(rawAltUploadLimit) {
            defaults.set(Int(altUploadLimit) / 1024, forKey: PrefKey.altUploadLimitKB)
        }

        // active-torrent limit
        let rawMaxActive = defaults.integer(forKey: PrefKey.maxActiveTorrents)
        if !Preferences.isValidActiveLimit(rawMaxActive) {
            let clampedMaxActive = min(max(rawMaxActive, 0), Preferences.maximumActiveTorrents)
            defaults.set(clampedMaxActive, forKey: PrefKey.maxActiveTorrents)
        }

        // connections limit: 0 is not "unlimited" for libtorrent, it means none
        let rawConnections = defaults.integer(forKey: PrefKey.connectionsLimit)
        if !Preferences.isValidConnectionsLimit(rawConnections) {
            defaults.set(
                min(max(rawConnections, 1), Preferences.maximumConnections),
                forKey: PrefKey.connectionsLimit
            )
        }

        // seed time limit
        let rawSeedHours = defaults.integer(forKey: PrefKey.seedTimeLimitHours)
        if !Preferences.isValidSeedHours(rawSeedHours) {
            defaults.set(Preferences.clampedSeedHours(rawSeedHours), forKey: PrefKey.seedTimeLimitHours)
        }

        // seed ratio limit
        let rawSeedRatio = defaults.double(forKey: PrefKey.seedRatioLimit)
        if !Preferences.isValidSeedRatio(rawSeedRatio) {
            defaults.set(Preferences.clampedSeedRatio(rawSeedRatio), forKey: PrefKey.seedRatioLimit)
        }

        // bind address: persist only the trimmed valid form. An invalid
        // non-empty value is preserved as-is (visible and fixable in
        // Settings); startupBindAddress maps it to an unavailable address
        // so startup fails closed instead of binding every interface.
        let rawBind = defaults.string(forKey: PrefKey.bindAddress)
        let trimmedBind = (rawBind ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBind.isEmpty, Preferences.isValidIPv4(trimmedBind), rawBind != trimmedBind {
            defaults.set(trimmedBind, forKey: PrefKey.bindAddress)
        }

        // appearance: must be one of the known options
        if let appearance = defaults.string(forKey: PrefKey.appearance) {
            if appearance != "light" && appearance != "dark" && appearance != "system" {
                defaults.set(PrefDefault.appearance, forKey: PrefKey.appearance)
            }
        }

        // list density
        if let density = defaults.string(forKey: PrefKey.uiDensity),
            ListDensity(rawValue: density) == nil
        {
            defaults.set(PrefDefault.uiDensity, forKey: PrefKey.uiDensity)
        }

        let proxyEnabled = defaults.bool(forKey: PrefKey.proxyEnabled)

        // proxy port: preserve an out-of-range port when proxyEnabled == true so
        // startup rejects the misconfigured proxy fail-closed instead of routing to :1080.
        let rawProxyPort = defaults.integer(forKey: PrefKey.proxyPort)
        if !Preferences.isValidPort(rawProxyPort) && !proxyEnabled {
            defaults.set(PrefDefault.proxyPort, forKey: PrefKey.proxyPort)
        }

        // proxy host: preserve empty host when proxyEnabled == true so startup
        // rejects the misconfigured proxy fail-closed instead of routing to 127.0.0.1.
        if let rawHost = defaults.string(forKey: PrefKey.proxyHost) {
            let trimmed = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                let replacement = proxyEnabled ? "" : PrefDefault.proxyHost
                if rawHost != replacement {
                    defaults.set(replacement, forKey: PrefKey.proxyHost)
                }
            } else if trimmed != rawHost {
                defaults.set(trimmed, forKey: PrefKey.proxyHost)
            }
        }

        // proxy password: move the legacy plaintext value to the Keychain
        Preferences.migrateLegacyProxyPassword()

        // download path
        let rawPath = defaults.string(forKey: PrefKey.downloadPath)
        let resolved = Preferences.resolvedDownloadPath(rawPath)
        if rawPath != resolved {
            defaults.set(resolved, forKey: PrefKey.downloadPath)
        }

        // watch folder path
        let rawWatch = defaults.string(forKey: PrefKey.watchFolderPath)
        let normalizedWatch = Preferences.normalizedWatchFolderPath(rawWatch)
        if rawWatch != normalizedWatch {
            defaults.set(normalizedWatch, forKey: PrefKey.watchFolderPath)
        }
        if normalizedWatch.isEmpty && defaults.bool(forKey: PrefKey.watchFolderEnabled) {
            defaults.set(false, forKey: PrefKey.watchFolderEnabled)
        }
    }

    /// Snapshot of the preferences used to create a libtorrent session.
    /// Reads the preferences without validating or persisting them. Startup
    /// validation is done once by `validateAllPreferences()`; runtime edits are
    /// validated by `applySettings()` before this is called. This keeps a
    /// single write path and avoids sanitizing/writing on every read.
    package nonisolated static func currentConfiguration(
        resolvedDownloadPathOverride: String? = nil
    ) -> SessionConfiguration {
        let defaults = Preferences.userDefaults
        let proxyEnabled = defaults.bool(forKey: PrefKey.proxyEnabled)
        let rawProxyPort = defaults.integer(forKey: PrefKey.proxyPort)
        let proxyPort: Int32
        if Preferences.isValidPort(rawProxyPort) {
            proxyPort = Int32(rawProxyPort)
        } else if proxyEnabled {
            proxyPort = Int32(clamping: rawProxyPort)
        } else {
            proxyPort = Int32(PrefDefault.proxyPort)
        }
        let rawHost = defaults.string(forKey: PrefKey.proxyHost)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // Never substitute 127.0.0.1 when the proxy is enabled and the host was
        // cleared: fail-closed requires rejecting an empty proxy host explicitly.
        let proxyHost = proxyEnabled ? rawHost : (rawHost.isEmpty ? PrefDefault.proxyHost : rawHost)

        let altSpeedEnabled = defaults.bool(forKey: PrefKey.altSpeedEnabled)
        let effectiveDownloadKB = defaults.integer(
            forKey: altSpeedEnabled ? PrefKey.altDownloadLimitKB : PrefKey.downloadLimitKB
        )
        let effectiveUploadKB = defaults.integer(
            forKey: altSpeedEnabled ? PrefKey.altUploadLimitKB : PrefKey.uploadLimitKB
        )

        return SessionConfiguration(
            downloadPath: resolvedDownloadPathOverride ?? Preferences.downloadPath,
            resumePath: Preferences.resumeDirectory.path,
            port: Preferences.validPort(defaults.integer(forKey: PrefKey.listenPort)),
            maxActive: Int32(
                min(
                    max(defaults.integer(forKey: PrefKey.maxActiveTorrents), 0),
                    Preferences.maximumActiveTorrents)),
            connectionsLimit: Int32(
                min(
                    max(defaults.integer(forKey: PrefKey.connectionsLimit), 1),
                    Preferences.maximumConnections)),
            downloadLimit: Preferences.limitBytes(fromKB: effectiveDownloadKB),
            uploadLimit: Preferences.limitBytes(fromKB: effectiveUploadKB),
            seedRatioLimit: Preferences.clampedSeedRatio(defaults.double(forKey: PrefKey.seedRatioLimit)),
            seedTimeLimitHours: Preferences.clampedSeedHours(defaults.integer(forKey: PrefKey.seedTimeLimitHours)),
            dht: defaults.bool(forKey: PrefKey.dhtEnabled),
            pex: defaults.bool(forKey: PrefKey.pexEnabled),
            lsd: defaults.bool(forKey: PrefKey.lsdEnabled),
            upnp: defaults.bool(forKey: PrefKey.upnpEnabled),
            utp: defaults.bool(forKey: PrefKey.utpEnabled),
            bindAddress: Preferences.startupBindAddress(defaults.string(forKey: PrefKey.bindAddress)),
            proxyEnabled: proxyEnabled,
            proxyHost: proxyHost,
            proxyPort: proxyPort,
            proxyUser: defaults.string(forKey: PrefKey.proxyUser) ?? "",
            proxyPassword: proxyEnabled
                ? Preferences.proxyPassword
                : "",
            proxyAllowDHT: defaults.bool(forKey: PrefKey.proxyAllowDHT)
        )
    }
}
