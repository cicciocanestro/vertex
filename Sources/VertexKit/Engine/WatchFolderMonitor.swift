import Darwin
import Foundation

private enum WatchFolderTrashError: Error {
    case sourceChanged
}

enum WatchImportDisposition: Sendable, Equatable {
    case trashSource
    case keepSourceAndIgnoreUntilModified
    case deferUntilReady
}

typealias WatchFolderImportHandler =
    @MainActor (URL, Data, @escaping @MainActor (WatchImportDisposition) -> Void) -> Void

/// Monitors a user-selected directory for `.torrent` files using macOS
/// `DispatchSourceFileSystemObject`. File inspection and trashing run on a
/// dedicated serial utility queue; candidate imports are dispatched to
/// `@MainActor`.
@MainActor
final class WatchFolderMonitor {
    struct FileSignature: Equatable, Sendable {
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
        let importHandler: WatchFolderImportHandler
        let trashHandler: @Sendable (URL, FileSignature, Data) throws -> Void

        var currentPath = ""
        var isEnabled = false
        var generation: UInt64 = 0
        var source: DispatchSourceFileSystemObject?
        var debounceWorkItem: DispatchWorkItem?
        var retryTimer: DispatchSourceTimer?
        var inFlightPaths: Set<String> = []
        var failedSignatures: [String: FileSignature] = [:]

        /// Files to look at again without waiting for a directory event: writing
        /// into an existing file does not produce one, so a slow copy that was
        /// empty, still growing or rejected would otherwise never be imported.
        private struct FollowUp {
            var signature: FileSignature?
            var attempts = 0
        }
        /// Consecutive looks at an unchanged file before giving up. With the
        /// default settle interval and the doubling delay this is about 5 minutes.
        private static let maxFollowUpAttempts = 15
        private static let maxFollowUpDelay: TimeInterval = 30
        private var followUps: [String: FollowUp] = [:]
        private var followUpWorkItem: DispatchWorkItem?

        init(
            settleInterval: TimeInterval,
            retryInterval: TimeInterval,
            importHandler: @escaping WatchFolderImportHandler,
            trashHandler: @escaping @Sendable (URL, FileSignature, Data) throws -> Void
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
            followUpWorkItem?.cancel()
            followUpWorkItem = nil
            followUps.removeAll()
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

        /// Records a file that needs another look. The attempts restart whenever
        /// the file changes, so a copy in progress is followed until it ends.
        private func noteFollowUpLocked(path: String, signature: FileSignature?, isFollowUp: Bool) {
            if let current = followUps[path], current.signature == signature {
                if isFollowUp { followUps[path]?.attempts += 1 }
            } else {
                followUps[path] = FollowUp(signature: signature)
            }
        }

        private func scheduleFollowUpLocked(expectedGeneration: UInt64) {
            followUpWorkItem?.cancel()
            followUpWorkItem = nil
            guard
                let attempts = followUps.values.map(\.attempts).min(),
                attempts < Self.maxFollowUpAttempts
            else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.generation == expectedGeneration, self.isEnabled else { return }
                self.followUpWorkItem = nil
                self.scanDirectoryLocked(expectedGeneration: expectedGeneration, isFollowUp: true)
            }
            followUpWorkItem = work
            let delay = min(settleInterval * pow(2, Double(attempts)), Self.maxFollowUpDelay)
            queue.asyncAfter(deadline: .now() + delay, execute: work)
        }

        /// A file is settled when it was last written before the settle interval,
        /// or when it has not changed since the previous look (which also covers
        /// a modification date in the future).
        private func isSettledLocked(path: String, signature: FileSignature) -> Bool {
            if let previous = followUps[path], previous.signature == signature { return true }
            let modified = Double(signature.mtimeSec) + Double(signature.mtimeNsec) / 1_000_000_000
            return Date().timeIntervalSince1970 - modified >= settleInterval
        }

        /// Signature of a regular file that may still become importable, or nil
        /// for symlinks, directories and files over the size cap.
        private func pendingSignature(path: String) -> FileSignature? {
            var fileStat = stat()
            guard Darwin.lstat(path, &fileStat) == 0,
                (fileStat.st_mode & S_IFMT) == S_IFREG,
                Int64(fileStat.st_size) <= Self.maxTorrentBytes
            else { return nil }
            return FileSignature(
                dev: fileStat.st_dev,
                ino: fileStat.st_ino,
                size: Int64(fileStat.st_size),
                mtimeSec: Int(fileStat.st_mtimespec.tv_sec),
                mtimeNsec: Int(fileStat.st_mtimespec.tv_nsec)
            )
        }

        private func scanDirectoryLocked(expectedGeneration: UInt64, isFollowUp: Bool = false) {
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
            followUps = followUps.filter { existingSet.contains($0.key) }
            defer { scheduleFollowUpLocked(expectedGeneration: expectedGeneration) }

            var candidates: [(url: URL, signature: FileSignature, contents: Data)] = []
            for name in names {
                guard !name.hasPrefix(".") else { continue }
                let fileURL = directoryURL.appendingPathComponent(name)
                guard fileURL.pathExtension.lowercased() == "torrent" else { continue }

                let path = fileURL.path
                if inFlightPaths.contains(path) { continue }
                guard let snapshot = readTorrentCandidate(path: path) else {
                    if let pending = pendingSignature(path: path) {
                        noteFollowUpLocked(path: path, signature: pending, isFollowUp: isFollowUp)
                    }
                    continue
                }
                if failedSignatures[path] == snapshot.signature
                    || !isSettledLocked(path: path, signature: snapshot.signature)
                {
                    noteFollowUpLocked(path: path, signature: snapshot.signature, isFollowUp: isFollowUp)
                    continue
                }

                followUps.removeValue(forKey: path)
                candidates.append((fileURL, snapshot.signature, snapshot.contents))
            }

            for candidate in candidates {
                let filePath = candidate.url.path
                let fileSig = candidate.signature
                inFlightPaths.insert(filePath)
                let handler = importHandler

                Task { @MainActor [weak self] in
                    handler(candidate.url, candidate.contents) { [weak self] disposition in
                        guard let self else { return }
                        self.completeImport(
                            url: candidate.url,
                            expectedSignature: fileSig,
                            expectedContents: candidate.contents,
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
            expectedContents: Data,
            expectedGeneration: UInt64,
            disposition: WatchImportDisposition
        ) {
            queue.async { [self] in
                inFlightPaths.remove(url.path)
                guard generation == expectedGeneration else { return }

                switch disposition {
                case .trashSource:
                    // Re-verify right before trashing so a concurrent
                    // replacement cannot trash an unrelated target. Full
                    // signature equality (device, inode, size, mtime): an
                    // inode recycled by the filesystem for the replacement
                    // file would still differ in mtime (and usually size).
                    guard let currentSig = regularTorrentSignature(path: url.path),
                        currentSig == expectedSignature
                    else {
                        return
                    }
                    do {
                        try trashHandler(url, expectedSignature, expectedContents)
                        failedSignatures.removeValue(forKey: url.path)
                    } catch {
                        failedSignatures[url.path] = currentSig
                        Log.engine.error(
                            "watch folder failed to trash imported file: \(error.localizedDescription, privacy: .private)"
                        )
                    }
                case .keepSourceAndIgnoreUntilModified:
                    failedSignatures[url.path] = expectedSignature
                    // It may be a copy that paused halfway: keep an eye on it.
                    noteFollowUpLocked(path: url.path, signature: expectedSignature, isFollowUp: false)
                    scheduleFollowUpLocked(expectedGeneration: expectedGeneration)
                case .deferUntilReady:
                    break
                }
            }
        }

        private func regularTorrentSignature(path: String) -> FileSignature? {
            guard let opened = openRegularTorrent(path: path) else { return nil }
            defer { Darwin.close(opened.fd) }
            return opened.signature
        }

        private func readTorrentCandidate(path: String) -> (signature: FileSignature, contents: Data)? {
            guard let opened = openRegularTorrent(path: path) else { return nil }
            defer { Darwin.close(opened.fd) }

            var contents = Data(count: Int(opened.signature.size))
            let bytesRead = contents.withUnsafeMutableBytes { buffer -> Int in
                guard let baseAddress = buffer.baseAddress else { return -1 }
                var total = 0
                while total < buffer.count {
                    let count = Darwin.read(
                        opened.fd,
                        baseAddress.advanced(by: total),
                        buffer.count - total
                    )
                    if count < 0, errno == EINTR { continue }
                    if count <= 0 { return -1 }
                    total += count
                }
                return total
            }
            guard bytesRead == contents.count else { return nil }

            var finalStat = stat()
            guard Darwin.fstat(opened.fd, &finalStat) == 0 else { return nil }
            let finalSignature = FileSignature(
                dev: finalStat.st_dev,
                ino: finalStat.st_ino,
                size: Int64(finalStat.st_size),
                mtimeSec: Int(finalStat.st_mtimespec.tv_sec),
                mtimeNsec: Int(finalStat.st_mtimespec.tv_nsec)
            )
            guard finalSignature == opened.signature else { return nil }
            return (opened.signature, contents)
        }

        private func openRegularTorrent(path: String) -> (fd: Int32, signature: FileSignature)? {
            let fd = Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { return nil }
            var fileStat = stat()
            guard Darwin.fstat(fd, &fileStat) == 0 else {
                Darwin.close(fd)
                return nil
            }
            guard (fileStat.st_mode & S_IFMT) == S_IFREG else {
                Darwin.close(fd)
                return nil
            }
            let size = Int64(fileStat.st_size)
            guard size > 0, size <= Self.maxTorrentBytes else {
                Darwin.close(fd)
                return nil
            }
            let signature = FileSignature(
                dev: fileStat.st_dev,
                ino: fileStat.st_ino,
                size: size,
                mtimeSec: Int(fileStat.st_mtimespec.tv_sec),
                mtimeNsec: Int(fileStat.st_mtimespec.tv_nsec)
            )
            return (fd, signature)
        }
    }

    private let worker: Worker

    init(
        settleInterval: TimeInterval = 0.35,
        retryInterval: TimeInterval = 5.0,
        importHandler: @escaping WatchFolderImportHandler,
        trashHandler: @escaping @Sendable (URL, FileSignature, Data) throws -> Void = { url, signature, contents in
            try WatchFolderMonitor.defaultTrashFile(
                at: url,
                expectedSignature: signature,
                expectedContents: contents
            )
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

    nonisolated static func defaultTrashFile(
        at url: URL,
        expectedSignature: FileSignature,
        expectedContents: Data
    ) throws {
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
            try verifyTrashedFile(
                at: candidate,
                source: url,
                expectedSignature: expectedSignature,
                expectedContents: expectedContents
            )
            return
        }

        var trashedURL: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &trashedURL)
        if let trashedURL {
            try verifyTrashedFile(
                at: trashedURL as URL,
                source: url,
                expectedSignature: expectedSignature,
                expectedContents: expectedContents
            )
        }
    }

    private nonisolated static func verifyTrashedFile(
        at trashedURL: URL,
        source: URL,
        expectedSignature: FileSignature,
        expectedContents: Data
    ) throws {
        let fd = Darwin.open(trashedURL.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        var fileStat = stat()
        let valid = fd >= 0 && Darwin.fstat(fd, &fileStat) == 0
        if valid {
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            let contents = try? handle.readToEnd()
            // Same-device identity requires inode AND mtime to match (an
            // inode recycled for a replacement file differs in mtime). A
            // cross-device trash copies the file, so identity legitimately
            // changes and the content comparison below is the real check.
            let identityMatches =
                fileStat.st_dev != expectedSignature.dev
                || (fileStat.st_ino == expectedSignature.ino
                    && Int(fileStat.st_mtimespec.tv_sec) == expectedSignature.mtimeSec
                    && Int(fileStat.st_mtimespec.tv_nsec) == expectedSignature.mtimeNsec)
            if (fileStat.st_mode & S_IFMT) == S_IFREG,
                Int64(fileStat.st_size) == expectedSignature.size,
                identityMatches,
                contents == expectedContents
            {
                return
            }
        } else if fd >= 0 {
            Darwin.close(fd)
        }

        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: source.path) {
            // Best-effort restore: move, else copy, so a verification
            // mismatch does not strand the import in the Trash when the
            // move itself is what fails.
            if (try? fileManager.moveItem(at: trashedURL, to: source)) == nil {
                try? fileManager.copyItem(at: trashedURL, to: source)
            }
        }
        throw WatchFolderTrashError.sourceChanged
    }
}
