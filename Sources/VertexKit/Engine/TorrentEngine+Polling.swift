import AppKit
import CTorrent
import Foundation

extension TorrentEngine {
    /// Data refreshed by the poll. Publishing a single value avoids four
    /// separate `objectWillChange` notifications and intermediate UI states.
    struct PollState: Equatable {
        var torrents: [Torrent] = []
        var stats = SessionStats()
        var downloadHistory: [Double] = []
        var uploadHistory: [Double] = []
        var torrentsByID: [String: Torrent] = [:]

        /// Compares everything but the rate history: the history appends on
        /// every poll, so comparing it would make the guard useless. The
        /// history is only meaningful when the rest of the state moved.
        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.torrents == rhs.torrents
                && lhs.stats == rhs.stats
                && lhs.torrentsByID == rhs.torrentsByID
        }
    }

    enum SeedLimit: Equatable {
        case ratio
        case time
    }

    /// The seed limit a torrent has reached, if any. A value set on the torrent
    /// replaces the general one, zero included.
    nonisolated static func reachedSeedLimit(
        ratio: Double,
        finishedSeconds: Int64,
        generalRatio: Double,
        generalHours: Int,
        override: Preferences.TorrentLimit?
    ) -> SeedLimit? {
        let ratioLimit = override?.ratio ?? generalRatio
        if ratioLimit > 0, ratio >= ratioLimit { return .ratio }
        let hoursLimit = override?.seedHours ?? generalHours
        if hoursLimit > 0, finishedSeconds >= Int64(hoursLimit) * 3600 { return .time }
        return nil
    }

    var currentSeedRatioLimit: Double {
        if let configurationOverride {
            return Preferences.clampedSeedRatio(configurationOverride.seedRatioLimit)
        }
        if let applied = lastAppliedConfiguration {
            return Preferences.clampedSeedRatio(applied.seedRatioLimit)
        }
        return Preferences.clampedSeedRatio(Preferences.userDefaults.double(forKey: PrefKey.seedRatioLimit))
    }

    var currentSeedTimeLimitHours: Int {
        if let configurationOverride {
            return Preferences.clampedSeedHours(configurationOverride.seedTimeLimitHours)
        }
        if let applied = lastAppliedConfiguration {
            return Preferences.clampedSeedHours(applied.seedTimeLimitHours)
        }
        return Preferences.clampedSeedHours(Preferences.userDefaults.integer(forKey: PrefKey.seedTimeLimitHours))
    }

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                self.poll()
                let interval = Self.pollInterval(
                    downloadRate: self.stats.downloadRate,
                    uploadRate: self.stats.uploadRate,
                    hasUnfinished: self.torrents.contains { !$0.finished },
                    isAppActive: NSApp?.isActive ?? true
                )
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
    }

    /// Adaptive poll cadence: fast while data is moving or a download is
    /// unfinished, slower for an idle library, slowest when the app is in the
    /// background. Kept pure so the policy is testable without a session.
    nonisolated static func pollInterval(
        downloadRate: Int64,
        uploadRate: Int64,
        hasUnfinished: Bool,
        isAppActive: Bool
    ) -> TimeInterval {
        guard isAppActive else { return 2.5 }
        if downloadRate > 0 || uploadRate > 0 || hasUnfinished { return 0.8 }
        return 1.6
    }

    func poll() {
        #if DEBUG
            if DemoData.isEnabled {
                applyDemoSnapshot()
                return
            }
        #endif

        guard !isShuttingDown, !isPollInFlight, hasSession else { return }
        retryProxyPasswordWarmIfNeeded()
        isPollInFlight = true
        let generation = sessionGeneration

        Task { [weak self] in
            guard let self else { return }
            let snapshot = await self.sessionController.poll()
            self.finishPoll(snapshot, generation: generation)
        }
    }

    func finishPoll(_ snapshot: VertexSnapshot?, generation: Int) {
        guard generation == sessionGeneration, !isShuttingDown else {
            return
        }
        isPollInFlight = false
        guard let snapshot else { return }

        // Perform an active TCP health-check probe on the configured proxy:
        // - every ~8 seconds (every 10 polls) when healthy, to avoid connection spam on local daemons (Tor/SOCKS5)
        // - or every ~2.4 seconds (every 3 polls) if there is an active error, to quickly detect recovery.
        if snapshot.stats.proxy.enabled
            && !snapshot.stats.proxy.hostname.isEmpty
            && (1...65535).contains(snapshot.stats.proxy.port)
        {
            proxyCheckTick += 1
            let checkInterval = proxyHealthError != nil ? 3 : 10
            if !isProxyProbeInFlight && (proxyCheckTick % checkInterval == 0) {
                isProxyProbeInFlight = true
                let host = snapshot.stats.proxy.hostname
                let port = snapshot.stats.proxy.port
                let bindAddress = snapshot.stats.bindAddress
                let probeGen = proxyProbeGeneration
                DispatchQueue.global(qos: .utility).async { [weak self] in
                    let isReachable = Self.probeTCPConnection(
                        host: host,
                        port: port,
                        bindAddress: bindAddress,
                        timeoutSeconds: 0.5
                    )
                    DispatchQueue.main.async {
                        guard let self else { return }
                        guard self.sessionGeneration == generation,
                            self.proxyProbeGeneration == probeGen,
                            !self.isShuttingDown
                        else { return }
                        self.isProxyProbeInFlight = false
                        // Ensure the probed target still matches the currently active proxy configuration
                        let currentProxy = self.pollState.stats.proxy
                        guard currentProxy.enabled, currentProxy.hostname == host, currentProxy.port == port else {
                            return
                        }
                        let newError: String? = isReachable ? nil : L("Connessione rifiutata")
                        let hadHealthError = self.proxyHealthError != nil
                        if self.proxyHealthError != newError {
                            self.proxyHealthError = newError
                            if let newError,
                                !Self.isProxyProtocolOrAuthError(
                                    code: currentProxy.errorCode,
                                    raw: currentProxy.error
                                )
                            {
                                self.pollState.stats.proxy.error = newError
                            }
                        }
                        // Plain TCP reachability only proves the daemon is listening: never
                        // wipe a SOCKS5 authentication, protocol or configuration error.
                        if isReachable,
                            self.hasSession,
                            !Self.isProxyProtocolOrAuthError(code: currentProxy.errorCode, raw: currentProxy.error),
                            hadHealthError || !currentProxy.error.isEmpty
                        {
                            self.pollState.stats.proxy.error = ""
                            Task {
                                await self.sessionController.perform { pointer in
                                    vt_clear_proxy_error(pointer)
                                    return 0
                                }
                            }
                        }
                    }
                }
            }
        } else {
            proxyHealthError = nil
            proxyCheckTick = 0
        }

        // The session was polled and its guards enforced either way; only the
        // window waits for the menu to close.
        if isTrackingMenu() {
            heldAlerts += snapshot.alertErrors
        } else {
            apply(snapshot)
            refreshBindingState(snapshot.stats)
        }
        refreshSleepAssertion(torrents: snapshot.torrents)
    }

    /// Code-first classification: the fail-closed configuration errors carry
    /// explicit VT_ERR_* codes from the bridge and never depend on the message
    /// text. Transport-level SOCKS5 errors keep VT_ERR_NONE and fall back to
    /// the substring classification of their libtorrent-provided text.
    nonisolated static func isProxyProtocolOrAuthError(code: Int, raw: String) -> Bool {
        if code == VT_ERR_PROXY_HOST_INVALID || code == VT_ERR_PROXY_PORT_INVALID {
            return true
        }
        return isProxyProtocolOrAuthError(raw)
    }

    nonisolated static func isProxyProtocolOrAuthError(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        return lower.hasPrefix("socks ")
            || lower.contains("authentication")
            || lower.contains("username required")
            || lower.contains("unsupported version")
            || lower.contains("command not supported")
            || lower.contains("general failure")
            || lower.contains("identd")
            || lower.contains("permission")
            || lower.contains("not permitted")
            || lower.contains("address family")
            || lower.contains("autenticazione socks5")
            || lower.contains("protocollo socks5")
            || lower.contains("errore generale")
            || lower.contains("host proxy non valido")
            || lower.contains("porta proxy")
    }

    nonisolated static func probeTCPConnection(
        host: String,
        port: Int,
        bindAddress: String = "",
        timeoutSeconds: Double
    ) -> Bool {
        var normalizedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalizedHost.count >= 2 && normalizedHost.hasPrefix("[") && normalizedHost.hasSuffix("]") {
            normalizedHost.removeFirst()
            normalizedHost.removeLast()
        }
        guard !normalizedHost.isEmpty else { return false }

        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        // When pinned to a local tunnel IP, never trigger clearnet DNS lookups
        // unless the bound address itself can be bound locally first.
        if !bindAddress.isEmpty {
            guard Self.canBindLocalAddress(bindAddress) else { return false }
        }

        var res: UnsafeMutablePointer<addrinfo>?
        let portStr = String(port)
        guard getaddrinfo(normalizedHost, portStr, &hints, &res) == 0, let first = res else {
            return false
        }
        defer { freeaddrinfo(res) }

        var connected = false
        var ptr: UnsafeMutablePointer<addrinfo>? = first
        while let current = ptr {
            let fd = socket(current.pointee.ai_family, current.pointee.ai_socktype, current.pointee.ai_protocol)
            if fd >= 0 {
                if !bindAddress.isEmpty && !Self.bindSocket(fd, family: current.pointee.ai_family, to: bindAddress) {
                    close(fd)
                    ptr = current.pointee.ai_next
                    continue
                }
                // Set non-blocking to honor timeout
                let flags = fcntl(fd, F_GETFL, 0)
                _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

                let connRes = connect(fd, current.pointee.ai_addr, current.pointee.ai_addrlen)
                if connRes == 0 {
                    connected = true
                    close(fd)
                    break
                } else if errno == EINPROGRESS {
                    var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                    let timeoutMs = Int32(max(1, Int(timeoutSeconds * 1000)))
                    let pollRes = Darwin.poll(&pfd, 1, timeoutMs)
                    if pollRes > 0 && (pfd.revents & Int16(POLLOUT)) != 0 {
                        var soError: Int32 = 0
                        var len = socklen_t(MemoryLayout<Int32>.size)
                        if getsockopt(fd, SOL_SOCKET, SO_ERROR, &soError, &len) == 0 && soError == 0 {
                            connected = true
                        }
                    }
                }
                close(fd)
                if connected {
                    break
                }
            }
            ptr = current.pointee.ai_next
        }
        return connected
    }

    nonisolated private static func canBindLocalAddress(_ address: String) -> Bool {
        var v4 = in_addr()
        if address.withCString({ inet_pton(AF_INET, $0, &v4) }) == 1 {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            guard fd >= 0 else { return false }
            defer { close(fd) }
            return bindSocket(fd, family: AF_INET, to: address)
        }
        var v6 = in6_addr()
        if address.withCString({ inet_pton(AF_INET6, $0, &v6) }) == 1 {
            let fd = socket(AF_INET6, SOCK_STREAM, 0)
            guard fd >= 0 else { return false }
            defer { close(fd) }
            return bindSocket(fd, family: AF_INET6, to: address)
        }
        return false
    }

    nonisolated private static func bindSocket(_ fd: Int32, family: Int32, to address: String) -> Bool {
        if family == AF_INET {
            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = 0
            guard address.withCString({ inet_pton(AF_INET, $0, &addr.sin_addr) }) == 1 else {
                return false
            }
            return withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
                }
            }
        }
        if family == AF_INET6 {
            var addr6 = sockaddr_in6()
            addr6.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            addr6.sin6_family = sa_family_t(AF_INET6)
            addr6.sin6_port = 0
            guard address.withCString({ inet_pton(AF_INET6, $0, &addr6.sin6_addr) }) == 1 else {
                return false
            }
            return withUnsafePointer(to: &addr6) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) == 0
                }
            }
        }
        return false
    }

    private func appendHistory(_ value: Double, to history: inout [Double]) {
        history.append(value)
        if history.count > 80 {
            history.removeFirst(history.count - 80)
        }
    }

    func apply(_ snapshot: VertexSnapshot) {
        // Every asynchronous error collected between two polls: the bridge used
        // to keep a single slot, so with several torrents failing in the same
        // window only the last message reached the user.
        let current =
            snapshot.alertErrors.isEmpty
            ? (snapshot.alertError.isEmpty ? [] : [snapshot.alertError])
            : snapshot.alertErrors
        let alertMessages = heldAlerts + current.filter { !heldAlerts.contains($0) }
        heldAlerts = []
        var unseenAlerts: [String] = []
        for raw in alertMessages {
            let message = localizedError(raw)
            if !hasRecentErrorToast(message), !unseenAlerts.contains(message) {
                unseenAlerts.append(message)
                recordErrorToast(message)
            }
        }
        // Saved torrents whose disk is not connected are missing from the list:
        // say so once, and again only if more of them end up waiting.
        let waiting = snapshot.waitingTorrents
        let waitingIDs = Set(waiting.map(\.id))
        if !waitingIDs.isSubset(of: reportedWaitingIDs) {
            unseenAlerts.append(LF("Torrent in attesa del disco: %ld", waiting.count))
            unseenAlerts.append(
                L("Torneranno nell'elenco quando la cartella sarà di nuovo disponibile:")
                    + " " + Set(waiting.map(\.savePath)).sorted().joined(separator: ", ")
            )
        }
        reportedWaitingIDs = waitingIDs
        if let firstAlert = unseenAlerts.first {
            let extraDetails = unseenAlerts.dropFirst()
            let combinedDetail = extraDetails.isEmpty ? nil : extraDetails.joined(separator: "\n")
            showToast(firstAlert, kind: .error, detail: combinedDetail)
        }

        // Storage moves and renames finish asynchronously: the save path and the
        // name change only once the disk thread is done, so a change here is the
        // real completion signal (the bridge returns when the request is
        // accepted, not when the work is done).
        if hasLoadedSnapshot {
            for torrent in snapshot.torrents {
                guard let previous = pollState.torrentsByID[torrent.id] else { continue }
                reportCompletedMove(from: previous, to: torrent)
                reportCompletedRename(from: previous, to: torrent)
            }
        }

        // Notify only for torrents we have seen actively unfinished (not while verifying),
        // so resumed torrents settling after launch don't trigger a false "completed" toast.
        // Also ignore 0-byte / all-files-skipped states (`size <= 0` or `downloaded <= 0`).
        let finished = Set(
            snapshot.torrents.filter {
                $0.finished && $0.size > 0 && $0.downloaded > 0
            }.map(\.id))
        // stateCode 1 = checking files, 7 = checking resume data. `phase` can't be used here
        // because it reports .paused before .checking.
        let unfinished = Set(
            snapshot.torrents.filter {
                !$0.finished
                    && $0.stateCode != LibtorrentStateCode.checkingFiles.rawValue
                    && $0.stateCode != LibtorrentStateCode.checkingResumeData.rawValue
            }.map(\.id))
        if hasLoadedSnapshot {
            let newlyFinished = finished.intersection(unfinishedIDs)
            if !newlyFinished.isEmpty {
                // A download that completes while the window is in the
                // background is exactly the event the user wants to know about.
                completionAttention()
                let completed = snapshot.torrents.filter { newlyFinished.contains($0.id) }
                completionNotification(completed.map(\.name))
                if completed.count == 1, let torrent = completed.first {
                    let path =
                        Self.safeTorrentChildURL(savePath: torrent.savePath, name: torrent.name)?.path
                        ?? torrent.savePath
                    showToast(
                        L("Download completato"),
                        kind: .success,
                        detail: torrent.name,
                        // A torrent about to move would leave this pointing at
                        // the old place; the move has its own "open folder".
                        actionTitle: moveCompletedDestination == nil ? L("Mostra nel Finder") : nil,
                        action: moveCompletedDestination == nil ? .reveal(path: path) : nil
                    )
                } else {
                    showToast(LF("%ld download completati", completed.count), kind: .success)
                }
                moveCompleted(completed)
            }
        }
        unfinishedIDs = unfinished
        if !hasLoadedSnapshot { hasLoadedSnapshot = true }

        // Enforce the seed limits, general or per torrent. Once a finished torrent
        // reaches one we pause it once and remember its ID in `ratioLimitSatisfiedIDs`, so if the user manually resumes it later
        // it is not immediately paused again on the next poll.
        let ratioLimit = currentSeedRatioLimit
        let hoursLimit = currentSeedTimeLimitHours
        let overrides = Preferences.torrentLimits()
        let anyOverride = overrides.values.contains { ($0.ratio ?? 0) > 0 || ($0.seedHours ?? 0) > 0 }
        if ratioLimit > 0 || hoursLimit > 0 || anyOverride {
            // Torrents waiting for their disk are not in the list but still exist.
            let presentIDs = Set(snapshot.torrents.map(\.id))
                .union(snapshot.waitingTorrents.flatMap { [$0.id, $0.v1ID].compactMap { $0 } })
            ratioLimitSatisfiedIDs.formIntersection(presentIDs)
            for torrent in snapshot.torrents {
                // While files are being checked the ratio is not known yet.
                if torrent.stateCode == LibtorrentStateCode.checkingFiles.rawValue
                    || torrent.stateCode == LibtorrentStateCode.checkingResumeData.rawValue
                {
                    continue
                }
                let reached = Self.reachedSeedLimit(
                    ratio: torrent.ratio, finishedSeconds: torrent.finishedSeconds,
                    generalRatio: ratioLimit, generalHours: hoursLimit, override: overrides[torrent.id])
                if reached == nil {
                    ratioLimitSatisfiedIDs.remove(torrent.id)
                    continue
                }
                guard torrent.finished, !torrent.paused else {
                    // Only treat a manual pause (!autoManaged) as already satisfied:
                    // a queued finished torrent is paused by the queue manager and
                    // must still be auto-paused if it later gets an active slot.
                    if torrent.finished && torrent.paused && !torrent.autoManaged {
                        ratioLimitSatisfiedIDs.insert(torrent.id)
                    }
                    continue
                }
                guard !ratioLimitSatisfiedIDs.contains(torrent.id) else { continue }
                ratioLimitSatisfiedIDs.insert(torrent.id)
                let torrentID = torrent.id
                let name = torrent.name
                let queued = enqueueSessionOperation { session in
                    torrentID.withCString { idPointer in
                        "pause".withCString { actionPointer in
                            vt_control(session, idPointer, actionPointer)
                        }
                    }
                } onSuccess: { [weak self] in
                    self?.showToast(
                        reached == .time
                            ? L("Seed completato (tempo di seed raggiunto)")
                            : L("Seed completato (limite rapporto raggiunto)"),
                        kind: .info,
                        detail: name
                    )
                    self?.poll()
                } onFailure: { [weak self] _ in
                    self?.ratioLimitSatisfiedIDs.remove(torrentID)
                }
                if !queued {
                    ratioLimitSatisfiedIDs.remove(torrentID)
                }
            }
        } else if !ratioLimitSatisfiedIDs.isEmpty {
            ratioLimitSatisfiedIDs.removeAll()
        }

        var next = pollState
        next.torrents = snapshot.torrents
        next.stats = snapshot.stats
        if !snapshot.stats.proxy.error.isEmpty,
            Self.isProxyProtocolOrAuthError(code: snapshot.stats.proxy.errorCode, raw: snapshot.stats.proxy.error)
        {
            next.stats.proxy.error = snapshot.stats.proxy.error
        } else if let proxyHealthError {
            next.stats.proxy.error = proxyHealthError
        } else if !snapshot.stats.proxy.error.isEmpty {
            next.stats.proxy.error = snapshot.stats.proxy.error
        } else {
            next.stats.proxy.error = ""
        }
        next.torrentsByID = Dictionary(
            snapshot.torrents.map { ($0.id, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        adoptHybridIDs(in: snapshot.torrents)
        trackQueueOrder(snapshot)
        if !torrentLimitsPrunedThisSession, hasSession {
            torrentLimitsPrunedThisSession = true
            // Torrents waiting for their disk still own their limits.
            let waitingLimitIDs = snapshot.waitingTorrents.flatMap { [$0.id, $0.v1ID].compactMap { $0 } }
            Preferences.pruneTorrentLimits(
                keeping: Set(next.torrentsByID.keys).union(waitingLimitIDs)
            )
        }

        // Idle poll: libtorrent answers every 800 ms, and most of the time
        // nothing changed. Skipping the publish keeps the UI out of re-render
        // loops when the user is not interacting with the app. We keep
        // appending to the rate history while rates are non-zero or while the
        // existing history still has non-zero samples, so the sparkline decays
        // back to zero after a transfer finishes instead of freezing on its
        // last wave.
        let stateChanged = next != pollState
        if stateChanged {
            // New torrents (startup, import, PEX restart) may have a persisted
            // per-torrent cap that the session does not know yet: libtorrent
            // does not keep it in the resume data.
            reapplyPersistedTorrentLimits(availableIDs: Set(next.torrentsByID.keys))
        }
        let historyActive =
            snapshot.downloadRate > 0
            || snapshot.uploadRate > 0
            || next.downloadHistory.contains(where: { $0 > 0 })
            || next.uploadHistory.contains(where: { $0 > 0 })
        if stateChanged || historyActive {
            appendHistory(Double(snapshot.downloadRate), to: &next.downloadHistory)
            appendHistory(Double(snapshot.uploadRate), to: &next.uploadHistory)
            pollState = next
        }

        if !selectedIDs.isEmpty {
            let validSelected = selectedIDs.intersection(Set(next.torrentsByID.keys))
            if validSelected != selectedIDs {
                let nextAnchor =
                    validSelected.contains(selectionAnchorID ?? "") ? selectionAnchorID : validSelected.first
                setSelection(TorrentListSelection.State(selectedIDs: validSelected, anchorID: nextAnchor))
            }
        }

        if let id = selectedID {
            if next.torrentsByID[id] != nil {
                detailTick += 1
                // Without state changes there is no file progress to refresh:
                // poll trackers at a slower cadence instead of every 2.4 s.
                if forceDetailRefresh || (stateChanged && detailTick % 3 == 0) || detailTick % 15 == 0 {
                    forceDetailRefresh = false
                    loadDetail(id)
                }
            } else {
                select(nil)
            }
        }
    }

    /// A hybrid torrent added from a v1 magnet changes id when its metadata
    /// arrives: move the saved speed limit and the selection to the new id.
    private func adoptHybridIDs(in torrents: [Torrent]) {
        for torrent in torrents where pollState.torrentsByID[torrent.id] == nil {
            guard let oldID = torrent.v1ID, oldID != torrent.id else { continue }
            let order = Preferences.queueOrder()
            if order.contains(oldID) {
                Preferences.setQueueOrder(order.map { $0 == oldID ? torrent.id : $0 })
            }
            if ratioLimitSatisfiedIDs.remove(oldID) != nil {
                ratioLimitSatisfiedIDs.insert(torrent.id)
            }
            let limits = Preferences.torrentLimits()
            if let limit = limits[oldID] {
                if limits[torrent.id] == nil {
                    Preferences.setTorrentLimit(limit, keyedBy: torrent.id)
                }
                Preferences.setTorrentLimit(nil, keyedBy: oldID)
            }
            if selectedIDs.contains(oldID) {
                setSelection(
                    TorrentListSelection.State(
                        selectedIDs: selectedIDs.subtracting([oldID]).union([torrent.id]),
                        anchorID: selectionAnchorID == oldID ? torrent.id : selectionAnchorID
                    )
                )
            }
        }
    }

    #if DEBUG
        func applyDemoSnapshot() {
            let list = DemoData.torrents()
            let down = list.reduce(Int64(0)) { $0 + $1.downloadRate }
            let up = list.reduce(Int64(0)) { $0 + $1.uploadRate }
            var stats = SessionStats(
                downloadRate: down,
                uploadRate: up,
                active: list.filter { !$0.paused }.count,
                paused: list.filter { $0.paused }.count,
                dhtNodes: 284,
                port: 6881
            )
            stats.actualPort = 6881
            stats.isListening = true
            stats.portmap = PortMapSnapshot(
                tcp: PortMapInfo(mapped: true, externalPort: 6881, transport: "UPnP"),
                udp: PortMapInfo(mapped: true, externalPort: 6881, transport: "UPnP"),
                error: ""
            )
            var next = PollState()
            next.torrents = list
            next.stats = stats
            next.torrentsByID = Dictionary(
                list.map { ($0.id, $0) },
                uniquingKeysWith: { _, latest in latest }
            )
            next.downloadHistory = DemoData.history(base: 8_400_000, spread: 0.42)
            next.uploadHistory = DemoData.history(base: 2_900_000, spread: 0.5)
            pollState = next
            if !hasLoadedSnapshot { hasLoadedSnapshot = true }
            if let id = selectedID {
                detail = DemoData.detail(for: list.first { $0.id == id })
            }
        }
    #endif

    private func reportCompletedMove(from previous: Torrent, to torrent: Torrent) {
        guard !previous.savePath.isEmpty, !torrent.savePath.isEmpty, previous.savePath != torrent.savePath
        else { return }
        // The raw strings differ: normalize before reporting, so a trailing
        // slash is not mistaken for a completed move.
        let oldPath = URL(fileURLWithPath: previous.savePath).standardizedFileURL.path
        let newPath = URL(fileURLWithPath: torrent.savePath).standardizedFileURL.path
        guard oldPath != newPath else { return }
        showToast(
            L("File spostati"),
            kind: .success,
            detail: torrent.savePath,
            actionTitle: L("Apri cartella"),
            action: .openFolder(path: torrent.savePath)
        )
    }

    private func reportCompletedRename(from previous: Torrent, to torrent: Torrent) {
        // A magnet also changes name, when its metadata arrives.
        guard previous.hasMetadata, torrent.hasMetadata, previous.name != torrent.name else { return }
        let path =
            Self.safeTorrentChildURL(savePath: torrent.savePath, name: torrent.name)?.path
            ?? torrent.savePath
        showToast(
            L("Rinominato"),
            kind: .success,
            detail: torrent.name,
            actionTitle: L("Mostra nel Finder"),
            action: .reveal(path: path)
        )
    }

    func loadDetail(_ id: String) {
        guard selectedID == id, !isShuttingDown, hasSession else {
            if selectedID == id {
                detail = nil
            }
            return
        }
        detailTask?.cancel()
        detailRequestID &+= 1
        let requestID = detailRequestID
        let generation = sessionGeneration
        detailTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            let decoded = await self.sessionController.detail(id: id)
            guard !Task.isCancelled else { return }
            self.applyDetail(decoded, id: id, generation: generation, requestID: requestID)
        }
    }

    func applyDetail(_ decoded: TorrentDetail?, id: String, generation: Int? = nil, requestID: Int? = nil) {
        guard selectedID == id, !isTrackingMenu() else { return }
        if let generation, generation != sessionGeneration {
            return
        }
        if let requestID, requestID != detailRequestID {
            return
        }
        guard let decoded else {
            // Never keep showing the previous snapshot when the fetch fails.
            detail = nil
            return
        }
        // Avoid republishing identical data: it re-renders the whole inspector.
        if decoded != detail {
            detail = decoded
        }
    }

    func applyDetailJSON(_ json: String?, id: String, generation: Int? = nil) {
        guard let json,
            let data = json.data(using: .utf8),
            let decoded = try? decoder.decode(TorrentDetail.self, from: data)
        else {
            applyDetail(nil, id: id, generation: generation)
            return
        }
        applyDetail(decoded, id: id, generation: generation)
    }

    #if DEBUG
        package func pollNowForTesting() {
            guard !isShuttingDown, !isRestartingSession, hasSession else { return }
            let generation = sessionGeneration
            let selected = selectedID
            guard
                let polled = sessionController.testPointerBox.withPointer({ pointer in
                    let snapshot = SessionController.readSnapshot(pointer)
                    let detail = selected.flatMap { SessionController.readDetail(pointer, id: $0) }
                    return (snapshot, detail)
                })
            else { return }
            finishPoll(polled.0.snapshot, generation: generation)
            if let selected {
                applyDetail(polled.1?.detail, id: selected, generation: generation)
            }
        }

        package func applySnapshotForTesting(_ snapshot: VertexSnapshot) {
            apply(snapshot)
        }

        package func applyDetailJSONForTesting(_ json: String?, id: String) {
            applyDetailJSON(json, id: id)
        }

        package func setConfigurationForTesting(_ configuration: SessionConfiguration) {
            configurationOverride = configuration
        }

        /// Test-only hook used to render the diagnostics view with the UPnP/NAT-PMP
        /// states (mapped, error, unmapped) without a real router or a live session.
        package func setStatsForTesting(_ stats: SessionStats) {
            var next = pollState
            next.stats = stats
            pollState = next
        }
    #endif
}
