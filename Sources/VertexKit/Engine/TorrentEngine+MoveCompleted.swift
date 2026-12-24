import Foundation

// Moving a download to another folder once it completes.

extension TorrentEngine {
    /// The folder completed downloads go to, nil when the option is off.
    var moveCompletedDestination: String? {
        let defaults = Preferences.userDefaults
        guard defaults.bool(forKey: PrefKey.moveCompletedEnabled) else { return nil }
        let path = Preferences.normalizedWatchFolderPath(defaults.string(forKey: PrefKey.moveCompletedPath))
        return path.isEmpty ? nil : path
    }

    /// Only downloads in the default folder move: a folder chosen for one
    /// torrent stays its folder.
    nonisolated static func movesWhenComplete(savePath: String, downloadFolder: String) -> Bool {
        !savePath.isEmpty
            && URL(fileURLWithPath: savePath).standardizedFileURL.path
                == URL(fileURLWithPath: downloadFolder).standardizedFileURL.path
    }

    func moveCompleted(_ torrents: [Torrent]) {
        guard let destination = moveCompletedDestination else { return }
        let downloadFolder = Preferences.resolvedDownloadPath(defaultDestinationFallback)
        let movable = torrents.filter {
            Self.movesWhenComplete(savePath: $0.savePath, downloadFolder: downloadFolder)
        }
        guard !movable.isEmpty else { return }

        Task { [weak self] in
            // Never create the folder: with its disk unplugged that would leave
            // a copy on the internal one.
            let available = await Task.detached(priority: .utility) {
                var isDirectory: ObjCBool = false
                return FileManager.default.fileExists(atPath: destination, isDirectory: &isDirectory)
                    && isDirectory.boolValue
            }.value
            guard let self else { return }
            guard available else {
                self.showToast(
                    L("Download non spostato: la cartella non è disponibile"),
                    kind: .error,
                    detail: destination
                )
                return
            }
            for torrent in movable {
                self.moveStorage(torrent, to: destination)
            }
        }
    }
}
