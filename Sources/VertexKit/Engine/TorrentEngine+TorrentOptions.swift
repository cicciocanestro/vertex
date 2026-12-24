import CTorrent
import Foundation

// Per-torrent options: file priorities, speed limits and trackers.
extension TorrentEngine {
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
        // A new seed limit applies afresh, even to a torrent already let through.
        if previous?.ratio != normalized?.ratio || previous?.seedHours != normalized?.seedHours {
            ratioLimitSatisfiedIDs.remove(torrentID)
        }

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
}
