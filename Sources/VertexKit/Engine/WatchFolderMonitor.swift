import Darwin
import Foundation

enum WatchImportDisposition: Sendable, Equatable {
    case trashSource
    case keepSourceAndIgnoreUntilModified
    case deferUntilReady
}

/// Monitors a user-selected directory for `.torrent` files using macOS
/// `DispatchSourceFileSystemObject`. File inspection and trashing run on a
/// dedicated serial utility queue; candidate imports are dispatched to
/// `@MainActor`.
@MainActor
final class WatchFolderMonitor {
    private struct FileSignature: Equatable, Sendable {
        let dev: dev_t
        let ino: ino_t
        let size: Int64
        let mtimeSec: Int
        let mtimeNsec: Int
    }

    private final class Worker: @unchecked Sendable {
        static let maxTorrentBytes: Int64 = 10 * 1024 * 1024

        let queue = DispatchQueue(label: "app.vertex.torrent.watchfolder", qos: .utility)
        let settleInterval: TimeInterval
        let retryInterval: TimeInterval
        let importHandler: @MainActor (URL, @escaping @MainActor (WatchImportDisposition) -> Void) -> Void
        let trashHandler: @Sendable (URL) throws -> Void

        var currentPath = ""
        var isEnabled = false
        var generation: UInt64 = 0
        var source: DispatchSourceFileSystemObject?
        var debounceWorkItem: DispatchWorkItem?
        var retryTimer: DispatchSourceTimer?
        var inFlightPaths: Set<String> = []
        var failedSignatures: [String: FileSignature] = [:]

        init(
            settleInterval: TimeInterval,
            retryInterval: TimeInterval,
            importHandler: @escaping @MainActor (URL, @escaping @MainActor (WatchImportDisposition) -> Void) -> Void,
            trashHandler: @escaping @Sendable (URL) throws -> Void
        ) {
            self.settleInterval = settleInterval
            self.retryInterval = retryInterval
            self.importHandler = importHandler
            self.trashHandler = trashHandler
        }

        func configure(enabled: Bool, path: String) {
            let normalized = Preferences.normalizedWatchFolderPath(path)
            queue.async { [self] in
                guard isEnabled != enabled || currentPath != normalized else {
                    if enabled && source == nil && retryTimer == nil {
                        startWatchingLocked()
                    }
                    return
                }
                teardownLocked()
                isEnabled = enabled
                currentPath = normalized
                inFlightPaths.removeAll()
                failedSignatures.removeAll()
                generation &+= 1
                if enabled && !normalized.isEmpty {
                    startWatchingLocked()
                }
            }
        }

        func triggerScan() {
            queue.async { [self] in
                guard isEnabled, !currentPath.isEmpty else { return }
                if source == nil {
                    startWatchingLocked()
                } else {
                    scanDirectoryLocked(expectedGeneration: generation)
                }
            }
        }

        func stop() {
            queue.async { [self] in
                teardownLocked()
                isEnabled = false
                currentPath = ""
                inFlightPaths.removeAll()
                failedSignatures.removeAll()
                generation &+= 1
            }
        }

        private func teardownLocked() {
            debounceWorkItem?.cancel()
            debounceWorkItem = nil
            retryTimer?.cancel()
            retryTimer = nil
            source?.cancel()
            source = nil
        }

        private func startWatchingLocked() {
            teardownLocked()
            let path = currentPath
            let expectedGen = generation
            guard !path.isEmpty else { return }

            var dirStat = stat()
            guard Darwin.lstat(path, &dirStat) == 0,
                (dirStat.st_mode & S_IFMT) == S_IFDIR
            else {
                scheduleRetryLocked(expectedGeneration: expectedGen)
                return
            }

            let fd = Darwin.open(path, O_EVTONLY | O_DIRECTORY | O_NOFOLLOW)
            guard fd >= 0 else {
                scheduleRetryLocked(expectedGeneration: expectedGen)
                return
            }

            let fsSource = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .extend, .rename, .delete, .attrib, .revoke],
                queue: queue
            )
            fsSource.setEventHandler { [weak self, weak fsSource] in
                guard let self, self.source === fsSource, self.generation == expectedGen else { return }
                let flags = fsSource?.data ?? []
                if !flags.intersection([.delete, .rename, .revoke]).isEmpty {
                    self.teardownLocked()
                    self.scheduleRetryLocked(expectedGeneration: expectedGen)
                    return
                }
                self.scheduleDebouncedScanLocked(expectedGeneration: expectedGen)
            }
            fsSource.setCancelHandler {
                Darwin.close(fd)
            }
            source = fsSource
            fsSource.resume()

            // Pick up `.torrent` files that arrived while Vertex was closed.
            scanDirectoryLocked(expectedGeneration: expectedGen)
        }

        private func scheduleRetryLocked(expectedGeneration: UInt64) {
            guard retryTimer == nil, isEnabled, !currentPath.isEmpty else { return }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + retryInterval, repeating: retryInterval)
            timer.setEventHandler { [weak self] in
                guard let self, self.isEnabled, self.generation == expectedGeneration else { return }
                var dirStat = stat()
                if Darwin.lstat(self.currentPath, &dirStat) == 0,
                    (dirStat.st_mode & S_IFMT) == S_IFDIR
                {
                    self.startWatchingLocked()
                }
            }
            retryTimer = timer
            timer.resume()
        }

        private func scheduleDebouncedScanLocked(expectedGeneration: UInt64) {
            debounceWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.generation == expectedGeneration, self.isEnabled else { return }
                self.debounceWorkItem = nil
                self.scanDirectoryLocked(expectedGeneration: expectedGeneration)
            }
            debounceWorkItem = work
            queue.asyncAfter(deadline: .now() + settleInterval, execute: work)
        }

        private func scanDirectoryLocked(expectedGeneration: UInt64) {
            guard isEnabled, generation == expectedGeneration, !currentPath.isEmpty else { return }

            let directoryURL = URL(fileURLWithPath: currentPath, isDirectory: true)
            let names: [String]
            do {
                names = try FileManager.default.contentsOfDirectory(atPath: currentPath).sorted()
            } catch {
                return
            }

            let existingSet = Set(names.map { directoryURL.appendingPathComponent($0).path })
            failedSignatures = failedSignatures.filter { existingSet.contains($0.key) }

            var candidates: [(url: URL, signature: FileSignature)] = []
            for name in names {
                guard !name.hasPrefix(".") else { continue }
                let fileURL = directoryURL.appendingPathComponent(name)
                guard fileURL.pathExtension.lowercased() == "torrent" else { continue }

                guard let signature = regularTorrentSignature(path: fileURL.path) else { continue }
                if inFlightPaths.contains(fileURL.path) { continue }
                if failedSignatures[fileURL.path] == signature { continue }

                candidates.append((fileURL, signature))
            }

            for candidate in candidates {
                let filePath = candidate.url.path
                let fileSig = candidate.signature
                inFlightPaths.insert(filePath)
                let handler = importHandler

                Task { @MainActor [weak self] in
                    handler(candidate.url) { [weak self] disposition in
                        guard let self else { return }
                        self.completeImport(
                            url: candidate.url,
                            expectedSignature: fileSig,
                            expectedGeneration: expectedGeneration,
                            disposition: disposition
                        )
                    }
                }
            }
        }

        func completeImport(
            url: URL,
            expectedSignature: FileSignature,
            expectedGeneration: UInt64,
            disposition: WatchImportDisposition
        ) {
            queue.async { [self] in
                inFlightPaths.remove(url.path)
                guard generation == expectedGeneration else { return }

                switch disposition {
                case .trashSource:
                    // Re-verify with lstat right before trashing so a concurrent
                    // replacement with a symlink cannot trash an unrelated target.
                    guard let currentSig = regularTorrentSignature(path: url.path),
                        currentSig.dev == expectedSignature.dev,
                        currentSig.ino == expectedSignature.ino
                    else {
                        return
                    }
                    do {
                        try trashHandler(url)
                        failedSignatures.removeValue(forKey: url.path)
                    } catch {
                        failedSignatures[url.path] = currentSig
                        Log.engine.error(
                            "watch folder failed to trash imported file: \(error.localizedDescription, privacy: .private)"
                        )
                    }
                case .keepSourceAndIgnoreUntilModified:
                    failedSignatures[url.path] = expectedSignature
                case .deferUntilReady:
                    break
                }
            }
        }

        private func regularTorrentSignature(path: String) -> FileSignature? {
            var fileStat = stat()
            guard Darwin.lstat(path, &fileStat) == 0 else { return nil }
            guard (fileStat.st_mode & S_IFMT) == S_IFREG else { return nil }
            let size = Int64(fileStat.st_size)
            guard size > 0, size <= Self.maxTorrentBytes else { return nil }
            return FileSignature(
                dev: fileStat.st_dev,
                ino: fileStat.st_ino,
                size: size,
                mtimeSec: Int(fileStat.st_mtimespec.tv_sec),
                mtimeNsec: Int(fileStat.st_mtimespec.tv_nsec)
            )
        }
    }

    private let worker: Worker

    init(
        settleInterval: TimeInterval = 0.35,
        retryInterval: TimeInterval = 5.0,
        importHandler: @escaping @MainActor (URL, @escaping @MainActor (WatchImportDisposition) -> Void) -> Void,
        trashHandler: @escaping @Sendable (URL) throws -> Void = { url in
            try WatchFolderMonitor.defaultTrashFile(at: url)
        }
    ) {
        self.worker = Worker(
            settleInterval: settleInterval,
            retryInterval: retryInterval,
            importHandler: importHandler,
            trashHandler: trashHandler
        )
    }

    func configure(enabled: Bool, path: String) {
        worker.configure(enabled: enabled, path: path)
    }

    func triggerScan() {
        worker.triggerScan()
    }

    func stop() {
        worker.stop()
    }

    deinit {
        worker.stop()
    }

    nonisolated static func defaultTrashFile(at url: URL) throws {
        // When hermetic environment variables isolate Vertex (tests / check-launch),
        // move imported `.torrent` files into `$VERTEX_DATA_DIR/.Trash` instead of
        // the user's real `~/.Trash`.
        if let dataDir = ProcessInfo.processInfo.environment["VERTEX_DATA_DIR"],
            !dataDir.isEmpty
        {
            let fileManager = FileManager.default
            let trashDir = URL(fileURLWithPath: dataDir, isDirectory: true)
                .appendingPathComponent(".Trash", isDirectory: true)
            try fileManager.createDirectory(at: trashDir, withIntermediateDirectories: true)

            let baseName = url.deletingPathExtension().lastPathComponent
            let ext = url.pathExtension
            var candidate = trashDir.appendingPathComponent(url.lastPathComponent)
            var counter = 2
            while fileManager.fileExists(atPath: candidate.path) {
                let filename = ext.isEmpty ? "\(baseName)-\(counter)" : "\(baseName)-\(counter).\(ext)"
                candidate = trashDir.appendingPathComponent(filename)
                counter += 1
            }
            try fileManager.moveItem(at: url, to: candidate)
            return
        }

        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }
}
