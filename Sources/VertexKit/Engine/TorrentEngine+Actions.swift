import AppKit
import CTorrent
import Foundation

/// Hands a string out of the session actor: written there, read on the main
/// actor after the operation completed.
private final class StringBox: @unchecked Sendable {
    var value = ""
}

/// Per-item outcome of a batch removal: written on the session actor, read
/// on the main actor after completion (like StringBox).
private final class BatchRemovalBox: @unchecked Sendable {
    var succeededIDs: [String] = []
    var firstErrorCode = 0
    var firstErrorMessage = ""
}

extension TorrentEngine {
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
        guard TorrentInput.isMagnet(trimmed) else {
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
        let detail = url.deletingPathExtension().lastPathComponent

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
                filePath.withCString { filePointer in
                    path.withCString { pathPointer in
                        vt_add_torrent_file(
                            session,
                            filePointer,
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

    func togglePause(_ torrent: Torrent) {
        guard !torrent.isQueued else {
            // A queued torrent is paused by the queue manager: "pause" here means
            // leaving the queue, not stopping a running transfer.
            control("dequeue", id: torrent.id)
            return
        }
        control(torrent.paused ? "resume" : "pause", id: torrent.id)
    }

    func pause(_ torrent: Torrent) {
        control("pause", id: torrent.id)
    }

    func resume(_ torrent: Torrent) {
        control("resume", id: torrent.id)
    }

    func forceStart(_ torrent: Torrent) {
        control("force_start", id: torrent.id)
    }

    func reannounce(_ torrent: Torrent) {
        control("reannounce", id: torrent.id) { [weak self] in
            self?.showToast(L("Annuncio inviato ai tracker"), kind: .info)
        }
    }

    func toggleSequential(_ torrent: Torrent) {
        control(torrent.sequential ? "sequential_off" : "sequential_on", id: torrent.id)
    }

    func remove(_ torrent: Torrent, deleteFiles: Bool) {
        remove([torrent], deleteFiles: deleteFiles)
    }

    func remove(_ list: [Torrent], deleteFiles: Bool) {
        guard !list.isEmpty else { return }
        if list.count == 1, let single = list.first {
            let torrentID = single.id
            let torrentName = single.name
            control(deleteFiles ? "remove_files" : "remove", id: torrentID) { [weak self] in
                guard let self else { return }
                // Drop the persisted cap with the torrent: the id will be reused
                // by nothing, but a stale entry would leak into the next import.
                Preferences.setTorrentLimit(nil, keyedBy: torrentID)
                self.appliedTorrentLimitIDs.remove(torrentID)
                if self.selectedIDs.contains(torrentID) {
                    var remaining = self.selectedIDs
                    remaining.remove(torrentID)
                    self.setSelection(TorrentListSelection.State(selectedIDs: remaining, anchorID: remaining.first))
                }
                self.showToast(
                    L(deleteFiles ? "Torrent e file rimossi" : "Torrent rimosso"),
                    kind: .info,
                    detail: torrentName
                )
            }
            return
        }

        let ids = list.map(\.id)
        let action = deleteFiles ? "remove_files" : "remove"
        let outcomeBox = BatchRemovalBox()
        let queued = enqueueSessionOperation { session in
            var failures = 0
            for id in ids {
                let code = id.withCString { idPointer in
                    action.withCString { actionPointer in
                        vt_control(session, idPointer, actionPointer)
                    }
                }
                if code == 0 {
                    outcomeBox.succeededIDs.append(id)
                } else {
                    failures += 1
                    // Capture the FIRST failure verbatim: the bridge keeps
                    // only the last error, which may describe a later item
                    // (or be stale if a later item succeeded).
                    if outcomeBox.firstErrorMessage.isEmpty {
                        outcomeBox.firstErrorCode = Int(vt_last_error_code(session))
                        if let pointer = vt_last_error(session) {
                            outcomeBox.firstErrorMessage = String(cString: pointer)
                            vt_free_string(pointer)
                        }
                    }
                }
            }
            return failures == 0 ? 0 : -1
        } onSuccess: { [weak self] in
            guard let self else { return }
            for id in ids {
                Preferences.setTorrentLimit(nil, keyedBy: id)
                self.appliedTorrentLimitIDs.remove(id)
            }
            Preferences.pruneTorrentLimits(
                keeping: Set(self.torrents.map(\.id)).subtracting(ids)
            )
            let remaining = self.selectedIDs.subtracting(ids)
            self.setSelection(TorrentListSelection.State(selectedIDs: remaining, anchorID: remaining.first))
            self.showToast(
                deleteFiles
                    ? LF("%ld torrent e file rimossi", ids.count)
                    : LF("%ld torrent rimossi", ids.count),
                kind: .info
            )
            self.poll()
        } onFailure: { [weak self] _ in
            guard let self else { return }
            // Partial removal: drop persisted caps only for the torrents
            // actually gone and report the first failure, not whatever
            // error state the last operation left behind.
            for id in outcomeBox.succeededIDs {
                Preferences.setTorrentLimit(nil, keyedBy: id)
                self.appliedTorrentLimitIDs.remove(id)
            }
            if !outcomeBox.succeededIDs.isEmpty {
                Preferences.pruneTorrentLimits(
                    keeping: Set(self.torrents.map(\.id)).subtracting(outcomeBox.succeededIDs)
                )
                let remaining = self.selectedIDs.subtracting(outcomeBox.succeededIDs)
                self.setSelection(TorrentListSelection.State(selectedIDs: remaining, anchorID: remaining.first))
            }
            let detail =
                outcomeBox.firstErrorMessage.isEmpty
                ? nil
                : self.localizedError(outcomeBox.firstErrorCode, outcomeBox.firstErrorMessage)
            self.showToast(
                L("Alcuni torrent non sono stati rimossi"),
                kind: .error,
                detail: detail
            )
            self.poll()
        }
        if !queued {
            showToast(L("Motore non disponibile."), kind: .error)
        }
    }

    func pause(_ list: [Torrent]) {
        guard !list.isEmpty else { return }
        if list.count == 1, let single = list.first {
            if single.isQueued {
                control("dequeue", id: single.id)
            } else {
                pause(single)
            }
            return
        }
        // Dequeue queued torrents before pausing active ones so libtorrent's
        // auto-manager cannot promote a queued torrent while slots free up.
        let queuedCommands = list.filter(\.isQueued).map { ($0.id, "dequeue") }
        let activeCommands = list.filter { !$0.isQueued }.map { ($0.id, "pause") }
        let commands = queuedCommands + activeCommands
        let queued = enqueueSessionOperation(
            errorTitle: L("Alcuni torrent non sono stati messi in pausa")
        ) { session in
            var failures: Int32 = 0
            for (id, action) in commands {
                let code = id.withCString { idPtr in
                    action.withCString { actPtr in vt_control(session, idPtr, actPtr) }
                }
                if code != 0 { failures += 1 }
            }
            return failures == 0 ? 0 : -1
        } onSuccess: { [weak self] in
            self?.poll()
        }
        if !queued {
            showToast(L("Motore non disponibile."), kind: .error)
        }
    }

    func resume(_ list: [Torrent]) {
        guard !list.isEmpty else { return }
        if list.count == 1, let single = list.first {
            resume(single)
            return
        }
        let ids = list.map(\.id)
        let queued = enqueueSessionOperation(
            errorTitle: L("Alcuni torrent non sono stati ripresi")
        ) { session in
            var failures: Int32 = 0
            for id in ids {
                let code = id.withCString { idPtr in
                    "resume".withCString { actPtr in vt_control(session, idPtr, actPtr) }
                }
                if code != 0 { failures += 1 }
            }
            return failures == 0 ? 0 : -1
        } onSuccess: { [weak self] in
            self?.poll()
        }
        if !queued {
            showToast(L("Motore non disponibile."), kind: .error)
        }
    }

    package var hasActiveOrQueuedTorrents: Bool {
        torrents.contains { !$0.paused || $0.isQueued }
    }

    package var hasPausedTorrents: Bool {
        torrents.contains { $0.paused && !$0.isQueued }
    }

    package func pauseAll() {
        let targets = torrents.filter { !$0.paused || $0.isQueued }
        guard !targets.isEmpty else { return }
        pause(targets)
    }

    package func resumeAll() {
        let targets = torrents.filter { $0.paused && !$0.isQueued }
        guard !targets.isEmpty else { return }
        resume(targets)
    }

    package func setAltSpeedEnabled(_ enabled: Bool, showFeedback: Bool = false) {
        let defaults = Preferences.userDefaults
        defaults.set(enabled, forKey: PrefKey.altSpeedEnabled)
        applySettingsNow()
        if showFeedback {
            showToast(
                L(enabled ? "Velocità ridotta attivata" : "Velocità ridotta disattivata"),
                kind: .info
            )
        }
    }

    package func toggleAltSpeed(showFeedback: Bool = false) {
        let current = Preferences.userDefaults.bool(forKey: PrefKey.altSpeedEnabled)
        setAltSpeedEnabled(!current, showFeedback: showFeedback)
    }

    func togglePause(_ list: [Torrent]) {
        guard !list.isEmpty else { return }
        if list.count == 1, let single = list.first {
            togglePause(single)
            return
        }
        let anyActiveOrQueued = list.contains { !$0.paused || $0.isQueued }
        if anyActiveOrQueued {
            pause(list)
        } else {
            resume(list)
        }
    }

    func reannounce(_ list: [Torrent]) {
        guard !list.isEmpty else { return }
        if list.count == 1, let single = list.first {
            reannounce(single)
            return
        }
        let ids = list.map(\.id)
        let queued = enqueueSessionOperation(
            errorTitle: L("Annuncio non inviato")
        ) { session in
            var failures: Int32 = 0
            for id in ids {
                let code = id.withCString { idPtr in
                    "reannounce".withCString { actPtr in vt_control(session, idPtr, actPtr) }
                }
                if code != 0 { failures += 1 }
            }
            return failures == 0 ? 0 : -1
        } onSuccess: { [weak self] in
            self?.showToast(L("Annuncio inviato ai tracker"), kind: .info)
            self?.poll()
        }
        if !queued {
            showToast(L("Motore non disponibile."), kind: .error)
        }
    }

    package var selectedTorrents: [Torrent] {
        guard !selectedIDs.isEmpty else { return [] }
        return torrents.filter { selectedIDs.contains($0.id) }
    }

    /// Re-announces the active torrents to the DHT from the status-bar popover.
    /// A `1` result means there was nothing to do (DHT off or no active
    /// torrent): the popover explains why instead of showing a success toast.
    package func dhtAnnounceNow() {
        let queued = enqueueSessionOperation(
            errorTitle: L("Annuncio DHT non inviato")
        ) { session in
            // Bridge contract: 0 done, 1 nothing to do. Both are a success for
            // the queued operation; only -1 is a real failure.
            vt_dht_announce_active(session) < 0 ? -1 : 0
        } onSuccess: { [weak self] in
            self?.showToast(L("Annuncio DHT inviato"), kind: .info)
            self?.poll()
        }
        if !queued {
            showToast(L("Motore non disponibile."), kind: .error)
        }
    }

    /// Restarts the DHT node with the default bootstrap nodes.
    package func dhtRebootstrap() {
        let queued = enqueueSessionOperation(
            errorTitle: L("Ricollegamento DHT non riuscito")
        ) { session in
            vt_dht_rebootstrap(session) == 0 ? 0 : 1
        } onSuccess: { [weak self] in
            self?.showToast(
                L("DHT riavviato: riconnessione ai nodi di bootstrap"),
                kind: .info
            )
            self?.poll()
        }
        if !queued {
            showToast(L("Motore non disponibile."), kind: .error)
        }
    }

    /// Toggles DHT from the popover, writing the same preference the settings
    /// sheet uses so the two stay in sync.
    package func setDHTEnabled(_ enabled: Bool) {
        Preferences.userDefaults.set(enabled, forKey: PrefKey.dhtEnabled)
        applySettingsNow()
        showToast(
            L(enabled ? "DHT attivato" : "DHT disattivato"),
            kind: .info
        )
    }

    func select(_ id: String?) {
        if let id {
            setSelection(TorrentListSelection.State(selectedIDs: [id], anchorID: id))
        } else {
            setSelection(TorrentListSelection.State())
        }
    }

    package func setSelection(_ state: TorrentListSelection.State) {
        selectedIDs = state.selectedIDs
        selectionAnchorID = state.anchorID
        let singleID = state.selectedIDs.count == 1 ? state.selectedIDs.first : nil
        if let singleID {
            if selectedID != singleID || detail == nil {
                selectedID = singleID
                detailTick = 0
                detail = nil
                loadDetail(singleID)
            }
        } else {
            detailTask?.cancel()
            detailTask = nil
            selectedID = nil
            detailTick = 0
            detail = nil
        }
    }

    package func selectClick(
        _ id: String,
        visibleIDs: [String],
        command: Bool,
        shift: Bool
    ) {
        let next = TorrentListSelection.handleClick(
            on: id,
            in: visibleIDs,
            current: selectedIDs,
            anchor: selectionAnchorID ?? selectedID,
            command: command,
            shift: shift
        )
        setSelection(next)
    }

    package func selectAll(visibleIDs: [String]) {
        let next = TorrentListSelection.selectAll(
            in: visibleIDs,
            currentAnchor: selectionAnchorID ?? selectedID
        )
        setSelection(next)
    }

    func setFilePriority(_ file: TorrentFile, priority: FilePriority, torrentID: String) {
        let index = Int32(clamping: file.index)
        let value = Int32(priority.rawValue)
        enqueueSessionOperation { session in
            torrentID.withCString { idPointer in
                vt_set_file_priority(session, idPointer, index, value)
            }
        } onSuccess: { [weak self] in
            self?.forceDetailRefresh = true
            self?.poll()
        }
    }

    /// Backwards-compatible binary helper used by tests and older call sites.
    func setFilePriority(_ file: TorrentFile, wanted: Bool, torrentID: String) {
        setFilePriority(file, priority: wanted ? .normal : .skip, torrentID: torrentID)
    }

    func setAllFilePriorities(wanted: Bool, torrentID: String) {
        let priority: Int32 = wanted ? 4 : 0
        enqueueSessionOperation { session in
            torrentID.withCString { idPointer in
                vt_set_all_file_priorities(session, idPointer, priority)
            }
        } onSuccess: { [weak self] in
            self?.forceDetailRefresh = true
            self?.poll()
        }
    }

    /// Applies or clears the per-torrent speed cap and persists it. The app owns
    /// persistence because libtorrent does not serialize per-torrent limits in
    /// the resume data; `reapplyPersistedTorrentLimits` restores them on start.
    /// A failed application rolls the preference back, so the UI never claims a
    /// limit the engine refused.
    func setTorrentLimits(_ limit: Preferences.TorrentLimit?, torrentID: String) {
        let previous = Preferences.torrentLimits()[torrentID]
        let normalized = limit.flatMap { $0.isUnlimited ? nil : $0 }
        let downloadBytes = Preferences.limitBytes(fromKB: normalized?.downloadKB ?? 0)
        let uploadBytes = Preferences.limitBytes(fromKB: normalized?.uploadKB ?? 0)
        Preferences.setTorrentLimit(normalized, keyedBy: torrentID)

        let queued = enqueueSessionOperation(
            errorTitle: L("Impossibile applicare i limiti di velocità")
        ) { session in
            torrentID.withCString { idPointer in
                vt_set_torrent_limits(session, idPointer, downloadBytes, uploadBytes)
            }
        } onSuccess: { [weak self] in
            guard let self else { return }
            if normalized == nil {
                self.appliedTorrentLimitIDs.remove(torrentID)
            } else {
                self.appliedTorrentLimitIDs.insert(torrentID)
            }
            self.forceDetailRefresh = true
            self.poll()
        } onFailure: { [weak self] message in
            Preferences.setTorrentLimit(previous, keyedBy: torrentID)
            self?.showToast(
                L("Impossibile applicare i limiti di velocità"),
                kind: .error,
                detail: message
            )
        }
        if !queued {
            Preferences.setTorrentLimit(previous, keyedBy: torrentID)
            showToast(L("Motore non disponibile."), kind: .error)
        }
    }

    /// Re-sends the persisted per-torrent limits that the current session has not
    /// seen yet. Idempotent: an id is attempted once per session, so a failed
    /// application cannot turn into a retry on every poll.
    func reapplyPersistedTorrentLimits(availableIDs: Set<String>) {
        guard !isShuttingDown, hasSession else { return }
        let limits = Preferences.torrentLimits()
        let pending = limits.keys.filter {
            availableIDs.contains($0) && !appliedTorrentLimitIDs.contains($0)
        }
        guard !pending.isEmpty else { return }
        for id in pending {
            appliedTorrentLimitIDs.insert(id)
        }
        let batch = pending.compactMap { id in limits[id].map { (id: id, limit: $0) } }
        let queued = enqueueSessionOperation { session in
            for entry in batch {
                let downloadBytes = Preferences.limitBytes(fromKB: entry.limit.downloadKB)
                let uploadBytes = Preferences.limitBytes(fromKB: entry.limit.uploadKB)
                entry.id.withCString { idPointer in
                    // Keep the limits applied even when one torrent is gone: the
                    // batch must not abort with a partially written set.
                    _ = vt_set_torrent_limits(session, idPointer, downloadBytes, uploadBytes)
                }
            }
            return 0
        } onSuccess: { [weak self] in
            self?.poll()
        }
        if !queued {
            // Nothing was applied: drop the marks so the next poll retries.
            for id in pending {
                appliedTorrentLimitIDs.remove(id)
            }
        }
    }

    /// Replaces the tracker list of a torrent. The inspector always sends the
    /// whole list, so adding and removing a tracker are the same operation and
    /// the bridge never has to merge anything.
    func setTrackers(
        _ urls: [String],
        torrentID: String,
        completion: (@MainActor (Bool) -> Void)? = nil
    ) {
        let list = urls.joined(separator: "\n")
        let generation = sessionGeneration
        let queued = enqueueSessionOperation(
            operation: { session in
                torrentID.withCString { idPointer in
                    list.withCString { listPointer in
                        vt_set_trackers(session, idPointer, listPointer)
                    }
                }
            },
            onSuccess: { [weak self] in
                guard let self else {
                    completion?(false)
                    return
                }
                guard !self.isShuttingDown,
                    self.sessionGeneration == generation,
                    self.hasSession
                else {
                    completion?(false)
                    return
                }
                if self.selectedID == torrentID {
                    // Cancel any pre-mutation detail fetch in flight so its stale
                    // tracker list cannot overwrite the post-mutation detail.
                    self.detailTask?.cancel()
                    self.detailTask = nil
                    self.detailRequestID &+= 1
                    self.forceDetailRefresh = false
                    self.poll()
                    Task { [weak self] in
                        guard let self else {
                            completion?(false)
                            return
                        }
                        let decoded = await self.sessionController.detail(id: torrentID)
                        guard !self.isShuttingDown,
                            self.sessionGeneration == generation
                        else {
                            completion?(false)
                            return
                        }
                        if self.selectedID == torrentID {
                            self.applyDetail(decoded, id: torrentID, generation: generation)
                        }
                        completion?(true)
                    }
                } else {
                    self.forceDetailRefresh = true
                    self.poll()
                    completion?(true)
                }
            },
            onFailure: { [weak self] message in
                self?.showToast(message, kind: .error)
                completion?(false)
            }
        )
        if !queued {
            completion?(false)
        }
    }

    /// Reads the magnet URI off the main thread. The old synchronous variant
    /// blocked the main actor behind the session work (up to seconds with a
    /// large library), which is exactly what the actor exists to avoid.
    func magnetURI(for torrent: Torrent, completion: @escaping @MainActor (String) -> Void) {
        let box = StringBox()
        let queued = enqueueSessionOperation { session in
            let pointer = torrent.id.withCString { vt_magnet_uri(session, $0) }
            guard let pointer else { return -1 }
            defer { vt_free_string(pointer) }
            box.value = String(cString: pointer)
            return 0
        } onSuccess: {
            completion(box.value)
        } onFailure: { _ in
            completion("")
        }
        if !queued {
            completion("")
        }
    }

    func copyMagnet(for torrent: Torrent) {
        let id = torrent.id
        let box = StringBox()
        let queued = enqueueSessionOperation(
            operation: { session in
                let pointer = id.withCString { vt_magnet_uri(session, $0) }
                guard let pointer else { return -1 }
                defer { vt_free_string(pointer) }
                box.value = String(cString: pointer)
                return box.value.isEmpty ? -1 : 0
            },
            onSuccess: { [weak self] in
                guard !box.value.isEmpty else {
                    self?.showToast(L("Operazione non riuscita."), kind: .error)
                    return
                }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(box.value, forType: .string)
                self?.showToast(L("Link magnet copiato"), kind: .info)
            },
            onFailure: { [weak self] message in
                self?.showToast(message, kind: .error)
            }
        )
        if !queued {
            showToast(L("Motore non disponibile."), kind: .error)
        }
    }

    nonisolated static func safeTorrentChildURL(savePath: String, name: String) -> URL? {
        guard !savePath.isEmpty, !name.isEmpty else { return nil }
        let baseURL = URL(fileURLWithPath: savePath, isDirectory: true).standardizedFileURL
        let basePrefix = baseURL.path.hasSuffix("/") ? baseURL.path : baseURL.path + "/"
        let candidate = baseURL.appendingPathComponent(name).standardizedFileURL
        guard candidate.path.hasPrefix(basePrefix) else { return nil }
        return candidate
    }

    func reveal(_ torrent: Torrent) {
        let direct = Self.safeTorrentChildURL(savePath: torrent.savePath, name: torrent.name)
        let savePath = URL(fileURLWithPath: torrent.savePath)
        DispatchQueue.global(qos: .userInitiated).async {
            let revealDirect = direct.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            DispatchQueue.main.async {
                if revealDirect, let direct {
                    NSWorkspace.shared.activateFileViewerSelecting([direct])
                } else {
                    NSWorkspace.shared.open(savePath)
                }
            }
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

    /// Moves the downloaded files of an already-added torrent to `destination`.
    /// Directory validation runs on a background thread and the bridge call goes
    /// through the session actor, so the UI thread never touches the filesystem.
    package func moveStorage(
        _ torrent: Torrent,
        to destination: String,
        completion: (@MainActor (String?) -> Void)? = nil
    ) {
        guard !isShuttingDown, hasSession else {
            let message = L("Motore non disponibile.")
            completion?(message)
            return
        }
        let torrentID = torrent.id
        let currentSavePath = torrent.savePath
        let generation = sessionGeneration
        let fallbackDestination = defaultDestinationFallback

        Task { [weak self] in
            let prepared = await Task.detached(priority: .userInitiated) {
                Self.preparedDestination(destination, fallbackDownloadPath: fallbackDestination)
            }.value
            guard let self else {
                completion?(L("Motore non disponibile."))
                return
            }
            guard !self.isShuttingDown, self.sessionGeneration == generation else {
                completion?(L("Motore non disponibile."))
                return
            }
            guard let path = prepared.path else {
                let message = prepared.error ?? L("Cartella di destinazione non valida.")
                self.showToast(message, kind: .error)
                completion?(message)
                return
            }

            if URL(fileURLWithPath: path).standardizedFileURL.path
                == URL(fileURLWithPath: currentSavePath).standardizedFileURL.path
            {
                completion?(nil)
                return
            }

            let outcome = await self.sessionController.perform { session in
                torrentID.withCString { idPointer in
                    path.withCString { pathPointer in
                        vt_move_storage(session, idPointer, pathPointer)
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

            // `move_storage` is asynchronous: the bridge returns as soon as
            // libtorrent accepts the request. The real completion is the save
            // path changing in a later snapshot (see `apply`).
            self.showToast(
                L("Spostamento in corso…"),
                kind: .info,
                detail: path
            )
            self.poll()
            completion?(nil)
        }
    }

    func chooseAndMoveStorage(for torrent: Torrent) {
        let panel = OpenPanelFactory.directory(
            startingAt: torrent.savePath,
            prompt: L("Sposta")
        )
        guard panel.runModal() == .OK, let url = panel.url else { return }
        moveStorage(torrent, to: url.path)
    }

}
