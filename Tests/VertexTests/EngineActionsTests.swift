#if DEBUG
    import AppKit
    import Foundation
    @testable import VertexKit

    /// Exercises the engine actions that the rest of the suite does not touch:
    /// the bulk selection commands, the per-torrent speed caps, tracker edits,
    /// the DHT popover actions, external URL intake and the storage move.
    /// Every test runs against a real loopback session so the bridge round trip
    /// is part of the assertion.
    enum EngineActionsTests {
        static func runAll() {
            print("\n\u{001B}[1m[Suite: EngineActionsTests]\u{001B}[0m")

            TestRunner.run("Cestino: solo i file del torrent, mai attraverso un symlink") {
                try trashDisposal()
            }

            TestRunner.run("Engine: rimuovi e sposta i file nel Cestino") {
                try removeMovingFilesToTrash()
            }

            TestRunner.run("Engine: operazioni in blocco su più torrent") {
                let workspace = try IntegrationWorkspace()
                let engine = try makeEngine(in: workspace, name: "bulk")
                defer { shutdown(engine) }

                let downloadPath = engineDownloadPath(workspace, "bulk")
                for fixture in [IntegrationFixture.v1, IntegrationFixture.v2] {
                    try TestRunner.assertNil(
                        onMain {
                            engine.addTorrentFile(
                                fixture.torrentURL,
                                destination: downloadPath,
                                startPaused: true,
                                sequential: false
                            )
                        }
                    )
                }
                try waitFor(engine) { engine.torrents.count == 2 }

                // Select every visible row: two ids belong to the multi-selection
                // path, so no single torrent is promoted to the inspector.
                let visible = onMain { engine.torrents.map(\.id) }
                onMain { engine.selectAll(visibleIDs: visible) }
                try TestRunner.assertEqual(onMain { engine.selectedIDs.count }, 2)
                try TestRunner.assertNil(onMain { engine.detail }, "Due selezionati non hanno dettaglio unico")

                // Bulk pause: the queued torrents go first, the active ones after.
                var list = onMain { engine.torrents }
                onMain { engine.pause(list) }
                try waitFor(engine) { engine.torrents.count == 2 && engine.torrents.allSatisfy(\.paused) }

                // Bulk resume.
                list = onMain { engine.torrents }
                onMain { engine.resume(list) }
                try waitFor(engine) { engine.torrents.allSatisfy { !$0.paused } }

                // Bulk toggle with at least one active torrent pauses the group.
                list = onMain { engine.torrents }
                onMain { engine.togglePause(list) }
                try waitFor(engine) { engine.torrents.allSatisfy(\.paused) }

                // Bulk toggle with the whole group paused resumes it.
                list = onMain { engine.torrents }
                onMain { engine.togglePause(list) }
                try waitFor(engine) { engine.torrents.allSatisfy { !$0.paused } }

                // Bulk re-announce answers with one toast for the whole group.
                onMain { engine.dismissToast() }
                list = onMain { engine.torrents }
                onMain { engine.reannounce(list) }
                try waitUntil("toast dell'annuncio multiplo") { onMain { engine.toast != nil } }

                // Per-torrent caps applied to both ids.
                let ids = onMain { engine.torrents.map(\.id) }
                let limit = Preferences.TorrentLimit(downloadKB: 64, uploadKB: 32)
                for id in ids {
                    onMain { engine.setTorrentLimits(limit, torrentID: id) }
                }
                try waitFor(engine) { engine.appliedTorrentLimitIDs.count == 2 }
                for id in ids {
                    try TestRunner.assertEqual(Preferences.torrentLimits()[id], limit)
                }

                // Bulk removal clears the marks, the persisted caps and the selection.
                onMain { engine.dismissToast() }
                list = onMain { engine.torrents }
                onMain { engine.remove(list, deleteFiles: false) }
                try waitFor(engine) { engine.torrents.isEmpty }
                try TestRunner.assertEqual(onMain { engine.selectedIDs.count }, 0, "La selezione non deve sopravvivere")
                try TestRunner.assertEqual(onMain { engine.appliedTorrentLimitIDs.count }, 0)
                for id in ids {
                    try TestRunner.assertNil(
                        Preferences.torrentLimits()[id],
                        "Il limite di un torrent rimosso non deve restare persistito"
                    )
                }
            }

            TestRunner.run("Engine: limiti per torrent, riapplicazione e rollback") {
                let workspace = try IntegrationWorkspace()
                // A cap left behind by a torrent that vanished outside the app
                // (lost .resume file) is pruned on the session's first snapshot.
                let orphan = "1111111111111111111111111111111111111111"
                Preferences.setTorrentLimit(Preferences.TorrentLimit(downloadKB: 32), keyedBy: orphan)
                let engine = try makeEngine(in: workspace, name: "limits")
                defer { shutdown(engine) }
                // The test initializer does not start the polling loop.
                onMain { engine.poll() }
                try waitUntil("limite orfano rimosso al primo snapshot") {
                    Preferences.torrentLimits()[orphan] == nil
                }

                let fixture = IntegrationFixture.v1
                try TestRunner.assertNil(
                    onMain {
                        engine.addTorrentFile(
                            fixture.torrentURL,
                            destination: engineDownloadPath(workspace, "limits"),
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
                let id = torrent.id

                let limit = Preferences.TorrentLimit(downloadKB: 64, uploadKB: 16)
                onMain { engine.setTorrentLimits(limit, torrentID: id) }
                try waitFor(engine) { engine.appliedTorrentLimitIDs.contains(id) }
                try TestRunner.assertEqual(Preferences.torrentLimits()[id], limit)

                // Simulate the next app launch: the engine lost the marks but the
                // caps are still in the preferences and must be re-sent once.
                onMain { engine.appliedTorrentLimitIDs.removeAll() }
                onMain { engine.reapplyPersistedTorrentLimits(availableIDs: [id]) }
                try waitFor(engine) { engine.appliedTorrentLimitIDs.contains(id) }

                // A cap for a torrent that is no longer there is not attempted.
                onMain { engine.appliedTorrentLimitIDs.removeAll() }
                onMain { engine.reapplyPersistedTorrentLimits(availableIDs: ["assente"]) }
                try TestRunner.assertEqual(onMain { engine.appliedTorrentLimitIDs.count }, 0)

                // Clearing the cap removes both the mark and the preference.
                onMain { engine.setTorrentLimits(nil, torrentID: id) }
                try waitFor(engine) { !engine.appliedTorrentLimitIDs.contains(id) }
                try TestRunner.assertNil(Preferences.torrentLimits()[id])

                // An all-zero limit is "no cap", not a cap of zero.
                onMain {
                    engine.setTorrentLimits(Preferences.TorrentLimit(downloadKB: 0, uploadKB: 0), torrentID: id)
                }
                try waitFor(engine) { !engine.appliedTorrentLimitIDs.contains(id) }
                try TestRunner.assertNil(Preferences.torrentLimits()[id])

                // A refused cap must be rolled back: the UI may not claim a limit
                // the engine never applied.
                onMain { engine.dismissToast() }
                let ghost = "0000000000000000000000000000000000000000"
                onMain {
                    engine.setTorrentLimits(
                        Preferences.TorrentLimit(downloadKB: 128, uploadKB: 8),
                        torrentID: ghost
                    )
                }
                try waitUntil("toast di errore per il limite rifiutato") { onMain { engine.toast != nil } }
                try TestRunner.assertNil(
                    Preferences.torrentLimits()[ghost],
                    "Un limite rifiutato dal motore non deve restare nelle preferenze"
                )
            }

            TestRunner.run("Engine: tracker, magnet e copia del link") {
                let workspace = try IntegrationWorkspace()
                let engine = try makeEngine(in: workspace, name: "trackers")
                defer { shutdown(engine) }

                let downloadPath = engineDownloadPath(workspace, "trackers")
                for fixture in [IntegrationFixture.v1, IntegrationFixture.v2] {
                    try TestRunner.assertNil(
                        onMain {
                            engine.addTorrentFile(
                                fixture.torrentURL,
                                destination: downloadPath,
                                startPaused: true,
                                sequential: false
                            )
                        }
                    )
                }
                try waitFor(engine) { engine.torrents.count == 2 }
                guard let first = onMain({ engine.torrents.first }),
                    let second = onMain({ engine.torrents.last })
                else {
                    try TestRunner.assertTrue(false, "I due torrent fixture devono essere presenti")
                    return
                }

                onMain { engine.select(first.id) }
                try waitUntil("dettaglio del torrent selezionato") { onMain { engine.detail != nil } }

                // New tracker list on the selected torrent: the inspector detail is
                // re-read after the mutation instead of trusting the stale copy.
                let selectedBox = onMain { ActionBox<Bool>() }
                onMain {
                    engine.setTrackers(
                        ["udp://tracker.example.com:1337/announce"],
                        torrentID: first.id
                    ) { ok in
                        selectedBox.value = ok
                        selectedBox.isDone = true
                    }
                }
                try waitUntil("esito setTrackers sul torrent selezionato") { onMain { selectedBox.isDone } }
                try TestRunner.assertTrue(onMain { selectedBox.value } ?? false, "La sostituzione deve riuscire")
                try waitUntil("tracker visibile nel dettaglio") {
                    onMain {
                        (engine.detail?.trackers ?? []).contains { $0.url.contains("tracker.example.com") }
                    }
                }

                // Same operation on a torrent that is not selected: no detail fetch,
                // just a refresh flag and a poll.
                let otherBox = onMain { ActionBox<Bool>() }
                onMain {
                    engine.setTrackers(["udp://tracker2.example.com:1337/announce"], torrentID: second.id) { ok in
                        otherBox.value = ok
                        otherBox.isDone = true
                    }
                }
                try waitUntil("esito setTrackers sul torrent non selezionato") { onMain { otherBox.isDone } }
                try TestRunner.assertTrue(onMain { otherBox.value } ?? false)

                // A rejected list must answer, not hang the sheet.
                onMain { engine.dismissToast() }
                let invalidBox = onMain { ActionBox<Bool>() }
                onMain {
                    engine.setTrackers(["questa-non-e-un-url"], torrentID: first.id) { ok in
                        invalidBox.value = ok
                        invalidBox.isDone = true
                    }
                }
                try waitUntil("esito setTrackers con lista non valida") { onMain { invalidBox.isDone } }
                try TestRunner.assertFalse(onMain { invalidBox.value } ?? true, "Un URL non valido deve fallire")
                try TestRunner.assertNotNil(onMain { engine.toast }, "Il rifiuto deve essere mostrato all'utente")

                // Magnet URI: a link for a real torrent, a failure for an unknown id.
                let uriBox = onMain { ActionBox<String>() }
                onMain {
                    _ = engine.fetchMagnetURI(torrentID: first.id) { value in
                        uriBox.value = value
                        uriBox.isDone = true
                    } onFailure: { _ in
                        uriBox.isDone = true
                    }
                }
                try waitUntil("magnet URI del torrent") { onMain { uriBox.isDone } }
                try TestRunner.assertTrue(
                    (onMain { uriBox.value } ?? "").hasPrefix("magnet:"),
                    "Il magnet URI deve iniziare con magnet:"
                )

                let ghost = Torrent.test(id: "0000000000000000000000000000000000000000", name: "ghost")
                let ghostBox = onMain { ActionBox<String>() }
                onMain {
                    _ = engine.fetchMagnetURI(torrentID: ghost.id) { value in
                        ghostBox.value = value
                        ghostBox.isDone = true
                    } onFailure: { _ in
                        ghostBox.isDone = true
                    }
                }
                try waitUntil("magnet URI di un torrent assente") { onMain { ghostBox.isDone } }
                try TestRunner.assertNil(onMain { ghostBox.value })

                // Copy to the pasteboard, then the refused variant.
                onMain { engine.dismissToast() }
                onMain { engine.copyMagnet(for: first) }
                try waitUntil("toast di copia del link magnet") { onMain { engine.toast != nil } }
                let copied = NSPasteboard.general.string(forType: .string) ?? ""
                try TestRunner.assertTrue(
                    copied.hasPrefix("magnet:"),
                    "Il link copiato deve trovarsi negli appunti"
                )

                onMain { engine.dismissToast() }
                onMain { engine.copyMagnet(for: ghost) }
                try waitUntil("errore di copia per un torrent assente") { onMain { engine.toast != nil } }
            }

            TestRunner.run("Engine: URL esterni, DHT e spostamento storage") {
                let workspace = try IntegrationWorkspace()
                let engine = try makeEngine(in: workspace, name: "external")
                defer { shutdown(engine) }

                let downloadPath = engineDownloadPath(workspace, "external")

                // An empty list is a no-op, not a crash.
                onMain { engine.openExternalURLs([]) }
                try TestRunner.assertEqual(onMain { engine.torrents.count }, 0)

                let magnet = "magnet:?xt=urn:btih:cccccccccccccccccccccccccccccccccccccccc"
                onMain { engine.openExternalURLs([URL(string: magnet)!]) }
                try waitFor(engine) { engine.torrents.count == 1 }

                onMain { engine.openExternalURLs([IntegrationFixture.v1.torrentURL]) }
                try waitFor(engine) { engine.torrents.count == 2 }

                // URLs opened while the session is restarting are queued instead of
                // being dropped, then imported by the drain that follows the restart.
                onMain { engine.isRestartingSession = true }
                onMain { engine.openExternalURLs([IntegrationFixture.v2.torrentURL]) }
                try TestRunner.assertEqual(onMain { engine.pendingOpenURLs.count }, 1)
                onMain { engine.isRestartingSession = false }
                onMain { engine.drainPendingOpenURLs() }
                try waitFor(engine) { engine.torrents.count == 3 }
                try TestRunner.assertEqual(onMain { engine.pendingOpenURLs.count }, 0)

                // A torrent that is already in the session is reported, not added twice.
                onMain { engine.dismissToast() }
                let duplicateBox = onMain { ActionBox<String>() }
                _ = onMain {
                    engine.addTorrentFile(
                        IntegrationFixture.v1.torrentURL,
                        destination: downloadPath,
                        startPaused: true,
                        sequential: false
                    ) { failure in
                        duplicateBox.value = failure
                        duplicateBox.isDone = true
                    }
                }
                try waitUntil("esito del doppio inserimento") { onMain { duplicateBox.isDone } }
                try TestRunner.assertNotNil(onMain { duplicateBox.value }, "Un duplicato deve riportare un errore")
                try TestRunner.assertEqual(onMain { engine.torrents.count }, 3, "Il duplicato non crea una riga")

                // DHT popover actions.
                onMain { engine.dismissToast() }
                onMain { engine.dhtAnnounceNow() }
                try waitUntil("toast di annuncio DHT") { onMain { engine.toast != nil } }
                // The test session runs without DHT: nothing was announced.
                try TestRunner.assertEqual(
                    onMain { engine.toast?.text },
                    Optional(L("Nessun annuncio DHT: il DHT è spento o bloccato, oppure nessun torrent è attivo"))
                )
                onMain { engine.dismissToast() }
                onMain { engine.dhtRebootstrap() }
                try waitUntil("toast di ricollegamento DHT") { onMain { engine.toast != nil } }
                try TestRunner.assertEqual(
                    onMain { engine.toast?.text },
                    Optional(L("DHT non disponibile: è spento o bloccato dalla configurazione di rete"))
                )

                onMain { engine.setDHTEnabled(false) }
                try TestRunner.assertFalse(
                    Preferences.userDefaults.bool(forKey: PrefKey.dhtEnabled),
                    "Il popover scrive la stessa preferenza delle impostazioni"
                )
                onMain { engine.setDHTEnabled(true) }
                try TestRunner.assertTrue(Preferences.userDefaults.bool(forKey: PrefKey.dhtEnabled))

                guard let torrent = onMain({ engine.torrents.first }) else {
                    try TestRunner.assertTrue(false, "Il torrent di partenza deve esistere")
                    return
                }

                // Moving to the folder the torrent already uses is a silent no-op.
                onMain { engine.dismissToast() }
                let sameBox = onMain { ActionBox<String>() }
                onMain {
                    engine.moveStorage(torrent, to: Preferences.resolvedDownloadPath(torrent.savePath)) { failure in
                        sameBox.value = failure
                        sameBox.isDone = true
                    }
                }
                try waitUntil("esito dello spostamento sulla stessa cartella") { onMain { sameBox.isDone } }
                try TestRunner.assertNil(onMain { sameBox.value })
                try TestRunner.assertNil(onMain { engine.toast }, "Uno spostamento identico non deve avvisare")

                // A regular file as destination means "its folder": the bridge
                // normalization does that on purpose, so this is a success.
                let fileDestination = workspace.root.appendingPathComponent("picked.torrent")
                try Data("x".utf8).write(to: fileDestination)
                let fileBox = onMain { ActionBox<String>() }
                onMain {
                    engine.moveStorage(torrent, to: fileDestination.path) { failure in
                        fileBox.value = failure
                        fileBox.isDone = true
                    }
                }
                try waitUntil("esito dello spostamento verso un file") { onMain { fileBox.isDone } }
                try TestRunner.assertNil(
                    onMain { fileBox.value },
                    "Un file come destinazione vale la sua cartella"
                )

                // A destination that cannot even be created is rejected before the
                // bridge is asked to move anything.
                let readOnly = try workspace.directory("readonly")
                try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: readOnly.path)
                defer {
                    try? FileManager.default.setAttributes(
                        [.posixPermissions: 0o700],
                        ofItemAtPath: readOnly.path
                    )
                }
                let invalidBox = onMain { ActionBox<String>() }
                onMain {
                    engine.moveStorage(torrent, to: readOnly.appendingPathComponent("sub").path) { failure in
                        invalidBox.value = failure
                        invalidBox.isDone = true
                    }
                }
                try waitUntil("esito dello spostamento verso una cartella non creabile") {
                    onMain { invalidBox.isDone }
                }
                try TestRunner.assertNotNil(
                    onMain { invalidBox.value },
                    "Una destinazione non creabile deve essere un errore"
                )

                // An unknown torrent is a bridge failure, not a silent success.
                let ghost = Torrent.test(id: "0000000000000000000000000000000000000000", name: "ghost")
                let target = try workspace.directory("moved-target")
                let ghostBox = onMain { ActionBox<String>() }
                onMain {
                    engine.moveStorage(ghost, to: target.path) { failure in
                        ghostBox.value = failure
                        ghostBox.isDone = true
                    }
                }
                try waitUntil("esito dello spostamento di un torrent assente") { onMain { ghostBox.isDone } }
                try TestRunner.assertNotNil(onMain { ghostBox.value })

                // Once the engine is shutting down, an add answers synchronously
                // instead of leaving the sheet waiting for a callback that never comes.
                shutdown(engine)
                let lateBox = onMain { ActionBox<String>() }
                let late = onMain {
                    engine.addTorrentFile(
                        IntegrationFixture.v1.torrentURL,
                        destination: downloadPath,
                        startPaused: true,
                        sequential: false
                    ) { failure in
                        lateBox.value = failure
                        lateBox.isDone = true
                    }
                }
                try TestRunner.assertNotNil(late, "A motore spento l'aggiunta deve fallire subito")
                try waitUntil("completion della richiesta a motore spento") { onMain { lateBox.isDone } }
                try TestRunner.assertNotNil(onMain { lateBox.value })
                try TestRunner.assertNotNil(
                    onMain {
                        engine.addMagnet(
                            magnet,
                            destination: downloadPath,
                            startPaused: true,
                            sequential: false
                        )
                    },
                    "Anche il magnet deve fallire subito a motore spento"
                )
            }

            TestRunner.run("Engine: due magnet incollati insieme non si mescolano") {
                let workspace = try IntegrationWorkspace()
                let engine = try makeEngine(in: workspace, name: "two-magnets")
                defer { shutdown(engine) }
                let path = workspace.root.appendingPathComponent("two-magnets-download").path
                let first = "magnet:?xt=urn:btih:1111111111111111111111111111111111111111&tr=http://127.0.0.1:1/a"
                let second = "magnet:?xt=urn:btih:2222222222222222222222222222222222222222&tr=http://127.0.0.1:1/b"

                try TestRunner.assertNotNil(
                    onMain {
                        engine.addMagnet(
                            "\(first)\n\(second)", destination: path, startPaused: true, sequential: false)
                    },
                    "L'aggiunta di un solo magnet deve rifiutarne due")

                let box = onMain { ActionBox<[String]>() }
                onMain {
                    engine.addMagnets("\(first) \(second)", destination: path, startPaused: true, sequential: false) {
                        failure, failed in
                        box.value = [failure ?? ""] + failed
                        box.isDone = true
                    }
                }
                try waitUntil("aggiunta di due magnet") { onMain { box.isDone } }
                try TestRunner.assertEqual(onMain { box.value }, [""])
                try waitFor(engine) { engine.torrents.count == 2 }

                // Adding them again fails for both and hands them back.
                let again = onMain { ActionBox<[String]>() }
                onMain {
                    engine.addMagnets("\(first)\n\(second)", destination: path, startPaused: true, sequential: false) {
                        _, failed in
                        again.value = failed
                        again.isDone = true
                    }
                }
                try waitUntil("rifiuto dei duplicati") { onMain { again.isDone } }
                try TestRunner.assertEqual(onMain { again.value }, [first, second])
            }

            TestRunner.run("Engine: ordine della coda, spostamento e riavvio") {
                let order = ["a", "b", "c", "d"]
                try TestRunner.assertEqual(QueueOrder.moved(order, selected: ["c"], .up), ["a", "c", "b", "d"])
                try TestRunner.assertEqual(QueueOrder.moved(order, selected: ["a", "b"], .up), order)
                try TestRunner.assertEqual(QueueOrder.moved(order, selected: ["a", "c"], .down), ["b", "a", "d", "c"])
                try TestRunner.assertEqual(QueueOrder.moved(order, selected: ["b", "d"], .top), ["b", "d", "a", "c"])
                try TestRunner.assertEqual(QueueOrder.moved(order, selected: ["a"], .bottom), ["b", "c", "d", "a"])
                try TestRunner.assertEqual(
                    QueueOrder.merged(current: ["a", "c"], saved: ["a", "b", "c"], away: ["b"]), ["a", "b", "c"])

                Preferences.userDefaults.removeObject(forKey: PrefKey.queueOrder)
                defer { Preferences.userDefaults.removeObject(forKey: PrefKey.queueOrder) }
                let workspace = try IntegrationWorkspace()
                // Added against the order of their resume file names.
                let ids = ["3", "1", "2"].map { String(repeating: $0, count: 40) }
                let (engine, configuration) = try makeEngineWithConfiguration(in: workspace, name: "queue")
                let path = workspace.root.appendingPathComponent("queue-download").path
                for id in ids {
                    let box = onMain { ActionBox<Void>() }
                    onMain {
                        _ = engine.addMagnet(
                            "magnet:?xt=urn:btih:\(id)", destination: path, startPaused: true, sequential: false
                        ) { _ in box.isDone = true }
                    }
                    try waitUntil("aggiunta in coda") { onMain { box.isDone } }
                }
                try waitFor(engine) { QueueOrder.current(engine.torrents) == ids }
                let wanted = [ids[2], ids[0], ids[1]]
                onMain {
                    engine.moveInQueue(engine.torrents.filter { $0.id == ids[2] }, .top)
                }
                try waitFor(engine) {
                    QueueOrder.current(engine.torrents) == wanted && Preferences.queueOrder() == wanted
                }
                shutdown(engine)

                let restarted = onMain { TorrentEngine(configuration: configuration) }
                defer { shutdown(restarted) }
                try waitFor(restarted) { QueueOrder.current(restarted.torrents) == wanted }
                try TestRunner.assertEqual(Preferences.queueOrder(), wanted)
            }

            TestRunner.run("Engine: spostamento a download finito") {
                let defaults = Preferences.userDefaults
                defer {
                    defaults.removeObject(forKey: PrefKey.moveCompletedEnabled)
                    defaults.removeObject(forKey: PrefKey.moveCompletedPath)
                }
                try TestRunner.assertTrue(TorrentEngine.movesWhenComplete(savePath: "/a/b/", downloadFolder: "/a/b"))
                try TestRunner.assertFalse(TorrentEngine.movesWhenComplete(savePath: "/a/c", downloadFolder: "/a/b"))

                let workspace = try IntegrationWorkspace()
                let engine = try makeEngine(in: workspace, name: "completed")
                defer { shutdown(engine) }
                let downloadPath = workspace.root.appendingPathComponent("completed-download").path
                let id = String(repeating: "7", count: 40)
                let added = onMain { ActionBox<Void>() }
                onMain {
                    _ = engine.addMagnet(
                        "magnet:?xt=urn:btih:\(id)", destination: downloadPath, startPaused: true, sequential: false
                    ) { _ in added.isDone = true }
                }
                try waitUntil("aggiunta") { onMain { added.isDone } }
                try waitFor(engine) { engine.torrents.count == 1 }
                let savePath = onMain { engine.torrents[0].savePath }

                func complete() {
                    for finished in [false, true] {
                        let torrent = Torrent.test(
                            id: id, name: "completato", stateCode: finished ? 5 : 3, downloaded: 1,
                            finished: finished, savePath: savePath)
                        onMain { engine.applySnapshotForTesting(VertexSnapshot.test(torrents: [torrent])) }
                    }
                }

                // A missing folder is reported, never created.
                let missing = workspace.root.appendingPathComponent("disco-assente/film").path
                defaults.set(true, forKey: PrefKey.moveCompletedEnabled)
                defaults.set(missing, forKey: PrefKey.moveCompletedPath)
                complete()
                try waitUntil("avviso di cartella assente") { onMain { engine.toast?.kind == .error } }
                try TestRunner.assertFalse(FileManager.default.fileExists(atPath: missing))

                let destination = try workspace.directory("completed-destination")
                defaults.set(destination.path, forKey: PrefKey.moveCompletedPath)
                complete()
                try waitFor(engine) {
                    engine.torrents.first.map {
                        URL(fileURLWithPath: $0.savePath).lastPathComponent == "completed-destination"
                    } == true
                }
            }

            TestRunner.run("Engine: import da Watch Folder e disposizioni della sorgente") {
                let workspace = try IntegrationWorkspace()
                let engine = try makeEngine(in: workspace, name: "watch")
                defer { shutdown(engine) }

                // A file that is not a torrent keeps the source untouched.
                let notATorrent = workspace.root.appendingPathComponent("note.txt")
                try Data("ciao".utf8).write(to: notATorrent)
                let rejectedBox = onMain { ActionBox<WatchImportDisposition>() }
                onMain {
                    engine.importWatchedTorrentFile(notATorrent, contents: Data("ciao".utf8)) { disposition in
                        rejectedBox.value = disposition
                        rejectedBox.isDone = true
                    }
                }
                try waitUntil("disposizione del file non torrent") { onMain { rejectedBox.isDone } }
                try TestRunner.assertEqual(
                    onMain { rejectedBox.value },
                    .keepSourceAndIgnoreUntilModified,
                    "Un file che non è un torrent non va toccato"
                )

                // A good import is trashed; so is a duplicate, with an informational toast.
                let importedBox = onMain { ActionBox<WatchImportDisposition>() }
                try onMain {
                    engine.importWatchedTorrentFile(
                        IntegrationFixture.v1.torrentURL,
                        contents: try Data(contentsOf: IntegrationFixture.v1.torrentURL)
                    ) { disposition in
                        importedBox.value = disposition
                        importedBox.isDone = true
                    }
                }
                try waitUntil("disposizione dell'import riuscito") { onMain { importedBox.isDone } }
                try TestRunner.assertEqual(onMain { importedBox.value }, .trashSource)
                try waitFor(engine) { engine.torrents.count == 1 }

                onMain { engine.dismissToast() }
                let duplicateBox = onMain { ActionBox<WatchImportDisposition>() }
                try onMain {
                    engine.importWatchedTorrentFile(
                        IntegrationFixture.v1.torrentURL,
                        contents: try Data(contentsOf: IntegrationFixture.v1.torrentURL)
                    ) { disposition in
                        duplicateBox.value = disposition
                        duplicateBox.isDone = true
                    }
                }
                try waitUntil("disposizione del duplicato") { onMain { duplicateBox.isDone } }
                try TestRunner.assertEqual(
                    onMain { duplicateBox.value },
                    .trashSource,
                    "Un duplicato non va reimportato all'infinito: la sorgente si scarta"
                )
                try TestRunner.assertNotNil(onMain { engine.toast }, "Il duplicato viene spiegato all'utente")
                try TestRunner.assertEqual(onMain { engine.torrents.count }, 1)
                try TestRunner.assertTrue(
                    FileManager.default.fileExists(atPath: IntegrationFixture.v1.torrentURL.path),
                    "Il test non deve spostare i fixture di progetto"
                )
            }

            TestRunner.run("Engine: stati limite e comandi a motore fermo") {
                let workspace = try IntegrationWorkspace()
                let engine = try makeEngine(in: workspace, name: "edge")
                defer { shutdown(engine) }

                // A library with no torrents: both "all" commands are silent no-ops.
                onMain { engine.pauseAll() }
                onMain { engine.resumeAll() }
                try TestRunner.assertEqual(onMain { engine.torrents.count }, 0)

                let downloadPath = engineDownloadPath(workspace, "edge")
                try TestRunner.assertNil(
                    onMain {
                        engine.addTorrentFile(
                            IntegrationFixture.v1.torrentURL,
                            destination: downloadPath,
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

                // force_start starts a paused torrent regardless of the queue limit.
                onMain { engine.forceStart(torrent) }
                try waitFor(engine) { engine.torrents.first?.paused == false }

                // A queued torrent is paused by the auto-manager, so the toggle asks
                // the engine to dequeue it; an unknown id answers with an error.
                let queued = Torrent.test(
                    id: "0000000000000000000000000000000000000001",
                    name: "in coda",
                    paused: true,
                    autoManaged: true
                )
                onMain { engine.dismissToast() }
                onMain { engine.togglePause(queued) }
                try waitUntil("errore di dequeue su un torrent assente") { onMain { engine.toast != nil } }

                // Reduced-speed mode reports its new state when asked to.
                onMain { engine.dismissToast() }
                onMain { engine.setAltSpeedEnabled(true, showFeedback: true) }
                try TestRunner.assertNotNil(onMain { engine.toast }, "La modalità ridotta avvisa l'utente")
                try TestRunner.assertTrue(Preferences.userDefaults.bool(forKey: PrefKey.altSpeedEnabled))
                onMain { engine.setAltSpeedEnabled(false, showFeedback: true) }
                try TestRunner.assertFalse(Preferences.userDefaults.bool(forKey: PrefKey.altSpeedEnabled))
                try waitFor(engine) { !engine.isApplyingSettings }

                // A Watch Folder import that arrives while the session restarts is
                // deferred, so the file is imported later instead of being lost.
                onMain { engine.isRestartingSession = true }
                let deferredBox = onMain { ActionBox<WatchImportDisposition>() }
                try onMain {
                    engine.importWatchedTorrentFile(
                        IntegrationFixture.v2.torrentURL,
                        contents: try Data(contentsOf: IntegrationFixture.v2.torrentURL)
                    ) { disposition in
                        deferredBox.value = disposition
                        deferredBox.isDone = true
                    }
                }
                try waitUntil("disposizione differita dell'import") { onMain { deferredBox.isDone } }
                try TestRunner.assertEqual(onMain { deferredBox.value }, .deferUntilReady)
                onMain { engine.isRestartingSession = false }

                // From here the engine is down: every command must answer instead of
                // leaving the caller (or the sheet) waiting for an outcome.
                shutdown(engine)
                let pair = [torrent, queued]

                onMain { engine.dismissToast() }
                onMain { engine.remove(pair, deleteFiles: false) }
                try TestRunner.assertNotNil(onMain { engine.toast }, "Rimozione multipla a motore fermo")
                onMain { engine.pause(pair) }
                try TestRunner.assertNotNil(onMain { engine.toast }, "Pausa multipla a motore fermo")
                onMain { engine.resume(pair) }
                try TestRunner.assertNotNil(onMain { engine.toast }, "Ripresa multipla a motore fermo")
                onMain { engine.togglePause(pair) }
                try TestRunner.assertNotNil(onMain { engine.toast }, "Interruttore multiplo a motore fermo")
                onMain { engine.reannounce(pair) }
                try TestRunner.assertNotNil(onMain { engine.toast }, "Annuncio multiplo a motore fermo")
                onMain { engine.dhtAnnounceNow() }
                try TestRunner.assertNotNil(onMain { engine.toast }, "Annuncio DHT a motore fermo")
                onMain { engine.dhtRebootstrap() }
                try TestRunner.assertNotNil(onMain { engine.toast }, "Ricollegamento DHT a motore fermo")

                // A cap the engine never accepted must not stay persisted.
                let refusedLimit = Preferences.TorrentLimit(downloadKB: 32, uploadKB: 0)
                onMain { engine.setTorrentLimits(refusedLimit, torrentID: torrent.id) }
                try TestRunner.assertNil(
                    Preferences.torrentLimits()[torrent.id],
                    "Senza motore il limite non va salvato"
                )

                // The callbacks that close a sheet or a popover must still fire.
                let trackerBox = onMain { ActionBox<Bool>() }
                onMain {
                    engine.setTrackers(["udp://x.example.com:1/announce"], torrentID: torrent.id) { ok in
                        trackerBox.value = ok
                        trackerBox.isDone = true
                    }
                }
                try waitUntil("esito setTrackers a motore fermo") { onMain { trackerBox.isDone } }
                try TestRunner.assertFalse(onMain { trackerBox.value } ?? true)

                let magnetQueued = onMain {
                    engine.fetchMagnetURI(torrentID: torrent.id, onSuccess: { _ in }, onFailure: { _ in })
                }
                try TestRunner.assertFalse(magnetQueued, "A motore fermo il link magnet non si accoda")

                onMain { engine.dismissToast() }
                onMain { engine.copyMagnet(for: torrent) }
                try TestRunner.assertNotNil(onMain { engine.toast }, "Copia a motore fermo")

                let moveBox = onMain { ActionBox<String>() }
                onMain {
                    engine.moveStorage(torrent, to: downloadPath) { failure in
                        moveBox.value = failure
                        moveBox.isDone = true
                    }
                }
                try waitUntil("esito moveStorage a motore fermo") { onMain { moveBox.isDone } }
                try TestRunner.assertNotNil(onMain { moveBox.value })
            }

            TestRunner.run("Engine: avvio fallito e percorso di retry") {
                let workspace = try IntegrationWorkspace()
                let resume = try workspace.directory("broken-resume")
                // A regular file where the download folder belongs: creating the
                // session must fail the way a full or unwritable disk does.
                let blocker = workspace.root.appendingPathComponent("non-una-cartella")
                try Data("x".utf8).write(to: blocker)
                let configuration = SessionConfiguration(
                    downloadPath: blocker.path,
                    resumePath: resume.path,
                    port: Int32(try TestsSupport.freeTCPPort())
                )
                let engine = onMain { TorrentEngine(configuration: configuration) }
                defer { shutdown(engine) }

                try onMain {
                    try TestRunner.assertFalse(engine.isReady, "Senza sessione l'engine non è pronto")
                    try TestRunner.assertFalse(engine.isEngineReady)
                    try TestRunner.assertNil(engine.engineStartupError, "Nessun errore finché non si riprova")
                    try TestRunner.assertFalse(engine.hasSession)
                }

                // The retry button runs the real `startSession`/`finishStartup` path:
                // the failure has to reach the user instead of leaving a blank window.
                onMain { engine.retryStartup() }
                try waitUntil("esito del tentativo di avvio") {
                    onMain { !engine.isStarting && engine.engineStartupError != nil }
                }
                try onMain {
                    let message = engine.engineStartupError ?? ""
                    try TestRunner.assertTrue(
                        message.contains("Vertex"),
                        "Il messaggio deve dire cosa fare all'utente: \(message)"
                    )
                    try TestRunner.assertFalse(engine.isEngineReady)
                    try TestRunner.assertFalse(engine.hasSession)
                }

                // A second attempt is allowed (the failure is not sticky) and the
                // engine still answers commands instead of trapping.
                onMain { engine.retryStartup() }
                try waitUntil("secondo tentativo di avvio") { onMain { !engine.isStarting } }
                try TestRunner.assertNotNil(onMain { engine.engineStartupError })
                try onMain {
                    let accepted = engine.addTorrentFile(
                        IntegrationFixture.v1.torrentURL,
                        destination: nil,
                        startPaused: true,
                        sequential: false
                    )
                    try TestRunner.assertNotNil(accepted, "Senza motore l'aggiunta deve fallire subito")
                }
            }

            TestRunner.run("Engine: accessori di stato, chiusura idempotente e riavvio PEX con selezione") {
                let workspace = try IntegrationWorkspace()
                let (engine, configuration) = try makeEngineWithConfiguration(in: workspace, name: "lifecycle")
                defer { shutdown(engine) }

                try onMain {
                    try TestRunner.assertTrue(engine.isEngineReady)
                    try TestRunner.assertNil(engine.engineStartupError)
                    try TestRunner.assertNil(engine.torrent(withID: "assente"), "Un id sconosciuto non ha torrent")
                }

                // A retry while a session is alive must do nothing at all.
                onMain { engine.retryStartup() }
                try TestRunner.assertTrue(onMain { engine.isReady }, "Un retry a motore sano non lo spegne")

                // The two injected defaults: both degrade to a no-op in a process
                // without an application object, and never crash the poll.
                onMain { engine.completionAttention() }
                Preferences.userDefaults.set(true, forKey: PrefKey.notificationsEnabled)
                onMain { engine.completionNotification(["torrent"]) }
                Preferences.userDefaults.set(false, forKey: PrefKey.notificationsEnabled)

                // With no known configuration the fallback destination is the one
                // the user set in the preferences.
                try onMain {
                    engine.configurationOverride = nil
                    engine.lastAppliedConfiguration = nil
                    try TestRunner.assertEqual(engine.defaultDestinationFallback, Preferences.rawDownloadPath)
                    engine.configurationOverride = configuration
                }

                let fixture = IntegrationFixture.v1
                try TestRunner.assertNil(
                    onMain {
                        engine.addTorrentFile(
                            fixture.torrentURL,
                            destination: configuration.downloadPath,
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
                try waitUntil("dettaglio prima del riavvio PEX") { onMain { engine.detail != nil } }

                // PEX lives in a session plugin: flipping it recreates the session and
                // the inspector must keep showing the same torrent afterwards.
                var flipped = configuration
                flipped.pex = !configuration.pex
                onMain { engine.restartSessionForPeerExchange(configuration: flipped, oldPex: configuration.pex) }
                try waitUntil("riavvio della sessione per PEX con una selezione") {
                    onMain { engine.isReady && !engine.isRestartingSession }
                }
                try TestRunner.assertEqual(
                    onMain { engine.selectedID },
                    Optional(torrent.id),
                    "La selezione sopravvive al riavvio"
                )
                try waitUntil("dettaglio ricaricato dopo il riavvio") { onMain { engine.detail != nil } }

                // Commands issued while the engine is shutting down are refused: a
                // restart must not resurrect a session nobody will poll.
                onMain { engine.shutdown() }
                onMain { engine.restartSessionForPeerExchange(configuration: flipped, oldPex: configuration.pex) }
                try TestRunner.assertFalse(
                    onMain { engine.isRestartingSession },
                    "Nessun riavvio durante lo spegnimento"
                )
            }
        }

        // MARK: - Helpers

        private static func trashDisposal() throws {
            let workspace = try IntegrationWorkspace()
            defer { workspace.cleanup() }
            let fm = FileManager.default
            let moved = LockedPaths()
            // Stands in for the Trash: the real one is never touched.
            let bin = try workspace.directory("bin")
            let trash: TorrentFileDisposal.Trash = { url in
                moved.append(url.lastPathComponent)
                try FileManager.default.moveItem(
                    at: url, to: bin.appendingPathComponent("\(UUID().uuidString)-\(url.lastPathComponent)"))
            }
            func make(_ root: URL, _ path: String) throws {
                let url = root.appendingPathComponent(path)
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data("x".utf8).write(to: url)
            }
            func dispose(_ root: URL, _ files: [String], parts: [String] = []) -> [URL] {
                TorrentFileDisposal.moveToTrash(
                    .init(savePath: root.path, files: files, partFiles: parts), trash: trash)
            }
            let files = ["Show/one.bin", "Show/sub/two.bin"]

            let clean = try workspace.directory("clean")
            try make(clean, "Show/one.bin")
            try make(clean, "Show/sub/two.bin")
            try make(clean, "Show/.DS_Store")
            try make(clean, ".abc.parts")
            try TestRunner.assertEqual(dispose(clean, files, parts: [".abc.parts"]), [])
            try TestRunner.assertEqual(moved.take(), ["Show", ".abc.parts"], "Cartella solo sua: intera")

            let mixed = try workspace.directory("mixed")
            try make(mixed, "Show/one.bin")
            try make(mixed, "Show/sub/two.bin")
            try make(mixed, "Show/notes.txt")
            try TestRunner.assertEqual(dispose(mixed, files), [])
            try TestRunner.assertEqual(moved.take(), ["one.bin", "two.bin"])
            try TestRunner.assertTrue(fm.fileExists(atPath: mixed.appendingPathComponent("Show/notes.txt").path))
            try TestRunner.assertFalse(
                fm.fileExists(atPath: mixed.appendingPathComponent("Show/sub").path), "Cartella vuota rimossa")

            let outside = try workspace.directory("outside")
            try make(outside, "two.bin")
            let linked = try workspace.directory("linked")
            try make(linked, "Show/one.bin")
            try fm.createSymbolicLink(
                at: linked.appendingPathComponent("Show/sub"), withDestinationURL: outside)
            try TestRunner.assertEqual(dispose(linked, files), [])
            try TestRunner.assertEqual(moved.take(), ["one.bin"])
            try TestRunner.assertTrue(
                fm.fileExists(atPath: outside.appendingPathComponent("two.bin").path),
                "Un file raggiunto da un symlink non si tocca")

            try TestRunner.assertEqual(dispose(clean, ["../outside/two.bin"]), [])
            try TestRunner.assertEqual(moved.take(), [], "Fuori dalla cartella di download")

            // A volume without a Trash: everything stays and is reported.
            let noTrash = try workspace.directory("no-trash")
            try make(noTrash, "single.bin")
            let left = TorrentFileDisposal.moveToTrash(
                .init(savePath: noTrash.path, files: ["single.bin"], partFiles: []),
                trash: { _ in throw CocoaError(.featureUnsupported) })
            try TestRunner.assertEqual(left.map(\.lastPathComponent), ["single.bin"])
            try TestRunner.assertTrue(fm.fileExists(atPath: noTrash.appendingPathComponent("single.bin").path))
        }

        private static func removeMovingFilesToTrash() throws {
            let fixture = IntegrationFixture.v1
            let workspace = try IntegrationWorkspace()
            defer { workspace.cleanup() }
            let download = try workspace.directory("trash-flow-download")
            try fixture.writeSource(in: download)
            let engine = try makeEngine(in: workspace, name: "trash-flow")
            defer { shutdown(engine) }
            let moved = LockedPaths()
            let bin = try workspace.directory("trash-flow-bin")
            onMain {
                engine.trashItem = { url in
                    moved.append(url.lastPathComponent)
                    try FileManager.default.moveItem(at: url, to: bin.appendingPathComponent(url.lastPathComponent))
                }
                _ = engine.addTorrentFile(
                    fixture.torrentURL, destination: download.path, startPaused: true, sequential: false)
            }
            try waitFor(engine) { !engine.torrents.isEmpty }

            // Renamed first: the Trash must follow the new paths.
            let outcome = onMain { ActionBox<String>() }
            onMain {
                engine.renameContent(engine.torrents[0], to: "..") { message in
                    outcome.value = message
                    outcome.isDone = true
                }
            }
            try waitUntil("rifiuto della rinomina") { onMain { outcome.isDone } }
            try TestRunner.assertEqual(onMain { outcome.value ?? "" }, L("Nome non valido."))
            onMain {
                engine.fetchIsSingleFile(torrentID: engine.torrents[0].id) { single in
                    outcome.value = single ? "file" : "cartella"
                }
            }
            try waitUntil("tipo di contenuto") { onMain { outcome.value == "cartella" } }
            onMain { engine.renameContent(engine.torrents[0], to: "Rinominata") { _ in } }
            try waitFor(engine) {
                engine.torrents.first?.name == "Rinominata" && engine.toast?.text == L("Rinominato")
            }

            onMain { engine.remove(engine.torrents, deleteFiles: true) }
            try waitFor(engine) {
                engine.torrents.isEmpty && engine.toast?.text == L("Torrent rimosso, file nel Cestino")
            }
            try TestRunner.assertEqual(moved.take(), ["Rinominata"])
            try TestRunner.assertFalse(
                FileManager.default.fileExists(atPath: download.appendingPathComponent("Rinominata").path))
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
            let box = onMain { ActionBox<Void>() }
            onMain { engine.shutdown { box.isDone = true } }
            let deadline = Date().addingTimeInterval(10)
            while !onMain({ box.isDone }) && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
        }
    }

    @MainActor
    private final class ActionBox<T> {
        var value: T?
        var isDone = false

        init(_ value: T? = nil) {
            self.value = value
        }
    }

    private final class LockedPaths: @unchecked Sendable {
        private let lock = NSLock()
        private var names: [String] = []

        func append(_ name: String) {
            lock.lock()
            defer { lock.unlock() }
            names.append(name)
        }

        func take() -> [String] {
            lock.lock()
            defer { lock.unlock() }
            defer { names = [] }
            return names
        }
    }
#endif
