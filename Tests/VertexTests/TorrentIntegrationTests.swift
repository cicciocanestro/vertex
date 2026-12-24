import CTorrent
import Foundation
import VertexKit

enum TorrentIntegrationTests {
    static func runAll() {
        print("\n\u{001B}[1m[Suite: TorrentIntegrationTests]\u{001B}[0m")

        TestRunner.run("Loopback seed/download: torrent v1") {
            try transfer(.v1)
        }

        TestRunner.run("Loopback seed/download: torrent v2") {
            try transfer(.v2)
        }

        TestRunner.run("Pausa e ripresa tramite vt_control") {
            try pauseAndResume()
        }

        TestRunner.run("Verifica file: trova i dati alterati e rispetta la pausa") {
            try recheckFiles()
        }

        TestRunner.run("Resume: ricaricamento dopo riavvio della sessione") {
            try resumeAfterRestart()
        }

        TestRunner.run("Resume: cambio PEX con sessione ricreata") {
            try resumeAfterPexChange()
        }

        TestRunner.run("Priorità file: esclusione del secondo file") {
            try filePriority()
        }

        TestRunner.run("Aggiunta con scelta dei file: anteprima e file esclusi") {
            try addWithSelectedFiles()
        }

        TestRunner.run("Rimozione: i file restano e libtorrent conferma di averli chiusi") {
            try removeAndDeleteFiles()
        }

        TestRunner.run("Due torrent contemporanei in un solo swarm locale") {
            try multipleTorrents()
        }

        TestRunner.run("Coda: limite dei torrent attivi, dequeue e ripresa") {
            try activeLimitQueue()
        }

        TestRunner.run("Errore disco: sparisce quando libtorrent riprende da solo") {
            try diskErrorRecovery()
        }

        TestRunner.run("Tracker: sostituzione della lista tramite vt_set_trackers") {
            try trackerEditing()
        }

        TestRunner.run("Spostamento storage: vt_move_storage su nuova cartella") {
            try moveStoragePath()
        }

        TestRunner.run("Fallimenti: torrent, peer e percorso non scrivibile") {
            try failurePaths()
        }

        TestRunner.run("Binding live: kill-switch su caduta tunnel e ripresa download") {
            try networkSwitchDuringDownload()
        }

        TestRunner.run("SOCKS5 Proxy live: routing fail-closed con proxy non raggiungibile") {
            try proxyFailClosed()
        }

        TestRunner.run("SOCKS5: attivazione del proxy e peer già connessi") {
            try proxyDropsExistingPeers()
        }
    }

    private static func waitForFilesWritten(
        _ fixture: IntegrationFixture,
        in directory: URL,
        paths: [String]? = nil
    ) throws {
        let targetPaths = paths ?? fixture.files.map(\.path)
        try TestsSupport.waitFor("file scritti su disco", timeout: 15) {
            targetPaths.allSatisfy {
                fixture.isFullyWritten(in: directory, path: $0)
            }
        }
    }

    private static func transfer(_ fixture: IntegrationFixture) throws {
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }

        let leech = try IntegrationSwarm.makeLeech(
            fixture,
            workspace: workspace,
            seedPort: seed.port
        )
        defer { leech.session.close() }

        try IntegrationSwarm.waitForCompletion(leech.session, name: fixture.rootName)

        // `finished` only means the blocks were received: the disk thread may
        // still be flushing the last piece, so poll until the files match.
        try TestsSupport.waitFor("file scritti su disco", timeout: 15) {
            fixture.files.allSatisfy {
                fixture.isFullyWritten(in: leech.session.downloadDirectory, path: $0.path)
            }
        }

        for file in fixture.files {
            try fixture.assertDownloaded(in: leech.session.downloadDirectory, path: file.path)
        }

        // The v2 fixture also exercises the detail JSON path for a v2-only
        // torrent, including the tracker-stats selection in the bridge.
        let detail = try leech.session.detail(torrentID: leech.torrentID)
        try TestRunner.assertEqual(detail.metadata, true)
        try TestRunner.assertEqual(detail.files.count, 2)
        try TestRunner.assertTrue(detail.trackers.isEmpty, "I fixture non hanno tracker")
    }

    private static func pauseAndResume() throws {
        let fixture = IntegrationFixture.v1
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }

        let leech = try IntegrationSwarm.makeLeech(
            fixture,
            workspace: workspace,
            seedPort: seed.port
        )
        defer { leech.session.close() }

        try leech.session.control(torrentID: leech.torrentID, action: "pause")
        try TestsSupport.waitFor("pausa del torrent") {
            try leech.session.snapshot().torrents.first?.paused == true
        }

        try leech.session.control(torrentID: leech.torrentID, action: "resume")
        try TestsSupport.waitFor("ripresa del torrent") {
            try leech.session.snapshot().torrents.first?.paused == false
        }

        // The transfer itself is covered by the v1/v2 tests. Do not make this
        // state-transition test depend on a peer reconnection after resume.
        let resumed = try leech.session.snapshot()
        try TestRunner.assertEqual(
            resumed.torrents.first?.paused,
            false,
            "Il torrent deve risultare in ripresa"
        )
    }

    private static func recheckFiles() throws {
        let fixture = IntegrationFixture.v1
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }
        let download = try workspace.directory("recheck-download")
        try fixture.writeSource(in: download)

        let session = try BridgeSession(
            downloadDirectory: download,
            resumeDirectory: try workspace.directory("recheck-resume"),
            port: try TestsSupport.freeTCPPort()
        )
        defer { session.close() }
        try session.addTorrentFile(fixture.torrentURL.path, savePath: download.path, paused: true)
        let added = try session.waitForTorrent(fixture.rootName)

        func current() throws -> Torrent? {
            try session.snapshot().torrents.first
        }
        func recheckAndWait(_ label: String, _ condition: @escaping (Torrent) -> Bool) throws {
            try session.control(torrentID: added.id, action: "recheck")
            try TestsSupport.waitFor(label, timeout: 20) {
                try current().map(condition) ?? false
            }
        }

        // Paused from the start: the check runs and leaves it paused.
        try recheckAndWait("dati completi in pausa") { $0.finished && $0.paused && !$0.autoManaged }

        let file = fixture.downloadedURL(in: download, path: "data.bin")
        try Data(repeating: 0xFF, count: 32_768).write(to: file)
        try recheckAndWait("dati alterati rilevati") { !$0.finished && $0.paused && !$0.autoManaged }

        // A running torrent is checked too, and keeps running afterwards.
        try fixture.bytes(for: "data.bin").write(to: file)
        try session.control(torrentID: added.id, action: "resume")
        try TestsSupport.waitFor("ripresa") { try current()?.paused == false }
        try recheckAndWait("dati ripristinati") { $0.finished && !$0.paused }

        // A magnet has no files to check until its metadata arrives.
        let magnetID = String(repeating: "e", count: 40)
        let result = "magnet:?xt=urn:btih:\(magnetID)".withCString { uri in
            download.path.withCString { vt_add_magnet(session.pointer, uri, $0, 0, 0) }
        }
        try TestRunner.assertEqual(result, 0)
        try TestRunner.assertEqual(
            magnetID.withCString { vt_control(session.pointer, $0, "recheck") }, -1)
        try TestRunner.assertEqual(vt_last_error_code(session.pointer), Int32(VT_ERR_METADATA_UNAVAILABLE))
    }

    private static func resumeAfterRestart() throws {
        let fixture = IntegrationFixture.v1
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }

        let leech = try IntegrationSwarm.makeLeech(
            fixture,
            workspace: workspace,
            seedPort: seed.port
        )
        defer { leech.session.close() }

        try IntegrationSwarm.waitForCompletion(leech.session, name: fixture.rootName)
        try waitForFilesWritten(fixture, in: leech.session.downloadDirectory)
        try fixture.assertDownloaded(in: leech.session.downloadDirectory, path: "data.bin")

        let downloadDirectory = leech.session.downloadDirectory
        let resumeDirectory = leech.session.resumeDirectory
        let torrentID = leech.torrentID
        let resumeFile = resumeDirectory.appendingPathComponent("\(torrentID).resume")
        leech.session.close()

        try TestRunner.assertTrue(
            FileManager.default.fileExists(atPath: resumeFile.path),
            "Il resume data non è stato scritto in \(resumeFile.path)"
        )

        let restarted = try BridgeSession(
            downloadDirectory: downloadDirectory,
            resumeDirectory: resumeDirectory,
            port: try TestsSupport.freeTCPPort()
        )
        defer { restarted.close() }

        try TestsSupport.waitFor("ricaricamento del resume") {
            try restarted.snapshot().torrents.contains {
                $0.name == fixture.rootName && $0.hasMetadata
            }
        }

        let restored = try restarted.waitForTorrent(fixture.rootName)
        try TestRunner.assertTrue(restored.hasMetadata, "Il torrent ricaricato non ha metadati")
        try TestRunner.assertEqual(
            restored.savePath,
            downloadDirectory.path,
            "Il save_path non è stato preservato dal resume"
        )
        try fixture.assertDownloaded(in: downloadDirectory, path: "data.bin")
    }

    private static func resumeAfterPexChange() throws {
        let fixture = IntegrationFixture.v1
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }

        let leech = try IntegrationSwarm.makeLeech(
            fixture,
            workspace: workspace,
            seedPort: seed.port,
            enablePEX: true
        )
        defer { leech.session.close() }

        try IntegrationSwarm.waitForCompletion(leech.session, name: fixture.rootName)
        try waitForFilesWritten(fixture, in: leech.session.downloadDirectory)
        try fixture.assertDownloaded(in: leech.session.downloadDirectory, path: "data.bin")

        let downloadDirectory = leech.session.downloadDirectory
        let resumeDirectory = leech.session.resumeDirectory
        let torrentID = leech.torrentID
        let resumeFile = resumeDirectory.appendingPathComponent("\(torrentID).resume")
        leech.session.close()

        try TestRunner.assertTrue(
            FileManager.default.fileExists(atPath: resumeFile.path),
            "Il resume data non è stato scritto in \(resumeFile.path)"
        )

        // This is the same recreate-and-reload path used when the PEX toggle
        // changes, with the plugin disabled on the new session.
        let restarted = try BridgeSession(
            downloadDirectory: downloadDirectory,
            resumeDirectory: resumeDirectory,
            port: try TestsSupport.freeTCPPort(),
            enablePEX: false
        )
        defer { restarted.close() }

        try TestsSupport.waitFor("ricaricamento del resume dopo cambio PEX") {
            try restarted.snapshot().torrents.contains {
                $0.name == fixture.rootName && $0.hasMetadata
            }
        }

        let restored = try restarted.waitForTorrent(fixture.rootName)
        try TestRunner.assertEqual(
            restored.savePath,
            downloadDirectory.path,
            "Il save_path non è stato preservato dopo il cambio PEX"
        )
        try fixture.assertDownloaded(in: downloadDirectory, path: "data.bin")
    }

    private static func filePriority() throws {
        let fixture = IntegrationFixture.v1
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }

        let leech = try IntegrationSwarm.makeLeech(
            fixture,
            workspace: workspace,
            seedPort: seed.port,
            configureBeforeConnect: { session, torrentID in
                try session.setFilePriority(torrentID: torrentID, fileIndex: 1, priority: 0)
                try TestsSupport.waitFor("applicazione della priorità") {
                    let detail = try session.detail(torrentID: torrentID)
                    return detail.files.count == 2 && detail.files[1].priority == 0
                }
            }
        )
        defer { leech.session.close() }

        try IntegrationSwarm.waitForCompletion(leech.session, name: fixture.rootName)
        try waitForFilesWritten(fixture, in: leech.session.downloadDirectory, paths: ["data.bin"])
        try fixture.assertDownloaded(in: leech.session.downloadDirectory, path: "data.bin")

        // Con il secondo file escluso (16 KiB saltati), la dimensione 'wanted'
        // del torrent corrisponde solo al primo file (32_768 byte).
        let leechSnap = try leech.session.snapshot()
        let downloadedTorrent = try TestRunner.assertNotNil(
            leechSnap.torrents.first { $0.id == leech.torrentID },
            "Il torrent deve essere presente nello snapshot"
        )
        try TestRunner.assertEqual(
            downloadedTorrent.size, 32_768, "La dimensione considerata deve riflettere i file richiesti")
        try TestRunner.assertEqual(
            downloadedTorrent.downloaded, 32_768, "I byte scaricati devono corrispondere a total_wanted_done")

        let skipped = leech.session.downloadDirectory
            .appendingPathComponent(fixture.rootName, isDirectory: true)
            .appendingPathComponent("second.bin")
        if FileManager.default.fileExists(atPath: skipped.path) {
            let attributes = try? FileManager.default.attributesOfItem(atPath: skipped.path)
            let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
            try TestRunner.assertEqual(size, 0, "Il file con priorità 0 è stato scritto")
        }
    }

    private static func addWithSelectedFiles() throws {
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        // The preview lists the real files only, whatever padding v2 adds.
        for fixture in [IntegrationFixture.v1, .v2] {
            let preview = try TestRunner.assertNotNil(TorrentPreview.load(fixture.torrentURL), "anteprima")
            try TestRunner.assertEqual(preview.name, fixture.rootName)
            try TestRunner.assertEqual(
                preview.files.map(\.path), fixture.files.map { "\(fixture.rootName)/\($0.path)" })
            try TestRunner.assertEqual(preview.files.map(\.size), fixture.files.map { Int64($0.size) })
            try TestRunner.assertTrue(preview.priorities(excluding: []) == nil)
        }
        try TestRunner.assertTrue(TorrentPreview.parse(Data("no".utf8)) == nil)
        try TestRunner.assertTrue(availableCapacity(at: workspace.root.path + "/manca") ?? 0 > 0)

        let fixture = IntegrationFixture.v1
        let preview = try TestRunner.assertNotNil(TorrentPreview.load(fixture.torrentURL), "anteprima")
        let excluded: Set<Int> = [preview.files[1].index]
        try TestRunner.assertEqual(preview.selectedSize(excluding: excluded), 32_768)

        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }
        let download = try workspace.directory("picked")
        let resume = try workspace.directory("picked-resume")
        let session = try BridgeSession(
            downloadDirectory: download, resumeDirectory: resume, port: try TestsSupport.freeTCPPort())
        defer { session.close() }

        func add(_ priorities: [Int32]) -> Int32 {
            preview.data.withUnsafeBytes { buffer in
                download.path.withCString { path in
                    priorities.withUnsafeBufferPointer { values in
                        vt_add_torrent_buffer_prioritized(
                            session.pointer, buffer.baseAddress!.assumingMemoryBound(to: CChar.self),
                            Int32(buffer.count), path, 0, 0, values.baseAddress, Int32(values.count))
                    }
                }
            }
        }
        try TestRunner.assertEqual(add([0]), -1, "Numero di priorità errato")
        try TestRunner.assertEqual(add([4, 9]), -1, "Priorità fuori intervallo")
        try TestRunner.assertTrue(try session.snapshot().torrents.isEmpty)

        let priorities = try TestRunner.assertNotNil(preview.priorities(excluding: excluded), "priorità")
        try TestRunner.assertEqual(add(priorities), 0)
        let torrent = try session.waitForTorrent(fixture.rootName)
        try session.addPeer(torrentID: torrent.id, port: seed.port)
        try IntegrationSwarm.waitForCompletion(session, name: fixture.rootName)
        try waitForFilesWritten(fixture, in: download, paths: ["data.bin"])
        try TestRunner.assertFalse(
            FileManager.default.fileExists(atPath: fixture.downloadedURL(in: download, path: "second.bin").path),
            "Il file escluso non deve essere creato")

        session.close()
        let restarted = try BridgeSession(
            downloadDirectory: download, resumeDirectory: resume, port: try TestsSupport.freeTCPPort())
        defer { restarted.close() }
        _ = try restarted.waitForTorrent(fixture.rootName)
        try TestRunner.assertEqual(try restarted.detail(torrentID: torrent.id).files.map(\.priority), [4, 0])
    }

    private static func removeAndDeleteFiles() throws {
        let fixture = IntegrationFixture.v1
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }

        let leech = try IntegrationSwarm.makeLeech(
            fixture,
            workspace: workspace,
            seedPort: seed.port
        )
        defer { leech.session.close() }

        try IntegrationSwarm.waitForCompletion(leech.session, name: fixture.rootName)
        try waitForFilesWritten(fixture, in: leech.session.downloadDirectory)
        let dataURL = leech.session.downloadDirectory
            .appendingPathComponent(fixture.rootName, isDirectory: true)
            .appendingPathComponent("data.bin")
        try TestRunner.assertTrue(
            FileManager.default.fileExists(atPath: dataURL.path),
            "Il file scaricato non esiste"
        )

        try leech.session.control(torrentID: leech.torrentID, action: "remove")
        try TestsSupport.waitFor("rimozione del torrent") {
            try leech.session.snapshot().torrents.isEmpty
        }
        try TestRunner.assertTrue(
            FileManager.default.fileExists(atPath: dataURL.path),
            "remove non deve cancellare i file"
        )

        try leech.session.addTorrentFile(
            fixture.torrentURL.path,
            savePath: leech.session.downloadDirectory.path
        )
        let readded = try leech.session.waitForTorrent(fixture.rootName)
        try leech.session.addPeer(torrentID: readded.id, port: seed.port)
        try IntegrationSwarm.waitForCompletion(leech.session, name: fixture.rootName)
        try waitForFilesWritten(fixture, in: leech.session.downloadDirectory)

        // The second removal gets its own confirmation that the files are closed.
        try leech.session.control(torrentID: readded.id, action: "remove")
        try TestsSupport.waitFor("file rilasciati") {
            vt_session_poll(leech.session.pointer)
            return readded.id.withCString { vt_files_released(leech.session.pointer, $0) } == 1
        }
        try TestRunner.assertEqual(
            readded.id.withCString { vt_files_released(leech.session.pointer, $0) }, 0, "Risposta consumata")
    }

    private static func multipleTorrents() throws {
        let fixtures: [IntegrationFixture] = [.v1, .v2]
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        let sourceRoot = try workspace.directory("seed")
        for fixture in fixtures {
            try fixture.writeSource(in: sourceRoot)
        }
        let seedPort = try TestsSupport.freeTCPPort()
        let seed = try BridgeSession(
            downloadDirectory: sourceRoot,
            resumeDirectory: try workspace.directory("seed-resume"),
            port: seedPort
        )
        defer { seed.close() }

        for fixture in fixtures {
            try seed.addTorrentFile(
                fixture.torrentURL.path,
                savePath: sourceRoot.path
            )
        }
        try TestsSupport.waitFor("seed multiplo in ascolto", timeout: 60) {
            let snapshot = try seed.snapshot()
            return snapshot.torrents.count == 2
                && snapshot.listenActualPort > 0
                && snapshot.torrents.allSatisfy { $0.hasMetadata }
        }
        // `seeding` depends on the auto-manager's state transition; a full
        // progress proves the seed already has every piece even while that
        // transition is still pending under load.
        try TestsSupport.waitFor("seed multiplo in seeding", timeout: 60) {
            let snapshot = try seed.snapshot()
            return snapshot.torrents.count == 2
                && snapshot.torrents.allSatisfy {
                    $0.seeding || $0.finished || $0.progress >= 1
                }
        }

        let downloadRoot = try workspace.directory("download")
        let leech = try BridgeSession(
            downloadDirectory: downloadRoot,
            resumeDirectory: try workspace.directory("download-resume"),
            port: try TestsSupport.freeTCPPort()
        )
        defer { leech.close() }

        for fixture in fixtures {
            try leech.addTorrentFile(
                fixture.torrentURL.path,
                savePath: downloadRoot.path
            )
        }
        try TestsSupport.waitFor("metadata dei due torrent", timeout: 60) {
            let snapshot = try leech.snapshot()
            return snapshot.torrents.count == 2
                && snapshot.torrents.allSatisfy { $0.hasMetadata }
        }

        let actualSeedPort = try seed.snapshot().listenActualPort
        for fixture in fixtures {
            let torrent = try leech.waitForTorrent(fixture.rootName)
            try leech.addPeer(
                torrentID: torrent.id,
                port: actualSeedPort > 0 ? actualSeedPort : seedPort
            )
        }
        try TestsSupport.waitFor("completamento dei due torrent", timeout: 60) {
            let snapshot = try leech.snapshot()
            return snapshot.torrents.count == 2
                && snapshot.torrents.allSatisfy { $0.finished }
        }

        for fixture in fixtures {
            try waitForFilesWritten(fixture, in: downloadRoot)
            for file in fixture.files {
                try fixture.assertDownloaded(in: downloadRoot, path: file.path)
            }
        }
    }

    private static func activeLimitQueue() throws {
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        let session = try BridgeSession(
            downloadDirectory: try workspace.directory("queue"),
            resumeDirectory: try workspace.directory("queue-resume"),
            port: try TestsSupport.freeTCPPort()
        )
        defer { session.close() }

        // Two torrents, two slots: nobody waits.
        try session.setActiveLimit(2)
        for fixture in [IntegrationFixture.v1, IntegrationFixture.v2] {
            try session.addTorrentFile(fixture.torrentURL.path, savePath: workspace.directory("queue").path)
        }
        try TestsSupport.waitFor("due torrent presenti") {
            try session.snapshot().torrents.count == 2
        }
        try TestsSupport.waitFor("entrambi attivi con limite 2") {
            try session.snapshot().torrents.allSatisfy { !$0.paused }
        }

        // One slot: exactly one torrent must wait in the queue.
        try session.setActiveLimit(1)
        var queuedID = ""
        try TestsSupport.waitFor("un torrent in coda") {
            let torrents = try session.snapshot().torrents
            let queued = torrents.filter { $0.paused && $0.autoManaged }
            let active = torrents.filter { !$0.paused }
            guard queued.count == 1, active.count == 1 else { return false }
            queuedID = queued[0].id
            return true
        }

        // Leaving the queue keeps the torrent stopped but out of the manager.
        try session.control(torrentID: queuedID, action: "dequeue")
        try TestsSupport.waitFor("torrent fuori dalla coda") {
            guard let torrent = try session.snapshot().torrents.first(where: { $0.id == queuedID }) else {
                return false
            }
            return torrent.paused && !torrent.autoManaged
        }
        try TestsSupport.waitUntilStable(
            "un torrent escluso dalla coda non deve avviarsi da solo",
            duration: 1.5
        ) {
            try session.snapshot().torrents.filter { !$0.paused }.count == 1
        }

        // Resuming puts it back under the manager, but libtorrent may keep the
        // other torrent active instead: assert the invariant (one running, one
        // queued), not which of the two wins the slot.
        try session.control(torrentID: queuedID, action: "resume")
        var requeuedID = ""
        try TestsSupport.waitFor("di nuovo in coda") {
            let torrents = try session.snapshot().torrents
            let queued = torrents.filter { $0.paused && $0.autoManaged }
            let active = torrents.filter { !$0.paused }
            guard queued.count == 1, active.count == 1 else { return false }
            requeuedID = queued[0].id
            return true
        }

        // M-02: resuming an already queued torrent must NOT bypass max_active == 1.
        try session.control(torrentID: requeuedID, action: "resume")
        try TestsSupport.waitUntilStable(
            "resume su un torrent in coda non deve superare il limite di 1 attivo",
            duration: 1.0
        ) {
            try session.snapshot().torrents.filter { !$0.paused }.count == 1
        }

        // Force start bypasses the limit immediately by disabling auto_managed and resuming.
        try session.control(torrentID: requeuedID, action: "force_start")
        try TestsSupport.waitFor("forzato l'avvio ignorando il limite") {
            guard let torrent = try session.snapshot().torrents.first(where: { $0.id == requeuedID }) else {
                return false
            }
            return !torrent.paused && !torrent.autoManaged
        }
        try TestRunner.assertEqual(
            try session.snapshot().torrents.filter { !$0.paused }.count,
            2,
            "Entrambi i torrent devono essere attivi dopo force_start anche se il limite è 1"
        )

        // Freeing the slot starts the queued torrent without another command.
        guard let activeID = try session.snapshot().torrents.first(where: { !$0.paused })?.id else {
            try TestRunner.assertTrue(false, "Serve un torrent attivo da mettere in pausa")
            return
        }
        try session.control(torrentID: activeID, action: "pause")

        // Removing the limit wakes everything up.
        try session.setActiveLimit(0)
        try TestsSupport.waitFor("nessun torrent in coda senza limite") {
            try session.snapshot().torrents.allSatisfy { !$0.paused || !$0.autoManaged }
        }
    }

    private static func trackerEditing() throws {
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        let downloadRoot = try workspace.directory("trackers")
        let session = try BridgeSession(
            downloadDirectory: downloadRoot,
            resumeDirectory: try workspace.directory("trackers-resume"),
            port: try TestsSupport.freeTCPPort()
        )
        defer { session.close() }

        try session.addTorrentFile(
            IntegrationFixture.v1.torrentURL.path,
            savePath: downloadRoot.path,
            paused: true
        )
        let torrent = try session.waitForTorrent(IntegrationFixture.v1.rootName)

        // Blank lines and surrounding spaces are ignored; the order is kept.
        let replacement =
            "  http://tracker.one.example/announce  \n\n"
            + "udp://tracker.two.example:6969/announce\n"
        let result = torrent.id.withCString { id in
            replacement.withCString { list in
                vt_set_trackers(session.pointer, id, list)
            }
        }
        try TestRunner.assertEqual(result, 0, "vt_set_trackers deve riuscire")

        let detail = try session.detail(torrentID: torrent.id)
        try TestRunner.assertEqual(detail.trackers.count, 2)
        try TestRunner.assertEqual(detail.trackers[0].url, "http://tracker.one.example/announce")
        try TestRunner.assertEqual(detail.trackers[1].url, "udp://tracker.two.example:6969/announce")

        // A relative entry would be dropped by libtorrent, so it is rejected here.
        let invalid = torrent.id.withCString { id in
            "tracker.example/announce".withCString { list in
                vt_set_trackers(session.pointer, id, list)
            }
        }
        try TestRunner.assertTrue(invalid != 0, "Un tracker senza schema deve essere rifiutato")
        try TestRunner.assertEqual(
            try session.detail(torrentID: torrent.id).trackers.count,
            2,
            "Un elenco rifiutato non deve modificare i tracker esistenti"
        )

        // An empty list clears the trackers (DHT/PEX keep working).
        let cleared = torrent.id.withCString { id in
            "   \n\n ".withCString { list in
                vt_set_trackers(session.pointer, id, list)
            }
        }
        try TestRunner.assertEqual(cleared, 0, "Una lista vuota deve essere accettata")
        try TestRunner.assertEqual(try session.detail(torrentID: torrent.id).trackers.count, 0)
    }

    private static func diskErrorRecovery() throws {
        let fixture = IntegrationFixture.v1
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }
        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }

        let downloads = try workspace.directory("leech")
        func setMode(_ mode: Int) throws {
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: downloads.path)
        }
        defer { try? setMode(0o755) }
        let leech = try IntegrationSwarm.makeLeech(fixture, workspace: workspace, seedPort: seed.port) { _, _ in
            try setMode(0o555)
        }
        defer { leech.session.close() }
        try TestsSupport.waitFor("errore di scrittura visibile", timeout: 20) {
            try leech.session.snapshot().torrents.first?.error.isEmpty == false
        }

        // The folder is writable again and nobody presses Resume.
        try setMode(0o755)
        try TestRunner.assertEqual(vt_set_disk_retry_interval(leech.session.pointer, 1), 0)
        try TestsSupport.waitFor("errore rimosso dopo la ripresa automatica", timeout: 20) {
            try leech.session.snapshot().torrents.first?.error.isEmpty == true
        }
    }

    private static func moveStoragePath() throws {
        let fixture = IntegrationFixture.v1
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }

        let leech = try IntegrationSwarm.makeLeech(
            fixture,
            workspace: workspace,
            seedPort: seed.port
        )
        defer { leech.session.close() }

        // Connect two incomplete leeches (0% <-> 0%) on loopback to deterministically
        // verify `vt_detail_json`'s live `peers` array without racing a fast seed.
        let peerA = try BridgeSession(
            downloadDirectory: try workspace.directory("peer-a"),
            resumeDirectory: try workspace.directory("peer-a-resume"),
            port: try TestsSupport.freeTCPPort()
        )
        defer { peerA.close() }
        let peerBPort = try TestsSupport.freeTCPPort()
        let peerB = try BridgeSession(
            downloadDirectory: try workspace.directory("peer-b"),
            resumeDirectory: try workspace.directory("peer-b-resume"),
            port: peerBPort
        )
        defer { peerB.close() }
        try peerA.addTorrentFile(fixture.torrentURL.path, savePath: peerA.downloadDirectory.path)
        try peerB.addTorrentFile(fixture.torrentURL.path, savePath: peerB.downloadDirectory.path)
        let torrentA = try peerA.waitForTorrent(fixture.rootName)
        _ = try peerB.waitForTorrent(fixture.rootName)
        try TestsSupport.waitFor("peerB in ascolto") {
            try peerB.snapshot().listenActualPort > 0
        }
        let actualPeerBPort = try peerB.snapshot().listenActualPort
        try peerA.addPeer(torrentID: torrentA.id, port: actualPeerBPort)
        try TestsSupport.waitFor("peer connesso visibile in vt_detail_json") {
            let peers = try peerA.detail(torrentID: torrentA.id).peers
            return peers.contains { $0.endpoint.hasPrefix("127.0.0.1:") && $0.client.contains("Vertex/") }
        }

        try IntegrationSwarm.waitForCompletion(leech.session, name: fixture.rootName)
        try waitForFilesWritten(fixture, in: leech.session.downloadDirectory)
        try fixture.assertDownloaded(in: leech.session.downloadDirectory, path: "data.bin")

        // Moving to a folder that already has a file with the same name must fail
        // without overwriting the existing file.
        let conflictDir = try workspace.directory("conflict-storage")
        let existingFile = fixture.downloadedURL(in: conflictDir, path: fixture.files[0].path)
        try FileManager.default.createDirectory(
            at: existingFile.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let sentinel = Data("do-not-overwrite".utf8)
        try sentinel.write(to: existingFile)
        let conflictCode = leech.torrentID.withCString { idPtr in
            conflictDir.path.withCString { pathPtr in
                vt_move_storage(leech.session.pointer, idPtr, pathPtr)
            }
        }
        try TestRunner.assertTrue(
            conflictCode != 0, "vt_move_storage deve rifiutare la sovrascrittura di file esistenti")
        try TestRunner.assertEqual(try Data(contentsOf: existingFile), sentinel)

        let targetDir = try workspace.directory("moved-storage")
        try leech.session.moveStorage(torrentID: leech.torrentID, destination: targetDir.path)

        try TestsSupport.waitFor("spostamento completato e savePath aggiornato") {
            guard let torrent = try leech.session.snapshot().torrents.first(where: { $0.id == leech.torrentID }) else {
                return false
            }
            return torrent.savePath == targetDir.path
        }

        try TestsSupport.waitFor("file presenti nella nuova destinazione") {
            fixture.files.allSatisfy {
                fixture.isFullyWritten(in: targetDir, path: $0.path)
            }
        }
        for file in fixture.files {
            try fixture.assertDownloaded(in: targetDir, path: file.path)
        }
    }

    private static func failurePaths() throws {
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        let defaultRoot = try workspace.directory("default")
        let session = try BridgeSession(
            downloadDirectory: defaultRoot,
            resumeDirectory: try workspace.directory("resume"),
            port: try TestsSupport.freeTCPPort()
        )
        defer { session.close() }

        let missingTorrent = workspace.root.appendingPathComponent("missing.torrent").path
        let addResult = missingTorrent.withCString { path in
            defaultRoot.path.withCString { destination in
                vt_add_torrent_file(session.pointer, path, destination, 0, 0)
            }
        }
        try TestRunner.assertTrue(addResult != 0, "Un torrent inesistente deve fallire")
        try TestRunner.assertFalse(
            session.lastError().isEmpty,
            "Un torrent inesistente deve produrre un errore"
        )

        let invalidPeer = "missing-torrent-id".withCString { id in
            "127.0.0.1".withCString { host in
                vt_add_peer(session.pointer, id, host, 1)
            }
        }
        try TestRunner.assertTrue(invalidPeer != 0, "Un peer su un torrent inesistente deve fallire")

        let invalidPriority = "missing-torrent-id".withCString { id in
            vt_set_file_priority(session.pointer, id, 0, 0)
        }
        try TestRunner.assertTrue(invalidPriority != 0, "Una priorità su un torrent inesistente deve fallire")

        let outOfRangePriority = "missing-torrent-id".withCString { id in
            vt_set_file_priority(session.pointer, id, 0, 8)
        }
        try TestRunner.assertTrue(outOfRangePriority != 0, "Una priorità fuori range deve fallire")
        try TestRunner.assertTrue(
            session.lastError().contains("Parametri non validi"),
            "Una priorità fuori range deve produrre un errore esplicito"
        )

        let readonly = try workspace.directory("readonly")
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o555],
            ofItemAtPath: readonly.path
        )
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: readonly.path
            )
        }

        // An unusable destination must fail loudly instead of moving the torrent
        // to the session default: the user would find it in a folder they did
        // not choose.
        let readonlyResult = IntegrationFixture.v1.torrentURL.path.withCString { path in
            readonly.path.withCString { destination in
                vt_add_torrent_file(session.pointer, path, destination, 1, 0)
            }
        }
        try TestRunner.assertTrue(
            readonlyResult != 0,
            "Una destinazione non scrivibile deve far fallire l'aggiunta"
        )
        try TestRunner.assertTrue(
            session.lastError().contains("non è scrivibile"),
            "Una destinazione non scrivibile deve produrre un errore esplicito"
        )
        try TestRunner.assertEqual(
            try session.snapshot().torrents.count,
            0,
            "Il torrent non deve essere aggiunto quando la destinazione non è scrivibile"
        )

        // Without an explicit destination the session default is used.
        let defaultResult = IntegrationFixture.v1.torrentURL.path.withCString { path in
            vt_add_torrent_file(session.pointer, path, nil, 1, 0)
        }
        try TestRunner.assertEqual(defaultResult, 0, "Senza destinazione si usa la cartella predefinita")
        let added = try session.waitForTorrent(IntegrationFixture.v1.rootName)
        try TestRunner.assertEqual(added.savePath, defaultRoot.path)
    }

    private static func networkSwitchDuringDownload() throws {
        let fixture = IntegrationFixture.v1
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }

        let downloadRoot = try workspace.directory("leech-bind")
        let resumeRoot = try workspace.directory("leech-bind-resume")
        let leechPort = try TestsSupport.freeTCPPort()
        let leech = try BridgeSession(
            downloadDirectory: downloadRoot,
            resumeDirectory: resumeRoot,
            port: leechPort,
            bindAddress: "127.0.0.1"
        )
        defer { leech.close() }

        try leech.addTorrentFile(
            fixture.torrentURL.path,
            savePath: downloadRoot.path
        )
        let torrent = try leech.waitForTorrent(fixture.rootName)

        // H-02: connect first on 127.0.0.1 with a rate cap so the peer stays open,
        // then switch bind_address to a downed tunnel IP (203.0.113.9) and verify
        // that existing peer connections are immediately dropped and no bytes pass.
        try leech.applySettings(port: leechPort, downloadLimit: 2048, bindAddress: "127.0.0.1")
        try leech.addPeer(torrentID: torrent.id, port: seed.port)
        try TestsSupport.waitFor("peer connesso prima del cambio bind_address", timeout: 15) {
            let snap = try leech.snapshot()
            guard let current = snap.torrents.first(where: { $0.id == torrent.id }) else {
                return false
            }
            return current.peers > 0 || current.downloaded > 0
        }

        try leech.applySettings(port: leechPort, downloadLimit: 2048, bindAddress: "203.0.113.9")
        try TestsSupport.waitFor("kill-switch: listen_error e peer disconnessi su indirizzo tunnel caduto") {
            let snap = try leech.snapshot()
            let peersEmpty = try leech.detail(torrentID: torrent.id).peers.isEmpty
            return !snap.listening && !snap.listenError.isEmpty && snap.bindAddress == "203.0.113.9" && peersEmpty
        }

        let baselineDownloaded = try leech.snapshot().torrents.first?.downloaded ?? 0
        try leech.addPeer(torrentID: torrent.id, port: seed.port)
        try TestsSupport.waitUntilStable(
            "con tunnel giù il socket resta chiuso e non passa alcun byte aggiuntivo"
        ) {
            let snap = try leech.snapshot()
            let currentDownloaded = snap.torrents.first?.downloaded ?? -1
            return !snap.listening && currentDownloaded == baselineDownloaded
        }

        // Simulate tunnel recovery: rebind back to 127.0.0.1 without rate cap
        // and verify listenError clears and the download completes cleanly.
        try leech.applySettings(port: leechPort, downloadLimit: 0, bindAddress: "127.0.0.1")
        try TestsSupport.waitFor("ripristino tunnel: ascolto attivo e listen_error azzerato") {
            let snap = try leech.snapshot()
            return snap.listening && snap.listenError.isEmpty && snap.bindAddress == "127.0.0.1"
        }

        // Connect from both sides (or retry connect) so that even if
        // libtorrent's peer_list still holds the earlier failed attempt in a
        // backoff state on a slower CI runner, the swarm links up immediately.
        let actualLeechPort = try leech.snapshot().listenActualPort
        try seed.session.addPeer(
            torrentID: torrent.id,
            port: actualLeechPort > 0 ? actualLeechPort : leechPort
        )
        try leech.addPeer(torrentID: torrent.id, port: seed.port)
        try IntegrationSwarm.waitForCompletion(leech, name: fixture.rootName)
        try waitForFilesWritten(fixture, in: downloadRoot)
        for file in fixture.files {
            try fixture.assertDownloaded(in: downloadRoot, path: file.path)
        }
    }

    /// Enabling the proxy must invalidate the connections that were opened in
    /// clearnet: a settings apply alone leaves them running from the real
    /// address, which defeats the fail-closed promise of the feature.
    private static func proxyDropsExistingPeers() throws {
        let fixture = IntegrationFixture.v1
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }

        let downloadRoot = try workspace.directory("leech-proxy-drop")
        let resumeRoot = try workspace.directory("leech-proxy-drop-resume")
        let leechPort = try TestsSupport.freeTCPPort()
        let leech = try BridgeSession(
            downloadDirectory: downloadRoot,
            resumeDirectory: resumeRoot,
            port: leechPort
        )
        defer { leech.close() }

        // An empty host must be rejected, not silently downgraded to clearnet.
        let emptyResult = "".withCString { host in
            vt_apply_proxy_settings(leech.pointer, 1, host, 1080, nil, nil)
        }
        try TestRunner.assertEqual(emptyResult, -1, "Un proxy senza host deve fallire")

        let errorPointer = vt_last_error(leech.pointer)
        let message = errorPointer.map { String(cString: $0) } ?? ""
        if let errorPointer { vt_free_string(errorPointer) }
        try TestRunner.assertTrue(
            message.contains("Host proxy"),
            "L'errore deve menzionare l'host, trovato: \(message)"
        )

        try leech.addTorrentFile(fixture.torrentURL.path, savePath: downloadRoot.path)
        let torrent = try leech.waitForTorrent(fixture.rootName)
        // The fixture is 48 KB and loopback moves it in milliseconds: cap the
        // rate so the peer is still connected when the proxy is enabled.
        try leech.applySettings(port: leechPort, downloadLimit: 2048)
        try leech.addPeer(torrentID: torrent.id, port: seed.port)

        try TestsSupport.waitFor("peer connesso prima del proxy", timeout: 15) {
            let snapshot = try leech.snapshot()
            guard let current = snapshot.torrents.first(where: { $0.id == torrent.id }) else {
                return false
            }
            return current.peers > 0 || current.downloaded > 0
        }

        // A closed local port: libtorrent cannot re-establish the peer through
        // the proxy, so the peer list must stay empty.
        let deadProxyPort = try TestsSupport.freeTCPPort()
        let applied = "127.0.0.1".withCString { host in
            vt_apply_proxy_settings(leech.pointer, 1, host, Int32(deadProxyPort), nil, nil)
        }
        try TestRunner.assertEqual(applied, 0)

        try TestsSupport.waitFor("nessun peer dopo l'attivazione del proxy", timeout: 10) {
            try leech.detail(torrentID: torrent.id).peers.isEmpty
        }
    }

    private static func proxyFailClosed() throws {
        let fixture = IntegrationFixture.v1
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }

        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }

        let downloadRoot = try workspace.directory("leech-proxy")
        let resumeRoot = try workspace.directory("leech-proxy-resume")
        let leechPort = try TestsSupport.freeTCPPort()
        let leech = try BridgeSession(
            downloadDirectory: downloadRoot,
            resumeDirectory: resumeRoot,
            port: leechPort
        )
        defer { leech.close() }

        try leech.addTorrentFile(
            fixture.torrentURL.path,
            savePath: downloadRoot.path
        )
        let torrent = try leech.waitForTorrent(fixture.rootName)

        // Point the proxy to a port that is free on this machine: a hardcoded
        // one can be occupied by another process and silently invalidate the
        // "closed proxy" premise of the test.
        let deadProxyPort = try TestsSupport.freeTCPPort()
        let proxyHost = "127.0.0.1"
        let setProxyResult = proxyHost.withCString { hostPtr in
            vt_apply_proxy_settings(leech.pointer, 1, hostPtr, Int32(deadProxyPort), nil, nil)
        }
        try TestRunner.assertEqual(setProxyResult, 0)

        try leech.addPeer(torrentID: torrent.id, port: seed.port)
        // "No bytes" has to hold for a window: one sample after a fixed sleep
        // proves nothing on either a slow or a fast runner.
        try TestsSupport.waitUntilStable(
            "nessun byte con proxy SOCKS5 non raggiungibile (fail-closed)"
        ) {
            (try leech.snapshot().torrents.first?.downloaded ?? -1) == 0
        }

        let snap = try leech.snapshot()
        try TestRunner.assertTrue(snap.stats.isProxyActive)
    }
}
