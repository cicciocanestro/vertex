import AppKit
import SwiftUI

struct SettingsSheet: View {
    @ObservedObject var engine: TorrentEngine

    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    @AppStorage(PrefKey.downloadPath) var downloadPath = PrefDefault.downloadPath
    @AppStorage(PrefKey.watchFolderEnabled) var watchFolderEnabled = PrefDefault.watchFolderEnabled
    @AppStorage(PrefKey.watchFolderPath) var watchFolderPath = PrefDefault.watchFolderPath
    @AppStorage(PrefKey.moveCompletedEnabled) var moveCompletedEnabled = PrefDefault.moveCompletedEnabled
    @AppStorage(PrefKey.moveCompletedPath) var moveCompletedPath = PrefDefault.moveCompletedPath
    @AppStorage(PrefKey.downloadLimitKB) var downloadLimitKB = PrefDefault.downloadLimitKB
    @AppStorage(PrefKey.uploadLimitKB) var uploadLimitKB = PrefDefault.uploadLimitKB
    @AppStorage(PrefKey.altSpeedEnabled) var altSpeedEnabled = PrefDefault.altSpeedEnabled
    @AppStorage(PrefKey.altDownloadLimitKB) var altDownloadLimitKB = PrefDefault.altDownloadLimitKB
    @AppStorage(PrefKey.altUploadLimitKB) var altUploadLimitKB = PrefDefault.altUploadLimitKB
    @AppStorage(PrefKey.listenPort) var listenPort = PrefDefault.listenPort
    @AppStorage(PrefKey.maxActiveTorrents) var maxActiveTorrents = PrefDefault.maxActiveTorrents
    @AppStorage(PrefKey.connectionsLimit) var connectionsLimit = PrefDefault.connectionsLimit
    @AppStorage(PrefKey.bindAddress) var bindAddress = PrefDefault.bindAddress
    @AppStorage(PrefKey.bindInterfaceName) var bindInterfaceName = PrefDefault.bindInterfaceName
    @AppStorage(PrefKey.dhtEnabled) var dhtEnabled = PrefDefault.dhtEnabled
    @AppStorage(PrefKey.pexEnabled) var pexEnabled = PrefDefault.pexEnabled
    @AppStorage(PrefKey.lsdEnabled) var lsdEnabled = PrefDefault.lsdEnabled
    @AppStorage(PrefKey.upnpEnabled) var upnpEnabled = PrefDefault.upnpEnabled
    @AppStorage(PrefKey.utpEnabled) var utpEnabled = PrefDefault.utpEnabled
    @AppStorage(PrefKey.startPaused) var startPaused = PrefDefault.startPaused
    @AppStorage(PrefKey.sequentialDefault) var sequentialDefault = PrefDefault.sequentialDefault
    @AppStorage(PrefKey.seedRatioLimit) var seedRatioLimit = PrefDefault.seedRatioLimit
    @AppStorage(PrefKey.seedTimeLimitHours) var seedTimeLimitHours = PrefDefault.seedTimeLimitHours
    @AppStorage(PrefKey.preventSleep) var preventSleep = PrefDefault.preventSleep
    @AppStorage(PrefKey.notificationsEnabled) var notificationsEnabled = PrefDefault.notificationsEnabled
    @AppStorage(PrefKey.menuBarExtraEnabled) var menuBarExtraEnabled = PrefDefault.menuBarExtraEnabled
    @AppStorage(PrefKey.uiDensity) var densityRaw = PrefDefault.uiDensity
    @AppStorage(PrefKey.proxyEnabled) var proxyEnabled = PrefDefault.proxyEnabled
    @AppStorage(PrefKey.proxyHost) var proxyHost = PrefDefault.proxyHost
    @AppStorage(PrefKey.proxyPort) var proxyPort = PrefDefault.proxyPort
    @AppStorage(PrefKey.proxyUser) var proxyUser = PrefDefault.proxyUser
    @AppStorage(PrefKey.proxyPasswordInFile) var proxyPasswordInFile = PrefDefault.proxyPasswordInFile
    @AppStorage(PrefKey.proxyAllowDHT) var proxyAllowDHT = PrefDefault.proxyAllowDHT
    @StateObject var confirmingProxyDHT = UIState(false)
    /// The proxy password lives in the Keychain, not in UserDefaults. The field
    /// is edited locally and written after a short debounce (or on close) so a
    /// keystroke does not hit the keychain.
    @StateObject var proxyPasswordValue = UIState(
        Preferences.userDefaults.bool(forKey: PrefKey.proxyEnabled) ? Preferences.proxyPassword : ""
    )
    @StateObject var proxyPasswordDirty = UIState(false)
    @StateObject var suppressNextPasswordSave = UIState(false)
    @StateObject var proxyPasswordSaveTask = UIState<Task<Void, Never>?>(nil)
    /// The raw appearance string is kept in UserDefaults; we bridge it to the
    /// enum for the picker and back so the `SegmentedPicker` works with the
    /// enum type directly.
    @AppStorage(PrefKey.appearance) var appearanceRaw = PrefDefault.appearance
    var appearance: Binding<AppearanceOption> {
        Binding(
            get: { AppearanceOption(rawValue: appearanceRaw) ?? .system },
            set: { appearanceRaw = $0.rawValue }
        )
    }

    /// Interfaces are read once per presentation (in `handleOnAppear`)
    /// instead of on every render: a `@StateObject` default expression is
    /// re-evaluated on every struct construction and would re-run
    /// `getifaddrs` per body evaluation while the sheet is open.
    @StateObject var interfaces = UIState<[NetworkInterface]>([])
    /// False until `handleOnAppear` first populates `interfaces`: the
    /// binding label must not claim "(non disponibile)" on the first frame.
    @StateObject var interfacesLoaded = UIState(false)

    /// Placeholders for the proxy fields: technical literals, not localized. A
    /// `String` (not a literal) selects the non-localizing TextField overload.
    static let proxyHostPlaceholder = "127.0.0.1"
    static let proxyPortPlaceholder = "1080"
    @StateObject var selectedSection = UIState<SettingsSection>(.folders)

    let onClose: () -> Void
    let onOpenDiagnostics: () -> Void

    init(
        engine: TorrentEngine,
        initialSection: SettingsSection = .folders,
        onClose: @escaping () -> Void,
        onOpenDiagnostics: @escaping () -> Void
    ) {
        _engine = ObservedObject(wrappedValue: engine)
        _selectedSection = StateObject(wrappedValue: UIState(initialSection))
        self.onClose = onClose
        self.onOpenDiagnostics = onOpenDiagnostics
    }

}
