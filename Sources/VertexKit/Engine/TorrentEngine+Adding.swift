import AppKit
import CTorrent
import Foundation

// Adding torrents: magnet links, .torrent files, the watch folder and URLs opened from outside.
extension TorrentEngine {
    /// Adds every magnet in `text`. One behaves exactly like `addMagnet`; several
    /// are added in order and summed up in one notice. `completion` receives what
    /// went wrong and the links that were not added.
    package func addMagnets(
        _ text: String,
        destination: String?,
        startPaused: Bool,
        sequential: Bool,
        completion: (@MainActor (String?, [String]) -> Void)? = nil
    ) {
        let parsed = TorrentInput.magnets(in: text)
        if let line = parsed.invalid ?? (parsed.magnets.isEmpty ? text : nil) {
            let message = L("Il link magnet non è valido.")
            showToast(message, kind: .error, detail: parsed.magnets.isEmpty ? nil : line)
            completion?(message, parsed.magnets)
            return
        }
        let magnets = parsed.magnets
        if magnets.count == 1 {
            _ = addMagnet(magnets[0], destination: destination, startPaused: startPaused, sequential: sequential) {
                completion?($0, $0 == nil ? [] : magnets)
            }
            return
        }

        guard !isShuttingDown, hasSession else {
            let message = L("Motore non disponibile.")
            showToast(message, kind: .error)
            completion?(message, magnets)
            return
        }
        let generation = sessionGeneration
        let fallbackDestination = defaultDestinationFallback

        Task { [weak self] in
            let prepared = await Task.detached(priority: .userInitiated) {
                Self.preparedDestination(destination, fallbackDownloadPath: fallbackDestination)
            }.value
            guard let self, !self.isShuttingDown, self.sessionGeneration == generation else {
                completion?(L("Motore non disponibile."), magnets)
                return
            }
            guard let path = prepared.path else {
                let message = prepared.error ?? L("Cartella di destinazione non valida.")
                self.showToast(message, kind: .error)
                completion?(message, magnets)
                return
            }

            var failed: [String] = []
            var reasons: [String] = []
            for (index, magnet) in magnets.enumerated() {
                let outcome = await self.sessionController.perform { session in
                    magnet.withCString { uriPointer in
                        path.withCString { pathPointer in
                            vt_add_magnet(session, uriPointer, pathPointer, startPaused ? 1 : 0, sequential ? 1 : 0)
                        }
                    }
                }
                guard !self.isShuttingDown, self.sessionGeneration == generation else {
                    completion?(L("Motore non disponibile."), failed + magnets[index...])
                    return
                }
                if outcome.code != 0 {
                    failed.append(magnet)
                    let reason = self.localizedError(
                        outcome.error.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? L("Errore sconosciuto.")
                            : outcome.error
                    )
                    if !reasons.contains(reason) { reasons.append(reason) }
                }
            }

            self.poll()
            if failed.isEmpty {
                self.showToast(
                    LF("%ld torrent aggiunti", magnets.count),
                    kind: .success,
                    actionTitle: L("Apri cartella"),
                    action: .openFolder(path: path)
                )
                completion?(nil, [])
            } else {
                let message = LF("Magnet non aggiunti: %ld di %ld", failed.count, magnets.count)
                self.showToast(message, kind: .error, detail: reasons.joined(separator: "\n"))
                completion?(message + " · " + reasons.joined(separator: " · "), failed)
            }
        }
    }

    /// Adds a magnet link.
    ///
    /// The validation errors (not a magnet, unusable destination, engine not
    /// available) are returned synchronously so the add sheet can show them
    /// inline; `nil` means the request was accepted and queued. The outcome of
    /// the bridge call itself — for example a duplicate torrent — arrives on the
    /// main actor through `completion`.
    ///
    /// The destination validation runs off the main thread and the bridge call
    /// goes through the session actor, so neither blocks the UI.
    @discardableResult
    package func addMagnet(
        _ uri: String,
        destination: String?,
        startPaused: Bool,
        sequential: Bool,
        completion: (@MainActor (String?) -> Void)? = nil
    ) -> String? {
        let trimmed = uri.trimmingCharacters(in: .whitespacesAndNewlines)
        // Two links handed to libtorrent as one would merge into a single torrent.
        let parsed = TorrentInput.magnets(in: trimmed)
        guard parsed.magnets.count == 1, parsed.invalid == nil else {
            let message = L("Il link magnet non è valido.")
            showToast(message, kind: .error)
            completion?(message)
            return message
        }

        guard !isShuttingDown, hasSession else {
            let message = L("Motore non disponibile.")
            completion?(message)
            return message
        }
        let generation = sessionGeneration
        let fallbackDestination = defaultDestinationFallback

        Task { [weak self] in
            let prepared = await Task.detached(priority: .userInitiated) {
                Self.preparedDestination(destination, fallbackDownloadPath: fallbackDestination)
            }.value
            guard let self else {
                // Always answer: a dropped completion leaves the caller waiting
                // forever (the add sheet never closes).
                completion?(L("Motore non disponibile."))
                return
            }
            guard !self.isShuttingDown, self.sessionGeneration == generation else {
                // Always answer: a dropped completion leaves the caller waiting
                // forever (the add sheet never closes).
                completion?(L("Motore non disponibile."))
                return
            }
            guard let path = prepared.path else {
                let message = prepared.error ?? L("Cartella di destinazione non valida.")
                self.showToast(message, kind: .error)
                completion?(message)
                return
            }

            let outcome = await self.sessionController.perform { session in
                trimmed.withCString { uriPointer in
                    path.withCString { pathPointer in
                        vt_add_magnet(
                            session,
                            uriPointer,
                            pathPointer,
                            startPaused ? 1 : 0,
                            sequential ? 1 : 0
                        )
                    }
                }
            }

            guard !self.isShuttingDown, self.sessionGeneration == generation else {
                completion?(L("Motore non disponibile."))
                return
            }
            if outcome.code != 0 {
                let message = self.localizedError(
                    outcome.error.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? L("Errore sconosciuto.")
                        : outcome.error
                )
                self.showToast(message, kind: .error)
                completion?(message)
                return
            }

            self.showToast(
                L("Torrent aggiunto"),
                kind: .success,
                actionTitle: L("Apri cartella"),
                action: .openFolder(path: path)
            )
            self.poll()
            completion?(nil)
        }

        return nil
    }

    /// Adds a `.torrent` file. Same contract as `addMagnet`: validation errors
    /// are returned synchronously, the bridge outcome arrives through
    /// `completion`, and the file is parsed off the main thread.
    @discardableResult
    package func addTorrentFile(
        _ url: URL,
        destination: String?,
        startPaused: Bool,
        sequential: Bool,
        completion: (@MainActor (String?) -> Void)? = nil
    ) -> String? {
        let filePath = url.path
        return submitTorrent(
            detail: url.deletingPathExtension().lastPathComponent,
            destination: destination,
            completion: completion
        ) { session, path in
            filePath.withCString { filePointer in
                vt_add_torrent_file(session, filePointer, path, startPaused ? 1 : 0, sequential ? 1 : 0)
            }
        }
    }

    /// Adds the bytes the add sheet previewed, skipping the excluded files.
    @discardableResult
    func addTorrent(
        _ preview: TorrentPreview,
        excluding excluded: Set<Int>,
        destination: String?,
        startPaused: Bool,
        sequential: Bool,
        completion: (@MainActor (String?) -> Void)? = nil
    ) -> String? {
        let data = preview.data
        let priorities = preview.priorities(excluding: excluded)
        return submitTorrent(detail: preview.name, destination: destination, completion: completion) {
            session, path in
            data.withUnsafeBytes { buffer in
                guard let base = buffer.baseAddress else { return -1 }
                func add(_ values: UnsafePointer<Int32>?, _ count: Int) -> Int32 {
                    vt_add_torrent_buffer_prioritized(
                        session, base.assumingMemoryBound(to: CChar.self), Int32(buffer.count), path,
                        startPaused ? 1 : 0, sequential ? 1 : 0, values, Int32(count))
                }
                guard let priorities else { return add(nil, 0) }
                return priorities.withUnsafeBufferPointer { add($0.baseAddress, $0.count) }
            }
        }
    }

    private func submitTorrent(
        detail: String,
        destination: String?,
        completion: (@MainActor (String?) -> Void)?,
        operation: @escaping @Sendable (OpaquePointer, UnsafePointer<CChar>) -> Int32
    ) -> String? {
        guard !isShuttingDown, hasSession else {
            let message = L("Motore non disponibile.")
            completion?(message)
            return message
        }
        let generation = sessionGeneration
        let fallbackDestination = defaultDestinationFallback

        Task { [weak self] in
            let prepared = await Task.detached(priority: .userInitiated) {
                Self.preparedDestination(destination, fallbackDownloadPath: fallbackDestination)
            }.value
            guard let self else {
                // Always answer: a dropped completion leaves the caller waiting
                // forever (the add sheet never closes).
                completion?(L("Motore non disponibile."))
                return
            }
            guard !self.isShuttingDown, self.sessionGeneration == generation else {
                // Always answer: a dropped completion leaves the caller waiting
                // forever (the add sheet never closes).
                completion?(L("Motore non disponibile."))
                return
            }
            guard let path = prepared.path else {
                let message = prepared.error ?? L("Cartella di destinazione non valida.")
                self.showToast(message, kind: .error)
                completion?(message)
                return
            }

            let outcome = await self.sessionController.perform { session in
                path.withCString { operation(session, $0) }
            }

            guard !self.isShuttingDown, self.sessionGeneration == generation else {
                completion?(L("Motore non disponibile."))
                return
            }
            if outcome.code != 0 {
                let message = self.localizedError(
                    outcome.error.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? L("Errore sconosciuto.")
                        : outcome.error
                )
                self.showToast(message, kind: .error)
                completion?(message)
                return
            }

            self.showToast(
                L("Torrent aggiunto"),
                kind: .success,
                detail: detail,
                actionTitle: L("Apri cartella"),
                action: .openFolder(path: path)
            )
            self.poll()
            completion?(nil)
        }

        return nil
    }

    func importWatchedTorrentFile(
        _ url: URL,
        contents: Data,
        completion: @escaping @MainActor (WatchImportDisposition) -> Void
    ) {
        guard !isShuttingDown, !isRestartingSession, hasSession else {
            completion(.deferUntilReady)
            return
        }
        guard TorrentInput.isTorrentFile(url) else {
            completion(.keepSourceAndIgnoreUntilModified)
            return
        }
        let paused = Preferences.startPaused
        let sequential = Preferences.sequentialDefault
        let detail = url.deletingPathExtension().lastPathComponent
        let generation = sessionGeneration
        let fallbackDestination = defaultDestinationFallback

        Task { [weak self] in
            let prepared = await Task.detached(priority: .userInitiated) {
                Self.preparedDestination(nil, fallbackDownloadPath: fallbackDestination)
            }.value
            guard let self else {
                completion(.deferUntilReady)
                return
            }
            guard !self.isShuttingDown, !self.isRestartingSession, self.sessionGeneration == generation else {
                completion(.deferUntilReady)
                return
            }
            guard let path = prepared.path else {
                let message = prepared.error ?? L("Cartella di destinazione non valida.")
                self.showToast(message, kind: .error)
                completion(.keepSourceAndIgnoreUntilModified)
                return
            }

            let outcome = await self.sessionController.perform { session in
                path.withCString { pathPointer in
                    contents.withUnsafeBytes { buffer in
                        guard let baseAddress = buffer.baseAddress else { return -1 }
                        let dataPointer = baseAddress.assumingMemoryBound(to: CChar.self)
                        return vt_add_torrent_buffer(
                            session,
                            dataPointer,
                            Int32(contents.count),
                            pathPointer,
                            paused ? 1 : 0,
                            sequential ? 1 : 0
                        )
                    }
                }
            }

            guard !self.isShuttingDown, !self.isRestartingSession, self.sessionGeneration == generation else {
                completion(.deferUntilReady)
                return
            }
            if outcome.code == 0 {
                self.showToast(
                    L("Torrent aggiunto"),
                    kind: .success,
                    detail: detail,
                    actionTitle: L("Apri cartella"),
                    action: .openFolder(path: path)
                )
                self.poll()
                completion(.trashSource)
                return
            }

            let rawLower = outcome.error.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if rawLower.contains("torrent already exists") || rawLower.contains("duplicate") {
                self.showToast(L("Questo torrent è già presente."), kind: .info, detail: detail)
                completion(.trashSource)
                return
            }

            let message = self.localizedError(
                rawLower.isEmpty ? L("Errore sconosciuto.") : outcome.error
            )
            self.showToast(message, kind: .error, detail: detail)
            completion(.keepSourceAndIgnoreUntilModified)
        }
    }

    /// Accepts `.torrent` files and `magnet:` URLs opened from Finder or a
    /// browser. If the engine is still starting (or restarting for PEX), queues
    /// them so they are added as soon as the session becomes ready instead of
    /// timing out and being dropped.
    package func openExternalURLs(_ urls: [URL]) {
        guard !isShuttingDown, !urls.isEmpty else { return }
        guard isReady, hasSession, !isRestartingSession else {
            pendingOpenURLs.append(contentsOf: urls)
            return
        }
        consumeExternalURLs(urls)
    }

    func drainPendingOpenURLs() {
        guard isReady, hasSession, !pendingOpenURLs.isEmpty else { return }
        let queued = pendingOpenURLs
        pendingOpenURLs.removeAll()
        consumeExternalURLs(queued)
    }

    private func consumeExternalURLs(_ urls: [URL]) {
        let paused = Preferences.startPaused
        let sequential = Preferences.sequentialDefault
        for url in urls {
            if TorrentInput.isMagnet(url.absoluteString) {
                _ = addMagnet(
                    url.absoluteString,
                    destination: nil,
                    startPaused: paused,
                    sequential: sequential
                )
            } else if TorrentInput.isTorrentFile(url) {
                _ = addTorrentFile(
                    url,
                    destination: nil,
                    startPaused: paused,
                    sequential: sequential
                )
            }
        }
    }
}
