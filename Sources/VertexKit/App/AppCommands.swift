import AppKit
import SwiftUI

extension Notification.Name {
    static let vertexAddFile = Notification.Name("vertex.addFile")
    static let vertexAddMagnet = Notification.Name("vertex.addMagnet")
    static let vertexPasteMagnet = Notification.Name("vertex.pasteMagnet")
    static let vertexPauseResume = Notification.Name("vertex.pauseResume")
    static let vertexRemove = Notification.Name("vertex.remove")
    static let vertexReveal = Notification.Name("vertex.reveal")
    static let vertexMoveStorage = Notification.Name("vertex.moveStorage")
    static let vertexRename = Notification.Name("vertex.rename")
    static let vertexCopyMagnet = Notification.Name("vertex.copyMagnet")
    static let vertexRecheck = Notification.Name("vertex.recheck")
    static let vertexFind = Notification.Name("vertex.find")
    static let vertexToggleInspector = Notification.Name("vertex.toggleInspector")
    static let vertexSettings = Notification.Name("vertex.settings")
    static let vertexDiagnostics = Notification.Name("vertex.diagnostics")
    static let vertexFilter = Notification.Name("vertex.filter")
}

/// Menu actions exposed by the app. Keeping the notification mapping in one
/// place makes it testable and avoids duplicating the filter raw values in the
/// menu definitions.
enum AppCommand: Equatable {
    case addFile
    case addMagnet
    case pasteMagnet
    case pauseResume
    case reveal
    case moveStorage
    case rename
    case copyMagnet
    case recheck
    case remove
    case find
    case toggleInspector
    case diagnostics
    case settings
    case filter(TorrentFilter)

    /// Every notification the app can receive, used by the single subscription
    /// in `RootView` so adding a command does not require a new `onReceive`.
    static let notifications: [Notification.Name] = [
        .vertexAddFile,
        .vertexAddMagnet,
        .vertexPasteMagnet,
        .vertexPauseResume,
        .vertexRemove,
        .vertexReveal,
        .vertexMoveStorage,
        .vertexRename,
        .vertexCopyMagnet,
        .vertexRecheck,
        .vertexFind,
        .vertexToggleInspector,
        .vertexSettings,
        .vertexDiagnostics,
        .vertexFilter,
    ]

    var notification: Notification.Name {
        switch self {
        case .addFile: return .vertexAddFile
        case .addMagnet: return .vertexAddMagnet
        case .pasteMagnet: return .vertexPasteMagnet
        case .pauseResume: return .vertexPauseResume
        case .reveal: return .vertexReveal
        case .moveStorage: return .vertexMoveStorage
        case .rename: return .vertexRename
        case .copyMagnet: return .vertexCopyMagnet
        case .recheck: return .vertexRecheck
        case .remove: return .vertexRemove
        case .find: return .vertexFind
        case .toggleInspector: return .vertexToggleInspector
        case .diagnostics: return .vertexDiagnostics
        case .settings: return .vertexSettings
        case .filter: return .vertexFilter
        }
    }

    /// Payload attached to the notification, if the command needs one.
    var object: String? {
        guard case .filter(let filter) = self else { return nil }
        return filter.rawValue
    }
}

enum AppCommandDispatcher {
    static func post(_ command: AppCommand, to center: NotificationCenter = .default) {
        center.post(name: command.notification, object: command.object)
    }
}

package struct AppCommands: Commands {
    package init() {}

    package var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(L("Aggiungi file .torrent…")) {
                post(.addFile)
            }
            .keyboardShortcut("o", modifiers: .command)

            Button(L("Aggiungi link magnet…")) {
                post(.addMagnet)
            }
            .keyboardShortcut("n", modifiers: .command)

            Button(L("Incolla magnet dagli appunti")) {
                post(.pasteMagnet)
            }
            .keyboardShortcut("v", modifiers: [.command, .shift])
        }

        CommandMenu(L("Torrent")) {
            Button(L("Pausa / Riprendi")) {
                post(.pauseResume)
            }
            .keyboardShortcut("p", modifiers: .command)

            Button(L("Mostra nel Finder")) {
                post(.reveal)
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])

            Button(L("Sposta file…")) {
                post(.moveStorage)
            }

            Button(L("Rinomina…")) {
                post(.rename)
            }

            Button(L("Copia link magnet")) {
                post(.copyMagnet)
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])

            Button(L("Verifica file")) {
                post(.recheck)
            }

            Divider()

            Button(L("Rimuovi…")) {
                post(.remove)
            }
            .keyboardShortcut(.delete, modifiers: .command)
        }

        CommandMenu(L("Vista")) {
            Button(L("Cerca")) {
                post(.find)
            }
            .keyboardShortcut("f", modifiers: .command)

            Button(L("Mostra / nascondi dettagli")) {
                post(.toggleInspector)
            }
            .keyboardShortcut("i", modifiers: .command)

            Button(L("Diagnostica rete…")) {
                post(.diagnostics)
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])

            Divider()

            ForEach(Array(TorrentFilter.allCases.enumerated()), id: \.element) { index, filter in
                Button(filter.label) { post(.filter(filter)) }
                    .keyboardShortcut(
                        KeyEquivalent(Character(String(index + 1))),
                        modifiers: .command
                    )
            }
        }

        CommandGroup(replacing: .appInfo) {
            Button(L("Informazioni su Vertex")) {
                NSApp.orderFrontStandardAboutPanel(nil)
            }
            Button(L("Controlla aggiornamenti…")) {
                if let url = AppInfo.releasesURL { NSWorkspace.shared.open(url) }
            }

            Button(L("Licenze open source")) {
                openLicenses()
            }
        }

        CommandGroup(replacing: .appSettings) {
            Button(L("Impostazioni…")) {
                post(.settings)
            }
            .keyboardShortcut(",", modifiers: .command)
        }
    }

    private func post(_ command: AppCommand) {
        AppCommandDispatcher.post(command)
    }

    private func openLicenses() {
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("Licenses") else {
            return
        }
        NSWorkspace.shared.open(folder)
    }
}
