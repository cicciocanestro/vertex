import AppKit
import SwiftUI
import VertexKit

@main
struct VertexApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        Preferences.registerDefaults()
        // Runs before any window or session: libtorrent opens its listening
        // sockets on session creation, and the inherited soft limit (256 on a
        // stock macOS) is lower than the connection ceiling the user can set.
        Preferences.raiseFileDescriptorLimit()
        DispatchQueue.global(qos: .utility).async {
            GeoIP.prewarm()
        }
    }

    var body: some Scene {
        Window("Vertex", id: "main") {
            RootView()
                .defaultAppStorage(Preferences.userDefaults)
                .frame(
                    minWidth: WindowMetrics.minimumWidth,
                    minHeight: WindowMetrics.minimumHeight
                )
                .background(WindowConfigurator())
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: initialWindowWidth, height: initialWindowHeight)
        .commands {
            AppCommands()
        }
    }

    private var initialWindowWidth: CGFloat {
        #if DEBUG
            if let raw = ProcessInfo.processInfo.environment["VERTEX_WINDOW_WIDTH"],
                let value = Double(raw), value >= Double(WindowMetrics.minimumWidth)
            {
                return CGFloat(value)
            }
        #endif
        return 1220
    }

    private var initialWindowHeight: CGFloat {
        #if DEBUG
            if let raw = ProcessInfo.processInfo.environment["VERTEX_WINDOW_HEIGHT"],
                let value = Double(raw), value >= Double(WindowMetrics.minimumHeight)
            {
                return CGFloat(value)
            }
        #endif
        return 800
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Apply the saved appearance before AppKit creates/shows the window, so
    /// the first frame is already in the right theme instead of transitioning
    /// from the system/restored snapshot.
    func applicationWillFinishLaunching(_ notification: Notification) {
        AppAppearance.apply()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        #if DEBUG
            if ProcessInfo.processInfo.environment["VERTEX_SNAPSHOT"] == nil {
                MenuBarController.shared.start()
            }
            scheduleSnapshotIfNeeded()
        #else
            MenuBarController.shared.start()
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            // A password typed just before quitting may still be waiting for
            // the Settings sheet's debounce: hiding the windows does not run
            // the sheet's own flush.
            PendingProxyPassword.flushForTermination()
            for window in sender.windows {
                window.orderOut(nil)
            }
            TorrentEngine.shared.shutdown {
                NSApp.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                window.makeKeyAndOrderFront(nil)
            }
            TorrentEngine.shared.openExternalURLs(urls)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            MenuBarController.openMainWindowHandler?()
            for window in sender.windows where window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
            }
        }
        return true
    }
}

#if DEBUG
    extension AppDelegate {
        private func scheduleSnapshotIfNeeded() {
            guard let path = ProcessInfo.processInfo.environment["VERTEX_SNAPSHOT"] else { return }

            Task { @MainActor in
                if let window = NSApp.keyWindow
                    ?? NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
                    let rawW = ProcessInfo.processInfo.environment["VERTEX_WINDOW_WIDTH"],
                    let widthVal = Double(rawW)
                {
                    let heightVal =
                        ProcessInfo.processInfo.environment["VERTEX_WINDOW_HEIGHT"].flatMap(Double.init)
                        ?? Double(window.frame.height)
                    window.setContentSize(NSSize(width: widthVal, height: heightVal))
                }

                try? await Task.sleep(nanoseconds: 2_200_000_000)

                if let window = NSApp.keyWindow
                    ?? NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
                    let view = window.contentView
                {
                    window.makeFirstResponder(nil)
                    window.display()
                    view.layoutSubtreeIfNeeded()
                    let scale = window.backingScaleFactor
                    let width = Int(view.bounds.width * scale)
                    let height = Int(view.bounds.height * scale)

                    if let layer = view.layer,
                        let context = CGContext(
                            data: nil,
                            width: width,
                            height: height,
                            bitsPerComponent: 8,
                            bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                        )
                    {
                        context.scaleBy(x: scale, y: scale)
                        context.translateBy(x: 0, y: view.bounds.height)
                        context.scaleBy(x: 1, y: -1)
                        layer.render(in: context)

                        if let image = context.makeImage(),
                            let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                        {
                            try? data.write(to: URL(fileURLWithPath: path))
                        }
                    }
                }

                exit(0)
            }
        }
    }
#endif
