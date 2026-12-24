#if DEBUG
    import Darwin
    import Foundation
    @testable import VertexKit

    /// Covers the poll loop's pure and edge-case logic: the TCP health probe for
    /// the SOCKS5 proxy (host normalization, local bind, timeout), and the
    /// `apply(_:)` decisions that only a hand-built snapshot can reach — the
    /// completion of a storage move, duplicate ids in one payload, the proxy
    /// error precedence and the automatic seed-ratio pause.
    enum EnginePollingTests {
        static func runAll() {
            print("\n\u{001B}[1m[Suite: EnginePollingTests]\u{001B}[0m")

            TestRunner.run("Engine: con un menu aperto la finestra non si aggiorna e gli avvisi non si perdono") {
                let workspace = try IntegrationWorkspace()
                let engine = try makeEngine(in: workspace, name: "menu-tracking")
                defer { shutdown(engine) }
                let torrent = Torrent.test(id: "menu", name: "menu")

                try onMain {
                    engine.isTrackingMenu = { true }
                    engine.finishPoll(
                        VertexSnapshot.test(torrents: [torrent], alertErrors: ["Permission denied"]),
                        generation: engine.sessionGeneration)
                    try TestRunner.assertTrue(engine.torrents.isEmpty, "Niente pubblicazioni a menu aperto")
                    try TestRunner.assertNil(engine.toast)

                    engine.isTrackingMenu = { false }
                    engine.finishPoll(VertexSnapshot.test(torrents: [torrent]), generation: engine.sessionGeneration)
                    try TestRunner.assertEqual(engine.torrents.map(\.id), ["menu"])
                    try TestRunner.assertEqual(engine.toast?.text, engine.localizedError("Permission denied"))
                }
            }

            TestRunner.run("Sonda proxy TCP: host, porta e binding locale") {
                // A real loopback listener: the probe must open a socket, not be
                // satisfied by a mock.
                let listener = try LoopbackListener(family: AF_INET, address: "127.0.0.1")
                defer { listener.close() }
                let closedPort = try TestsSupport.freeTCPPort()

                try TestRunner.assertFalse(
                    TorrentEngine.probeTCPConnection(host: "", port: listener.port, timeoutSeconds: 0.3),
                    "Un host vuoto non è raggiungibile"
                )
                try TestRunner.assertFalse(
                    TorrentEngine.probeTCPConnection(host: "   ", port: listener.port, timeoutSeconds: 0.3),
                    "Un host fatto di soli spazi non è raggiungibile"
                )
                try TestRunner.assertTrue(
                    TorrentEngine.probeTCPConnection(host: "127.0.0.1", port: listener.port, timeoutSeconds: 0.5),
                    "Un listener loopback deve risultare raggiungibile"
                )
                try TestRunner.assertFalse(
                    TorrentEngine.probeTCPConnection(host: "127.0.0.1", port: closedPort, timeoutSeconds: 0.3),
                    "Una porta chiusa deve essere un rifiuto, non un successo"
                )
                try TestRunner.assertFalse(
                    TorrentEngine.probeTCPConnection(host: "host.invalid", port: 1, timeoutSeconds: 0.3),
                    "Un nome che non risolve non è raggiungibile"
                )

                // Bracketed IPv6 literals are unwrapped before resolving.
                if let v6 = try? LoopbackListener(family: AF_INET6, address: "::1") {
                    defer { v6.close() }
                    try TestRunner.assertTrue(
                        TorrentEngine.probeTCPConnection(host: "[::1]", port: v6.port, timeoutSeconds: 0.5),
                        "Un listener IPv6 tra parentesi deve essere raggiunto"
                    )
                    try TestRunner.assertFalse(
                        TorrentEngine.probeTCPConnection(
                            host: "127.0.0.1",
                            port: listener.port,
                            bindAddress: "::1",
                            timeoutSeconds: 0.3
                        ),
                        "Un bind IPv6 su un socket IPv4 deve fallire, non degradare in chiaro"
                    )
                }

                // Local binding: a valid local address is used, an address that is
                // not ours is refused before any DNS lookup happens.
                try TestRunner.assertTrue(
                    TorrentEngine.probeTCPConnection(
                        host: "127.0.0.1",
                        port: listener.port,
                        bindAddress: "127.0.0.1",
                        timeoutSeconds: 0.5
                    ),
                    "Il binding su un indirizzo locale deve riuscire"
                )
                try TestRunner.assertFalse(
                    TorrentEngine.probeTCPConnection(
                        host: "127.0.0.1",
                        port: listener.port,
                        bindAddress: "203.0.113.7",
                        timeoutSeconds: 0.3
                    ),
                    "Un indirizzo che non appartiene alla macchina deve bloccare la sonda"
                )
                try TestRunner.assertFalse(
                    TorrentEngine.probeTCPConnection(
                        host: "127.0.0.1",
                        port: listener.port,
                        bindAddress: "non-un-indirizzo",
                        timeoutSeconds: 0.3
                    ),
                    "Un binding che non è un IP deve bloccare la sonda"
                )
            }

            TestRunner.run("Engine: apply riconosce lo spostamento completato e gli id duplicati") {
                let workspace = try IntegrationWorkspace()
                let engine = try makeEngine(in: workspace, name: "polling")
                defer { shutdown(engine) }

                // The first snapshot only marks the library as loaded: a save path
                // looks new on every launch and must not announce a move.
                let before = Torrent.test(id: "aaaa", name: "spostato", savePath: "/tmp/vertex-prima")
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(torrents: [before])) }
                try TestRunner.assertTrue(onMain { engine.hasLoadedSnapshot })
                try TestRunner.assertNil(onMain { engine.toast }, "Il primo snapshot non annuncia spostamenti")

                // `move_storage` is asynchronous: the real completion is the save
                // path changing in a later snapshot.
                let after = Torrent.test(id: "aaaa", name: "spostato", savePath: "/tmp/vertex-dopo")
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(torrents: [after])) }
                try TestRunner.assertNotNil(onMain { engine.toast }, "La fine dello spostamento va annunciata")
                try TestRunner.assertEqual(
                    onMain { engine.toast?.detail },
                    "/tmp/vertex-dopo",
                    "Il toast deve indicare la nuova cartella"
                )

                // A trailing slash is not a move.
                onMain { engine.dismissToast() }
                let samePath = Torrent.test(id: "aaaa", name: "spostato", savePath: "/tmp/vertex-dopo/")
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(torrents: [samePath])) }
                try TestRunner.assertNil(onMain { engine.toast }, "Una barra finale non è uno spostamento")

                // Two entries with the same id in one payload: the latest wins and
                // the dictionary never traps.
                let first = Torrent.test(id: "duplicato", name: "primo", progress: 0.1)
                let second = Torrent.test(id: "duplicato", name: "secondo", progress: 0.2)
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(torrents: [first, second])) }
                try TestRunner.assertEqual(onMain { engine.torrent(withID: "duplicato")?.name }, "secondo")

                // A selected row that disappears from the library clears the inspector.
                onMain {
                    engine.setSelection(
                        TorrentListSelection.State(selectedIDs: ["duplicato"], anchorID: "duplicato")
                    )
                }
                try TestRunner.assertEqual(onMain { engine.selectedID }, "duplicato")
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(torrents: [])) }
                try TestRunner.assertNil(onMain { engine.selectedID }, "Un torrent sparito non resta selezionato")
                try TestRunner.assertNil(onMain { engine.detail })

                // Alerts from the bridge reach the user once, and a repeated alert
                // is not shown twice in a row.
                onMain { engine.dismissToast() }
                onMain {
                    engine.applySnapshotForTesting(
                        VertexSnapshot.test(alertErrors: ["Permission denied", "No such file"])
                    )
                }
                try TestRunner.assertNotNil(onMain { engine.toast }, "Il primo alert va mostrato")
                try TestRunner.assertEqual(onMain { engine.toast?.detail }, Optional(L("File non trovato.")))
                onMain { engine.dismissToast() }
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(alertErrors: ["Permission denied"])) }
                try TestRunner.assertNil(
                    onMain { engine.toast },
                    "Un alert già mostrato non deve riapparire a ogni poll"
                )
            }

            TestRunner.run("Engine: i torrent in attesa del disco sono annunciati e tengono i limiti") {
                let waitingID = "2222222222222222222222222222222222222222"
                let limit = Preferences.TorrentLimit(downloadKB: 48)
                Preferences.setTorrentLimit(limit, keyedBy: waitingID)
                defer { Preferences.setTorrentLimit(nil, keyedBy: waitingID) }
                let workspace = try IntegrationWorkspace()
                let engine = try makeEngine(in: workspace, name: "waiting")
                defer { shutdown(engine) }

                let snapshot = VertexSnapshot.test(waiting: [(id: waitingID, savePath: "/Volumes/Disco")])
                onMain { engine.applySnapshotForTesting(snapshot) }
                try TestRunner.assertEqual(
                    onMain { engine.toast?.text }, Optional(LF("Torrent in attesa del disco: %ld", 1))
                )
                try TestRunner.assertTrue(onMain { engine.toast?.detail?.contains("/Volumes/Disco") } == true)
                try TestRunner.assertEqual(Preferences.torrentLimits()[waitingID], limit)

                onMain { engine.dismissToast() }
                onMain { engine.applySnapshotForTesting(snapshot) }
                try TestRunner.assertNil(onMain { engine.toast }, "Lo stesso avviso non va ripetuto a ogni poll")
            }

            TestRunner.run("Engine: un magnet ibrido tiene limite e selezione al cambio di id") {
                let oldID = "3333333333333333333333333333333333333333"
                let newID = "4444444444444444444444444444444444444444"
                let limit = Preferences.TorrentLimit(downloadKB: 24)
                let workspace = try IntegrationWorkspace()
                let engine = try makeEngine(in: workspace, name: "hybrid")
                defer { shutdown(engine) }
                defer {
                    Preferences.setTorrentLimit(nil, keyedBy: oldID)
                    Preferences.setTorrentLimit(nil, keyedBy: newID)
                }

                let magnet = Torrent.test(id: oldID, name: "ibrido")
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(torrents: [magnet])) }
                Preferences.setTorrentLimit(limit, keyedBy: oldID)
                onMain { engine.select(oldID) }

                let resolved = Torrent.test(id: newID, name: "ibrido", v1ID: oldID)
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(torrents: [resolved])) }
                try TestRunner.assertEqual(Preferences.torrentLimits()[newID], limit)
                try TestRunner.assertNil(Preferences.torrentLimits()[oldID])
                try TestRunner.assertEqual(onMain { engine.selectedID }, Optional(newID))
            }

            TestRunner.run("Engine: precedenza dell'errore proxy nel poll") {
                let workspace = try IntegrationWorkspace()
                let engine = try makeEngine(in: workspace, name: "proxy-priority")
                defer { shutdown(engine) }

                // A SOCKS5 protocol/auth failure is authoritative: the probe must
                // never overwrite it with a generic "connection refused".
                let socksError = ProxyInfo(
                    enabled: true,
                    type: "socks5",
                    hostname: "127.0.0.1",
                    port: 1080,
                    error: "socks general failure"
                )
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(proxy: socksError)) }
                try TestRunner.assertEqual(onMain { engine.stats.proxy.error }, "socks general failure")

                // A transport error reported only by the health probe wins over an
                // empty bridge error, so the UI stops claiming the proxy is fine.
                onMain { engine.proxyHealthError = "Connessione rifiutata" }
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(proxy: ProxyInfo(enabled: true))) }
                try TestRunner.assertEqual(onMain { engine.stats.proxy.error }, "Connessione rifiutata")

                // A non-protocol bridge error is kept as it is.
                onMain { engine.proxyHealthError = nil }
                let plainError = ProxyInfo(
                    enabled: true,
                    type: "socks5",
                    hostname: "127.0.0.1",
                    port: 1080,
                    error: "Timeout"
                )
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(proxy: plainError)) }
                try TestRunner.assertEqual(onMain { engine.stats.proxy.error }, "Timeout")

                // With nothing wrong the published error is empty, never stale.
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(proxy: ProxyInfo(enabled: true))) }
                try TestRunner.assertEqual(onMain { engine.stats.proxy.error }, "")
            }

            TestRunner.run("Engine: limite di rapporto automatico in pausa") {
                let workspace = try IntegrationWorkspace()
                let (engine, configuration) = try makeEngineWithConfiguration(in: workspace, name: "ratio")
                defer { shutdown(engine) }

                var limited = configuration
                limited.seedRatioLimit = 1.5
                onMain { engine.setConfigurationForTesting(limited) }
                try TestRunner.assertEqual(onMain { engine.currentSeedRatioLimit }, 1.5)

                // A finished torrent above the limit is paused once and remembered.
                let reached = Torrent.test(
                    id: "00000000000000000000000000000000000000aa",
                    name: "oltre il limite",
                    progress: 1.0,
                    finished: true,
                    seeding: true,
                    ratio: 2.0
                )
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(torrents: [reached])) }
                try TestRunner.assertTrue(
                    onMain { engine.ratioLimitSatisfiedIDs.contains(reached.id) },
                    "Un torrent oltre il limite va ricordato"
                )
                // The pause itself fails for an id the session does not know: the
                // mark must be dropped so the next poll retries instead of lying.
                try waitUntil("rollback del limite di rapporto") {
                    onMain { !engine.ratioLimitSatisfiedIDs.contains(reached.id) }
                }

                // A manually paused torrent that already passed the limit counts as
                // satisfied and is not paused again when the user resumes it.
                let pausedByUser = Torrent.test(
                    id: "00000000000000000000000000000000000000bb",
                    name: "in pausa manuale",
                    progress: 1.0,
                    finished: true,
                    seeding: true,
                    paused: true,
                    ratio: 1.9
                )
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(torrents: [pausedByUser])) }
                try TestRunner.assertTrue(
                    onMain { engine.ratioLimitSatisfiedIDs.contains(pausedByUser.id) },
                    "Una pausa manuale sopra il limite vale come soddisfatta"
                )

                // A queued finished torrent is paused by the queue manager, not by
                // the user: it must stay a candidate.
                let queued = Torrent.test(
                    id: "00000000000000000000000000000000000000cc",
                    name: "in coda",
                    progress: 1.0,
                    finished: true,
                    seeding: true,
                    paused: true,
                    autoManaged: true,
                    ratio: 1.9
                )
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(torrents: [queued])) }
                try TestRunner.assertFalse(
                    onMain { engine.ratioLimitSatisfiedIDs.contains(queued.id) },
                    "Un torrent in coda non è stato messo in pausa dall'utente"
                )

                // Turning the limit off forgets every mark.
                var unlimited = configuration
                unlimited.seedRatioLimit = 0
                onMain { engine.setConfigurationForTesting(unlimited) }
                _ = onMain { engine.ratioLimitSatisfiedIDs.insert("residuo") }
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(torrents: [])) }
                try TestRunner.assertEqual(
                    onMain { engine.ratioLimitSatisfiedIDs.count },
                    0,
                    "Senza limite non deve restare nessun id soddisfatto"
                )
            }

            TestRunner.run("Engine: limiti di seed generali e per torrent") {
                func reached(_ ratio: Double, _ seconds: Int64, _ override: Preferences.TorrentLimit?) -> Bool? {
                    switch TorrentEngine.reachedSeedLimit(
                        ratio: ratio, finishedSeconds: seconds, generalRatio: 2, generalHours: 1, override: override)
                    {
                    case .ratio: return true
                    case .time: return false
                    case nil: return nil
                    }
                }
                // true: ratio, false: time, nil: keep seeding.
                try TestRunner.assertEqual(reached(1.9, 3599, nil), nil)
                try TestRunner.assertEqual(reached(2.0, 0, nil), true)
                try TestRunner.assertEqual(reached(0, 3600, nil), false)
                try TestRunner.assertEqual(reached(9, 9999, .init(ratio: 0, seedHours: 0)), nil)
                try TestRunner.assertEqual(reached(2.5, 0, .init(ratio: 3)), nil)
                try TestRunner.assertEqual(reached(0, 3600, .init(seedHours: 2)), nil)
                try TestRunner.assertEqual(reached(1.0, 0, .init(ratio: 1)), true)

                // Limits saved by earlier releases carry only the speeds.
                let old = try JSONDecoder().decode(
                    Preferences.TorrentLimit.self, from: Data(#"{"downloadKB":48,"uploadKB":0}"#.utf8))
                try TestRunner.assertEqual(old, Preferences.TorrentLimit(downloadKB: 48))
                try TestRunner.assertFalse(Preferences.TorrentLimit(ratio: 0).isUnlimited)

                // A time limit alone pauses a finished torrent.
                let workspace = try IntegrationWorkspace()
                let (engine, configuration) = try makeEngineWithConfiguration(in: workspace, name: "seed-time")
                defer { shutdown(engine) }
                var limited = configuration
                limited.seedTimeLimitHours = 1
                onMain { engine.setConfigurationForTesting(limited) }
                let done = Torrent.test(
                    id: "00000000000000000000000000000000000000ee", name: "da fermare", progress: 1.0,
                    finished: true, seeding: true, finishedSeconds: 3600)
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(torrents: [done])) }
                try TestRunner.assertTrue(onMain { engine.ratioLimitSatisfiedIDs.contains(done.id) })
            }

            TestRunner.run("Engine: la ripresa oltre il limite di rapporto sopravvive al riavvio") {
                let workspace = try IntegrationWorkspace()
                Preferences.userDefaults.removeObject(forKey: PrefKey.ratioSatisfiedIDs)
                defer { Preferences.userDefaults.removeObject(forKey: PrefKey.ratioSatisfiedIDs) }
                let id = "00000000000000000000000000000000000000dd"
                func torrent(stateCode: Int = 5, paused: Bool, ratio: Double) -> Torrent {
                    Torrent.test(
                        id: id, name: "ripreso", stateCode: stateCode, progress: 1.0, finished: stateCode == 5,
                        seeding: stateCode == 5, paused: paused, ratio: ratio)
                }

                do {
                    let (engine, configuration) = try makeEngineWithConfiguration(in: workspace, name: "ratio-first")
                    defer { shutdown(engine) }
                    var limited = configuration
                    limited.seedRatioLimit = 1.5
                    onMain { engine.setConfigurationForTesting(limited) }
                    onMain {
                        engine.applySnapshotForTesting(
                            VertexSnapshot.test(torrents: [torrent(paused: true, ratio: 2.0)]))
                    }
                }

                let (engine, configuration) = try makeEngineWithConfiguration(in: workspace, name: "ratio-second")
                defer { shutdown(engine) }
                var limited = configuration
                limited.seedRatioLimit = 1.5
                onMain { engine.setConfigurationForTesting(limited) }
                try TestRunner.assertTrue(
                    onMain { engine.ratioLimitSatisfiedIDs.contains(id) },
                    "Il segno va riletto al riavvio")

                // While the files are being checked the ratio reads as zero, and
                // a torrent waiting for its disk is not in the list at all.
                onMain {
                    engine.applySnapshotForTesting(
                        VertexSnapshot.test(torrents: [torrent(stateCode: 1, paused: false, ratio: 0)]))
                }
                onMain {
                    engine.applySnapshotForTesting(
                        VertexSnapshot.test(waiting: [(id: id, savePath: "/Volumes/assente")]))
                }
                try TestRunner.assertTrue(
                    onMain { engine.ratioLimitSatisfiedIDs.contains(id) },
                    "Verifica in corso e disco assente non cancellano la scelta")
                onMain {
                    engine.applySnapshotForTesting(
                        VertexSnapshot.test(torrents: [torrent(paused: false, ratio: 2.0)]))
                }
                try TestRunner.assertTrue(onMain { engine.ratioLimitSatisfiedIDs.contains(id) })

                // Removed for good: nothing keeps the mark.
                onMain { engine.applySnapshotForTesting(VertexSnapshot.test(torrents: [])) }
                try TestRunner.assertEqual(onMain { engine.ratioLimitSatisfiedIDs.count }, 0)
            }

            TestRunner.run("Binding: candidati per un indirizzo sparito") {
                let en0 = NetworkInterface(name: "en0", address: "192.168.1.5")
                let utun3 = NetworkInterface(name: "utun3", address: "10.8.0.7")
                let utun5 = NetworkInterface(name: "utun5", address: "10.9.0.3")
                let all = [en0, utun5, utun3]
                func candidates(_ address: String, _ name: String) -> [NetworkInterface] {
                    LocalNetwork.rebindCandidates(missing: address, interfaceName: name, interfaces: all)
                }
                try TestRunner.assertEqual(
                    candidates("10.8.0.2", "utun3"), [utun3, utun5], "Prima la stessa interfaccia, mai en0")
                try TestRunner.assertEqual(candidates("10.8.0.2", "utun9"), [utun5, utun3])
                try TestRunner.assertEqual(candidates("192.168.1.9", "en0"), [en0])
                try TestRunner.assertEqual(candidates("192.168.1.9", "en7"), [])
                try TestRunner.assertEqual(candidates("10.8.0.2", ""), [], "Senza nome non si propone nulla")
                try TestRunner.assertEqual(candidates("10.9.0.3", "utun5"), [], "Indirizzo ancora presente")
            }

            TestRunner.run("Engine: propone il nuovo indirizzo e non lo cambia da solo") {
                let workspace = try IntegrationWorkspace()
                let defaults = Preferences.userDefaults
                defaults.set("203.0.113.9", forKey: PrefKey.bindAddress)
                defaults.set("utun3", forKey: PrefKey.bindInterfaceName)
                defer {
                    defaults.removeObject(forKey: PrefKey.bindAddress)
                    defaults.removeObject(forKey: PrefKey.bindInterfaceName)
                }
                let bound = SessionConfiguration(
                    downloadPath: try workspace.directory("rebind-download").path,
                    resumePath: try workspace.directory("rebind-resume").path,
                    port: Int32(try TestsSupport.freeTCPPort()),
                    bindAddress: "203.0.113.9"
                )
                let engine = onMain { TorrentEngine(configuration: bound) }
                defer { shutdown(engine) }
                let proposal = NetworkInterface(name: "utun5", address: "10.9.0.3")
                onMain { engine.interfaceScanner = { [proposal] } }

                try waitFor(engine) { engine.bindCandidate == proposal }
                try TestRunner.assertEqual(defaults.string(forKey: PrefKey.bindAddress), "203.0.113.9")
                try TestRunner.assertEqual(
                    onMain { engine.toast?.action },
                    .rebind(name: "utun5", address: "10.9.0.3"))

                onMain { engine.rebind(to: proposal) }
                try TestRunner.assertEqual(defaults.string(forKey: PrefKey.bindAddress), "10.9.0.3")
                try TestRunner.assertEqual(defaults.string(forKey: PrefKey.bindInterfaceName), "utun5")
                try TestRunner.assertNil(onMain { engine.bindCandidate })
            }

            TestRunner.run("Stop del Mac: solo per download attivi e verifiche") {
                let now = Date()
                func holds(_ torrent: Torrent, received seconds: TimeInterval?) -> Bool {
                    let dates = seconds.map { [torrent.id: now.addingTimeInterval(-$0)] } ?? [:]
                    return TorrentEngine.shouldPreventSleep(torrents: [torrent], lastReceived: dates, now: now)
                }
                let downloading = Torrent.test(id: "a", name: "a")
                try TestRunner.assertTrue(holds(downloading, received: 10))
                try TestRunner.assertFalse(holds(downloading, received: 400), "Senza dati da 5 minuti")
                try TestRunner.assertFalse(holds(downloading, received: nil), "Mai ricevuto nulla")
                try TestRunner.assertFalse(holds(Torrent.test(id: "a", name: "a", paused: true), received: 1))
                try TestRunner.assertFalse(holds(Torrent.test(id: "a", name: "a", finished: true), received: 1))
                try TestRunner.assertTrue(holds(Torrent.test(id: "a", name: "a", stateCode: 1), received: nil))

                let workspace = try IntegrationWorkspace()
                let engine = try makeEngine(in: workspace, name: "sleep")
                defer {
                    Preferences.userDefaults.removeObject(forKey: PrefKey.preventSleep)
                    shutdown(engine)
                }
                let counter = onMain { PollBox<[Int]>([0, 0]) }
                onMain {
                    engine.beginSleepActivity = {
                        counter.value?[0] += 1
                        return NSObject()
                    }
                    engine.endSleepActivity = { _ in counter.value?[1] += 1 }
                }
                let active = Torrent.test(id: "a", name: "a", downloadRate: 1000)
                onMain { engine.refreshSleepAssertion(torrents: [active]) }
                try TestRunner.assertEqual(onMain { counter.value }, [0, 0], "Opzione disattivata per default")

                Preferences.userDefaults.set(true, forKey: PrefKey.preventSleep)
                onMain {
                    engine.refreshSleepAssertion(torrents: [active])
                    engine.refreshSleepAssertion(torrents: [active])
                }
                try TestRunner.assertEqual(onMain { counter.value }, [1, 0], "Una sola attività alla volta")
                onMain { shutdown(engine) }
                try TestRunner.assertEqual(onMain { counter.value }, [1, 1], "Rilasciata allo spegnimento")
            }

            TestRunner.run("Engine: guardie del dettaglio fuori selezione e richieste obsolete") {
                let workspace = try IntegrationWorkspace()
                let engine = try makeEngine(in: workspace, name: "detail-guards")
                defer { shutdown(engine) }

                // No selection: a detail load is a no-op, not a crash.
                onMain { engine.loadDetail("non-selezionato") }
                try TestRunner.assertNil(onMain { engine.detail })

                let fixture = IntegrationFixture.v1
                try TestRunner.assertNil(
                    onMain {
                        engine.addTorrentFile(
                            fixture.torrentURL,
                            destination: engineDownloadPath(workspace, "detail-guards"),
                            startPaused: true,
                            sequential: false
                        )
                    }
                )
                try waitFor(engine) { engine.torrents.count == 1 }
                guard let torrent = onMain({ engine.torrents.first }) else {
                    try TestRunner.assertTrue(false, "Il torrent fixture deve essere presente")
                    return
                }

                onMain { engine.select(torrent.id) }
                try waitUntil("dettaglio del torrent selezionato") { onMain { engine.detail != nil } }
                guard let detail = onMain({ engine.detail }) else {
                    try TestRunner.assertTrue(false, "Il dettaglio deve essere disponibile")
                    return
                }

                // A detail for another row, or from a previous session/request, is
                // dropped instead of overwriting the inspector.
                onMain { engine.applyDetail(detail, id: "altro-torrent") }
                onMain { engine.applyDetail(detail, id: torrent.id, generation: engine.sessionGeneration + 7) }
                onMain { engine.applyDetail(detail, id: torrent.id, requestID: engine.detailRequestID &+ 7) }
                try TestRunner.assertEqual(
                    onMain { engine.detail },
                    Optional(detail),
                    "Il dettaglio valido non deve cambiare"
                )

                // A failed fetch clears the inspector instead of keeping stale rows.
                onMain { engine.applyDetailJSONForTesting("non-json", id: torrent.id) }
                try TestRunner.assertNil(onMain { engine.detail })
            }
        }

        // MARK: - Helpers

        /// Minimal loopback listener used by the probe test. It accepts into the
        /// kernel backlog, so a successful `connect` is enough and no thread is
        /// needed.
        private final class LoopbackListener {
            private let descriptor: Int32
            let port: Int
            private var closed = false

            init(family: Int32, address: String) throws {
                let fd = socket(family, SOCK_STREAM, 0)
                guard fd >= 0 else { throw IntegrationTestError.io("socket() fallita") }
                var bound = false
                defer {
                    if !bound {
                        _ = Darwin.close(fd)
                    }
                }

                if family == AF_INET {
                    var addr = sockaddr_in()
                    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                    addr.sin_family = sa_family_t(AF_INET)
                    addr.sin_port = 0
                    guard address.withCString({ inet_pton(AF_INET, $0, &addr.sin_addr) }) == 1 else {
                        throw IntegrationTestError.io("inet_pton IPv4 fallita")
                    }
                    let rc = withUnsafePointer(to: &addr) { pointer in
                        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                            Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                        }
                    }
                    guard rc == 0 else { throw IntegrationTestError.io("bind() IPv4 fallita") }
                } else {
                    var addr = sockaddr_in6()
                    addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
                    addr.sin6_family = sa_family_t(AF_INET6)
                    addr.sin6_port = 0
                    guard address.withCString({ inet_pton(AF_INET6, $0, &addr.sin6_addr) }) == 1 else {
                        throw IntegrationTestError.io("inet_pton IPv6 fallita")
                    }
                    let rc = withUnsafePointer(to: &addr) { pointer in
                        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                            Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
                        }
                    }
                    guard rc == 0 else { throw IntegrationTestError.io("bind() IPv6 fallita") }
                }

                guard Darwin.listen(fd, 4) == 0 else { throw IntegrationTestError.io("listen() fallita") }
                bound = true
                descriptor = fd

                var storage = sockaddr_storage()
                var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
                let nameResult = withUnsafeMutablePointer(to: &storage) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        Darwin.getsockname(fd, $0, &length)
                    }
                }
                guard nameResult == 0 else { throw IntegrationTestError.io("getsockname() fallita") }
                var assigned: UInt16 = 0
                withUnsafePointer(to: &storage) { pointer in
                    pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                        assigned = $0.pointee.sin_port
                    }
                }
                port = Int(UInt16(bigEndian: assigned))
            }

            func close() {
                guard !closed else { return }
                closed = true
                _ = Darwin.close(descriptor)
            }

            deinit {
                close()
            }
        }

        private static func makeEngine(
            in workspace: IntegrationWorkspace,
            name: String
        ) throws -> TorrentEngine {
            try makeEngineWithConfiguration(in: workspace, name: name).engine
        }

        private static func makeEngineWithConfiguration(
            in workspace: IntegrationWorkspace,
            name: String
        ) throws -> (engine: TorrentEngine, configuration: SessionConfiguration) {
            let download = try workspace.directory("\(name)-download")
            let resume = try workspace.directory("\(name)-resume")
            let port = try TestsSupport.freeTCPPort()
            let configuration = SessionConfiguration(
                downloadPath: download.path,
                resumePath: resume.path,
                port: Int32(port)
            )
            let engine = onMain { TorrentEngine(configuration: configuration) }
            try onMain {
                try TestRunner.assertTrue(engine.isReady, "L'engine di test non è riuscito ad avviare la sessione")
            }
            return (engine, configuration)
        }

        private static func engineDownloadPath(
            _ workspace: IntegrationWorkspace,
            _ name: String
        ) -> String {
            workspace.root.appendingPathComponent("\(name)-download", isDirectory: true).path
        }

        private static func waitFor(
            _ engine: TorrentEngine,
            timeout: TimeInterval = 15,
            _ condition: @escaping @Sendable @MainActor () -> Bool
        ) throws {
            try TestsSupport.waitFor("condizione dell'engine", timeout: timeout) {
                onMain {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                    engine.pollNowForTesting()
                    return condition()
                }
            }
        }

        private static func waitUntil(
            _ description: String,
            timeout: TimeInterval = 10,
            _ condition: () -> Bool
        ) throws {
            try TestsSupport.waitFor(description, timeout: timeout) {
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                return condition()
            }
        }

        private static func shutdown(_ engine: TorrentEngine) {
            let box = onMain { PollBox<Void>() }
            onMain { engine.shutdown { box.isDone = true } }
            let deadline = Date().addingTimeInterval(10)
            while !onMain({ box.isDone }) && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
        }
    }

    @MainActor
    private final class PollBox<T> {
        var value: T?
        var isDone = false

        init(_ value: T? = nil) {
            self.value = value
        }
    }
#endif
