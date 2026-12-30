import AppKit
import CTorrent
import Foundation

/// Hands a string out of the session actor: written there, read on the main
/// actor after the operation completed.
private final class StringBox: @unchecked Sendable {
    var value = ""
}

/// Same hand-over for the DHT commands: true when the bridge had nothing to do.
private final class NothingToDoBox: @unchecked Sendable {
    var value = false
}

/// Per-item outcome of a batch removal: written on the session actor, read
/// on the main actor after completion (like StringBox).
private final class BatchRemovalBox: @unchecked Sendable {
    var succeededIDs: [String] = []
    var firstErrorCode = 0
    var firstErrorMessage = ""
    var contents: [(id: String, content: TorrentFileDisposal.Content)] = []
}

extension TorrentEngine {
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

    /// Reads the files again and compares them with the torrent's hashes. A
    /// paused torrent stays paused once the check is over.
    func recheck(_ torrent: Torrent) {
        control("recheck", id: torrent.id) { [weak self] in
            self?.showToast(L("Verifica dei file avviata"), kind: .info, detail: torrent.name)
        }
    }

    func recheck(_ list: [Torrent]) {
        guard !list.isEmpty else { return }
        if list.count == 1, let single = list.first {
            recheck(single)
            return
        }
        let ids = list.map(\.id)
        let queued = enqueueSessionOperation(
            errorTitle: L("Alcuni torrent non sono stati verificati")
        ) { session in
            var failures: Int32 = 0
            for id in ids {
                let code = id.withCString { idPtr in
                    "recheck".withCString { actPtr in vt_control(session, idPtr, actPtr) }
                }
                if code != 0 { failures += 1 }
            }
            return failures == 0 ? 0 : -1
        } onSuccess: { [weak self] in
            self?.showToast(L("Verifica dei file avviata"), kind: .info)
            self?.poll()
        }
        if !queued {
            showToast(L("Motore non disponibile."), kind: .error)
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
        if !deleteFiles, list.count == 1, let single = list.first {
            let torrentID = single.id
            let torrentName = single.name
            control("remove", id: torrentID) { [weak self] in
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
                self.showToast(L("Torrent rimosso"), kind: .info, detail: torrentName)
            }
            return
        }

        let ids = list.map(\.id)
        let targets = list.map { (id: $0.id, v1ID: $0.v1ID, savePath: $0.savePath, hasMetadata: $0.hasMetadata) }
        let outcomeBox = BatchRemovalBox()
        let queued = enqueueSessionOperation { session in
            var failures = 0
            for target in targets {
                // The file list is gone once the torrent leaves the session.
                let content =
                    deleteFiles
                    ? Self.diskContent(
                        session, id: target.id, v1ID: target.v1ID, savePath: target.savePath,
                        hasMetadata: target.hasMetadata)
                    : nil
                // Without the list the files could not be found afterwards:
                // keep the torrent instead.
                if deleteFiles, content == nil {
                    failures += 1
                    continue
                }
                let code = target.id.withCString { idPointer in
                    "remove".withCString { actionPointer in
                        vt_control(session, idPointer, actionPointer)
                    }
                }
                if code == 0 {
                    outcomeBox.succeededIDs.append(target.id)
                    if let content {
                        outcomeBox.contents.append((target.id, content))
                    }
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
            let remaining = self.selectedIDs.subtracting(ids)
            self.setSelection(TorrentListSelection.State(selectedIDs: remaining, anchorID: remaining.first))
            if deleteFiles {
                self.moveToTrash(outcomeBox.contents, names: list.map(\.name))
            } else {
                self.showToast(LF("%ld torrent rimossi", ids.count), kind: .info)
            }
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
                let remaining = self.selectedIDs.subtracting(outcomeBox.succeededIDs)
                self.setSelection(TorrentListSelection.State(selectedIDs: remaining, anchorID: remaining.first))
            }
            if !outcomeBox.contents.isEmpty {
                self.moveToTrash(outcomeBox.contents, names: [])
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

    /// Read on the session actor, before the torrent is removed.
    nonisolated private static func diskContent(
        _ session: OpaquePointer,
        id: String,
        v1ID: String?,
        savePath: String,
        hasMetadata: Bool
    ) -> TorrentFileDisposal.Content? {
        guard let pointer = id.withCString({ vt_detail_json(session, $0) }) else { return nil }
        defer { vt_free_string(pointer) }
        guard
            let detail = try? JSONDecoder().decode(TorrentDetail.self, from: Data(String(cString: pointer).utf8)),
            detail.metadata || !hasMetadata
        else { return nil }
        return TorrentFileDisposal.Content(
            savePath: savePath,
            files: detail.files.map(\.path),
            partFiles: [id, v1ID].compactMap { $0 }.map { ".\($0).parts" }
        )
    }

    /// Waits until libtorrent has closed the files of the removed torrents,
    /// then moves them to the Trash off the main actor. A torrent that is never
    /// confirmed keeps its files.
    private func moveToTrash(_ removed: [(id: String, content: TorrentFileDisposal.Content)], names: [String]) {
        let trash = trashItem
        Task { [weak self] in
            var leftBehind: [URL] = []
            for item in removed {
                guard let self else { return }
                guard await self.waitForReleasedFiles(item.id) else {
                    leftBehind.append(URL(fileURLWithPath: item.content.savePath, isDirectory: true))
                    continue
                }
                let content = item.content
                leftBehind += await Task.detached(priority: .userInitiated) {
                    TorrentFileDisposal.moveToTrash(content, trash: trash)
                }.value
            }
            self?.reportTrashOutcome(count: removed.count, names: names, leftBehind: leftBehind)
        }
    }

    private func waitForReleasedFiles(_ id: String) async -> Bool {
        for _ in 0..<300 {
            let outcome = await sessionController.perform { session in
                vt_session_poll(session)
                return id.withCString { vt_files_released(session, $0) } == 1 ? 0 : 1
            }
            if outcome.code == 0 { return true }
            guard !isShuttingDown, hasSession else { return false }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return false
    }

    private func reportTrashOutcome(count: Int, names: [String], leftBehind: [URL]) {
        if let first = leftBehind.first {
            showToast(
                L("Alcuni file non sono stati spostati nel Cestino"),
                kind: .error,
                detail: first.path,
                actionTitle: L("Mostra nel Finder"),
                action: .reveal(path: first.path)
            )
        } else if count == 1 {
            showToast(L("Torrent rimosso, file nel Cestino"), kind: .info, detail: names.first)
        } else if count > 1 {
            showToast(LF("%ld torrent rimossi, file nel Cestino", count), kind: .info)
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

    /// Re-announces the active torrents to the DHT from the status-bar popover.
    /// A `1` result means there was nothing to do (DHT off or no active
    /// torrent): the popover explains why instead of showing a success toast.
    package func dhtAnnounceNow() {
        let nothingToDo = NothingToDoBox()
        let queued = enqueueSessionOperation(
            errorTitle: L("Annuncio DHT non inviato")
        ) { session in
            // Bridge contract: 0 done, 1 nothing to do. Both are a success for
            // the queued operation; only -1 is a real failure.
            let result = vt_dht_announce_active(session)
            nothingToDo.value = result == 1
            return result < 0 ? -1 : 0
        } onSuccess: { [weak self] in
            self?.showToast(
                nothingToDo.value
                    ? L("Nessun annuncio DHT: il DHT è spento o bloccato, oppure nessun torrent è attivo")
                    : L("Annuncio DHT inviato"),
                kind: .info
            )
            self?.poll()
        }
        if !queued {
            showToast(L("Motore non disponibile."), kind: .error)
        }
    }

    /// Restarts the DHT node with the default bootstrap nodes.
    package func dhtRebootstrap() {
        let nothingToDo = NothingToDoBox()
        let queued = enqueueSessionOperation(
            errorTitle: L("Ricollegamento DHT non riuscito")
        ) { session in
            let result = vt_dht_rebootstrap(session)
            nothingToDo.value = result == 1
            return result < 0 ? -1 : 0
        } onSuccess: { [weak self] in
            self?.showToast(
                nothingToDo.value
                    ? L("DHT non disponibile: è spento o bloccato dalla configurazione di rete")
                    : L("DHT riavviato: riconnessione ai nodi di bootstrap"),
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

    func copyMagnet(for torrent: Torrent) {
        let queued = fetchMagnetURI(torrentID: torrent.id) { [weak self] uri in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(uri, forType: .string)
            self?.showToast(L("Link magnet copiato"), kind: .info)
        } onFailure: { [weak self] message in
            self?.showToast(message, kind: .error)
        }
        if !queued {
            showToast(L("Motore non disponibile."), kind: .error)
        }
    }

    /// Reads the magnet URI off the main thread: a synchronous read would block
    /// the main actor behind the session work. An empty URI counts as a
    /// failure, so `onSuccess` always receives a usable link. Returns false
    /// when the operation could not be queued (no session).
    package func fetchMagnetURI(
        torrentID: String,
        onSuccess: @escaping @MainActor (String) -> Void,
        onFailure: @escaping @MainActor (String) -> Void
    ) -> Bool {
        let box = StringBox()
        return enqueueSessionOperation(
            operation: { session in
                let pointer = torrentID.withCString { vt_magnet_uri(session, $0) }
                guard let pointer else { return -1 }
                defer { vt_free_string(pointer) }
                box.value = String(cString: pointer)
                return box.value.isEmpty ? -1 : 0
            },
            onSuccess: { onSuccess(box.value) },
            onFailure: onFailure
        )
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

    /// Renames the top folder, or the only file, of a torrent. `completion` gets
    /// nil once the request is accepted: the rename itself is over when the
    /// name changes in a later snapshot (see `apply`).
    package func renameContent(
        _ torrent: Torrent,
        to newName: String,
        completion: @escaping @MainActor (String?) -> Void
    ) {
        let torrentID = torrent.id
        let queued = enqueueSessionOperation(
            operation: { session in
                torrentID.withCString { idPointer in
                    newName.withCString { namePointer in
                        vt_rename_content(session, idPointer, namePointer)
                    }
                }
            },
            onSuccess: { [weak self] in
                completion(nil)
                self?.poll()
            },
            onFailure: completion
        )
        if !queued {
            completion(L("Motore non disponibile."))
        }
    }

    /// Whether the torrent is one file without a folder around it.
    package func fetchIsSingleFile(torrentID: String, completion: @escaping @MainActor (Bool) -> Void) {
        let box = StringBox()
        _ = enqueueSessionOperation(
            operation: { session in
                guard let pointer = torrentID.withCString({ vt_detail_json(session, $0) }) else { return -1 }
                defer { vt_free_string(pointer) }
                box.value = String(cString: pointer)
                return 0
            },
            onSuccess: {
                let files = (try? JSONDecoder().decode(TorrentDetail.self, from: Data(box.value.utf8)))?.files ?? []
                completion(files.count == 1 && !files[0].path.contains("/"))
            },
            // Only a hint in the sheet depends on it.
            onFailure: { _ in }
        )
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
