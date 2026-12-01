import AppKit
import Combine
import SwiftUI

/// Native AppKit menu bar controller (`NSStatusItem` + `NSMenu`).
///
/// SwiftUI's `MenuBarExtra(.menu)` rebuilds every `NSMenuItem` on each `0.8 s`
/// engine poll while transfers are active, causing hover highlight glitches
/// under the cursor. Keeping persistent `NSMenuItem`s and freezing updates while
/// the menu is open avoids all AppKit tracking-loop flicker.
@MainActor
package final class MenuBarController: NSObject, NSMenuDelegate {
    package static let shared = MenuBarController()
    package static var openMainWindowHandler: (@MainActor () -> Void)?
    private static var pendingWindowCommand: AppCommand?

    package static func consumePendingCommand() {
        guard let command = pendingWindowCommand else { return }
        pendingWindowCommand = nil
        AppCommandDispatcher.post(command)
    }

    private let engine: TorrentEngine
    private let attachToSystemStatusBar: Bool

    private var statusItem: NSStatusItem?
    private var cancellables: Set<AnyCancellable> = []
    private var defaultsObserver: NSObjectProtocol?
    private var isStarted = false

    private var lastAltSpeed: Bool?
    private var lastLiveSpeed: String?
    private var hasCachedButtonState = false

    private lazy var vertexTemplateImage: NSImage = Self.makeVertexTemplateImage()
    private lazy var tortoiseTemplateImage: NSImage = {
        let image =
            NSImage(systemSymbolName: "tortoise.fill", accessibilityDescription: "Vertex")
            ?? Self.makeVertexTemplateImage()
        image.isTemplate = true
        return image
    }()

    package private(set) var isMenuOpen = false

    package let menu = NSMenu()
    package let transferItem: NSMenuItem
    package let libraryItem: NSMenuItem
    package let pauseAllItem: NSMenuItem
    package let resumeAllItem: NSMenuItem
    package let altSpeedItem: NSMenuItem
    package let openAppItem: NSMenuItem
    package let addMagnetItem: NSMenuItem
    package let settingsItem: NSMenuItem
    package let quitItem: NSMenuItem

    package init(engine: TorrentEngine = .shared, attachToSystemStatusBar: Bool = true) {
        self.engine = engine
        self.attachToSystemStatusBar = attachToSystemStatusBar

        self.transferItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        self.libraryItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        self.pauseAllItem = NSMenuItem(title: L("Pausa tutti"), action: nil, keyEquivalent: "")
        self.resumeAllItem = NSMenuItem(title: L("Riprendi tutti"), action: nil, keyEquivalent: "")
        self.altSpeedItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        self.openAppItem = NSMenuItem(title: L("Apri Vertex"), action: nil, keyEquivalent: "")
        self.addMagnetItem = NSMenuItem(title: L("Aggiungi link magnet…"), action: nil, keyEquivalent: "")
        self.settingsItem = NSMenuItem(title: L("Impostazioni…"), action: nil, keyEquivalent: "")
        self.quitItem = NSMenuItem(title: L("Esci da Vertex"), action: nil, keyEquivalent: "q")

        super.init()

        menu.autoenablesItems = false
        menu.delegate = self

        transferItem.isEnabled = false
        libraryItem.isEnabled = false

        pauseAllItem.target = self
        pauseAllItem.action = #selector(handlePauseAll)

        resumeAllItem.target = self
        resumeAllItem.action = #selector(handleResumeAll)

        altSpeedItem.target = self
        altSpeedItem.action = #selector(handleToggleAltSpeed)

        openAppItem.target = self
        openAppItem.action = #selector(handleOpenApp)

        addMagnetItem.target = self
        addMagnetItem.action = #selector(handleAddMagnet)

        settingsItem.target = self
        settingsItem.action = #selector(handleSettings)

        quitItem.target = self
        quitItem.action = #selector(handleQuit)
        quitItem.keyEquivalentModifierMask = [.command]

        menu.addItem(transferItem)
        menu.addItem(libraryItem)
        menu.addItem(.separator())
        menu.addItem(pauseAllItem)
        menu.addItem(resumeAllItem)
        menu.addItem(.separator())
        menu.addItem(altSpeedItem)
        menu.addItem(.separator())
        menu.addItem(openAppItem)
        menu.addItem(addMagnetItem)
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(quitItem)

        refreshMenuItems()
    }

    package func start() {
        guard attachToSystemStatusBar, !isStarted else { return }
        isStarted = true

        engine.$pollState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshStatusButtonIfNeeded()
            }
            .store(in: &cancellables)

        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: Preferences.userDefaults,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncStatusItemVisibility()
                self?.refreshStatusButtonIfNeeded()
            }
        }

        syncStatusItemVisibility()
        refreshStatusButtonIfNeeded(force: true)
    }

    package func refreshMenuItems() {
        let infoFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        let transferText = MenuBarPresentation.transferSummary(
            downloadRate: engine.stats.downloadRate,
            uploadRate: engine.stats.uploadRate
        )
        let libraryText = MenuBarPresentation.librarySummary(
            activeCount: engine.stats.active,
            totalCount: engine.torrents.count
        )
        let secondaryAttrs: [NSAttributedString.Key: Any] = [
            .font: infoFont,
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        transferItem.attributedTitle = NSAttributedString(string: transferText, attributes: secondaryAttrs)
        libraryItem.attributedTitle = NSAttributedString(string: libraryText, attributes: secondaryAttrs)

        pauseAllItem.isEnabled = engine.hasActiveOrQueuedTorrents
        resumeAllItem.isEnabled = engine.hasPausedTorrents

        let defaults = Preferences.userDefaults
        let altEnabled = defaults.bool(forKey: PrefKey.altSpeedEnabled)
        let altDownKB = defaults.integer(forKey: PrefKey.altDownloadLimitKB)
        let altUpKB = defaults.integer(forKey: PrefKey.altUploadLimitKB)
        altSpeedItem.title = LF(
            "Modalità velocità ridotta (↓ %ld · ↑ %ld KB/s)",
            altDownKB,
            altUpKB
        )
        altSpeedItem.state = altEnabled ? .on : .off
    }

    private func syncStatusItemVisibility() {
        guard attachToSystemStatusBar else { return }
        let enabled = Preferences.userDefaults.bool(forKey: PrefKey.menuBarExtraEnabled)
        if enabled {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.menu = menu
                statusItem = item
                hasCachedButtonState = false
                refreshStatusButtonIfNeeded(force: true)
            }
        } else if let existing = statusItem {
            NSStatusBar.system.removeStatusItem(existing)
            statusItem = nil
            hasCachedButtonState = false
        }
    }

    private func refreshStatusButtonIfNeeded(force: Bool = false) {
        guard attachToSystemStatusBar, let button = statusItem?.button else { return }
        if !force && isMenuOpen { return }

        let altEnabled = Preferences.userDefaults.bool(forKey: PrefKey.altSpeedEnabled)
        let liveSpeed = MenuBarPresentation.liveSpeedLabel(
            downloadRate: engine.stats.downloadRate,
            uploadRate: engine.stats.uploadRate
        )
        if !force, hasCachedButtonState, lastAltSpeed == altEnabled, lastLiveSpeed == liveSpeed {
            return
        }
        hasCachedButtonState = true
        lastAltSpeed = altEnabled
        lastLiveSpeed = liveSpeed

        button.image = altEnabled ? tortoiseTemplateImage : vertexTemplateImage
        if let liveSpeed {
            button.imagePosition = .imageLeading
            button.attributedTitle = NSAttributedString(
                string: " " + liveSpeed,
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
                ]
            )
        } else {
            button.imagePosition = .imageOnly
            button.attributedTitle = NSAttributedString(string: "")
        }
    }

    nonisolated package func menuWillOpen(_ menu: NSMenu) {
        MainActor.assumeIsolated {
            isMenuOpen = true
            refreshMenuItems()
        }
    }

    nonisolated package func menuDidClose(_ menu: NSMenu) {
        MainActor.assumeIsolated {
            isMenuOpen = false
            refreshStatusButtonIfNeeded(force: true)
        }
    }

    @objc private func handlePauseAll() {
        engine.pauseAll()
    }

    @objc private func handleResumeAll() {
        engine.resumeAll()
    }

    @objc private func handleToggleAltSpeed() {
        let next = !Preferences.userDefaults.bool(forKey: PrefKey.altSpeedEnabled)
        engine.setAltSpeedEnabled(next)
        refreshStatusButtonIfNeeded(force: true)
    }

    @objc private func handleOpenApp() {
        activateMainWindow()
    }

    @objc private func handleAddMagnet() {
        activateMainWindow(then: .addMagnet)
    }

    @objc private func handleSettings() {
        activateMainWindow(then: .settings)
    }

    @objc private func handleQuit() {
        NSApp.terminate(nil)
    }

    private func activateMainWindow(then command: AppCommand? = nil) {
        let hasVisibleMainWindow = NSApp.windows.contains { $0.canBecomeMain && $0.isVisible }
        if !hasVisibleMainWindow, let command {
            Self.pendingWindowCommand = command
        }
        Self.openMainWindowHandler?()
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows where window.canBecomeMain {
            window.makeKeyAndOrderFront(nil)
        }
        if let command, hasVisibleMainWindow {
            DispatchQueue.main.async {
                Self.pendingWindowCommand = nil
                AppCommandDispatcher.post(command)
            }
        } else if command != nil {
            // Also post asynchronously in case SwiftUI reuses the mounted RootView.
            DispatchQueue.main.async {
                Self.consumePendingCommand()
            }
        }
    }

    private static func makeVertexTemplateImage() -> NSImage {
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size, flipped: false) { bounds in
            let rect = bounds.insetBy(dx: 1.5, dy: 1.5)
            let rounded = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
            rounded.lineWidth = 1.4
            NSColor.black.setStroke()
            rounded.stroke()

            let vPath = NSBezierPath()
            vPath.lineWidth = 1.65
            vPath.lineCapStyle = .round
            vPath.lineJoinStyle = .round
            vPath.move(to: NSPoint(x: bounds.midX - 3.6, y: bounds.midY + 2.4))
            vPath.line(to: NSPoint(x: bounds.midX, y: bounds.midY - 2.8))
            vPath.line(to: NSPoint(x: bounds.midX + 3.6, y: bounds.midY + 2.4))
            vPath.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}

package struct MenuBarStatusLabel: View {
    @ObservedObject var engine: TorrentEngine
    @AppStorage(PrefKey.altSpeedEnabled) private var altSpeedEnabled = PrefDefault.altSpeedEnabled

    package init(engine: TorrentEngine = .shared) {
        self.engine = engine
    }

    package var body: some View {
        HStack(spacing: 4) {
            if altSpeedEnabled {
                Image(systemName: "tortoise.fill")
                    .font(Typography.captionMediumText)
            } else {
                VMark()
                    .stroke(
                        Color.primary,
                        style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: 10, height: 8)
            }
            if let liveSpeed = MenuBarPresentation.liveSpeedLabel(
                downloadRate: engine.stats.downloadRate,
                uploadRate: engine.stats.uploadRate
            ) {
                Text(verbatim: liveSpeed)
                    .font(Typography.captionMediumRoundedText)
                    .monospacedDigit()
            }
        }
    }
}
