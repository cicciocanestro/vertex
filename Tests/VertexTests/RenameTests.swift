import CTorrent
import Foundation
import VertexKit

enum RenameTests {
    static func runAll() {
        print("\n\u{001B}[1m[Suite: RenameTests]\u{001B}[0m")

        TestRunner.run("Rinomina in seed: file, nome, resume e spostamento (v1)") {
            try renameAfterDownload(.v1)
        }

        TestRunner.run("Rinomina in seed: file, nome, resume e spostamento (v2)") {
            try renameAfterDownload(.v2)
        }

        TestRunner.run("Rinomina durante il download: termina nella nuova cartella") {
            try renameWhileDownloading()
        }

        TestRunner.run("Rinomina: nomi non validi e destinazioni esistenti rifiutati") {
            try refusals()
        }

        TestRunner.run("Rinomina: torrent di un solo file, anche con la sessione chiusa subito") {
            try singleFile()
        }
    }

    private static func renameAfterDownload(_ fixture: IntegrationFixture) throws {
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }
        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }
        let leech = try IntegrationSwarm.makeLeech(fixture, workspace: workspace, seedPort: seed.port)
        defer { leech.session.close() }
        try IntegrationSwarm.waitForCompletion(leech.session, name: fixture.rootName)
        let root = leech.session.downloadDirectory
        try TestsSupport.waitFor("file scritti", timeout: 15) {
            fixture.files.allSatisfy { fixture.isFullyWritten(in: root, path: $0.path) }
        }
        // Finder leaves this behind: it must not keep the old folder alive.
        try Data().write(to: root.appendingPathComponent("\(fixture.rootName)/.DS_Store"))

        try rename(leech.session, leech.torrentID, to: "Nuovo nome")
        try waitForName("Nuovo nome", leech.session, leech.torrentID)
        try assertFiles(fixture, in: root.appendingPathComponent("Nuovo nome"))
        try TestRunner.assertFalse(exists(root.appendingPathComponent(fixture.rootName)), "Vecchia cartella rimasta")
        try assertPaths(leech.session, leech.torrentID, root: "Nuovo nome")

        let magnet = leech.torrentID.withCString { vt_magnet_uri(leech.session.pointer, $0) }
        guard let magnet else { throw IntegrationTestError.bridge("magnet assente") }
        defer { vt_free_string(magnet) }
        try TestRunner.assertTrue(
            String(cString: magnet).contains("dn=\(fixture.rootName)"), "Il magnet tiene il nome originale")

        leech.session.close()
        let reloaded = try BridgeSession(
            downloadDirectory: root,
            resumeDirectory: leech.session.resumeDirectory,
            port: try TestsSupport.freeTCPPort()
        )
        defer { reloaded.close() }
        // No peers: finished only if the renamed files are found on disk.
        try TestsSupport.waitFor("torrent ricaricato con il nuovo nome") {
            try reloaded.snapshot().torrents.contains { $0.name == "Nuovo nome" && $0.finished }
        }
        try assertPaths(reloaded, leech.torrentID, root: "Nuovo nome")
        try TestRunner.assertFalse(exists(root.appendingPathComponent(fixture.rootName)))

        let moved = try workspace.directory("spostati")
        try reloaded.moveStorage(torrentID: leech.torrentID, destination: moved.path)
        try TestsSupport.waitFor("spostamento") {
            try reloaded.snapshot().torrents.first?.savePath == moved.path
        }
        try assertFiles(fixture, in: moved.appendingPathComponent("Nuovo nome"))

        // Back to the original name.
        try rename(reloaded, leech.torrentID, to: fixture.rootName)
        try waitForName(fixture.rootName, reloaded, leech.torrentID)
        try assertFiles(fixture, in: moved.appendingPathComponent(fixture.rootName))
        try assertPaths(reloaded, leech.torrentID, root: fixture.rootName)
    }

    private static func renameWhileDownloading() throws {
        let fixture = IntegrationFixture.v1
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }
        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }
        // Renamed before the first peer: nothing is on disk yet.
        let leech = try IntegrationSwarm.makeLeech(
            fixture, workspace: workspace, seedPort: seed.port,
            configureBeforeConnect: { session, id in
                try rename(session, id, to: "In arrivo")
                try waitForName("In arrivo", session, id)
            })
        defer { leech.session.close() }
        let root = leech.session.downloadDirectory
        try TestsSupport.waitFor("file nella nuova cartella", timeout: 60) {
            _ = try leech.session.snapshot()
            return fixture.files.allSatisfy {
                (try? Data(contentsOf: root.appendingPathComponent("In arrivo/\($0.path)")))
                    == (try? fixture.bytes(for: $0.path))
            }
        }
        try TestRunner.assertFalse(exists(root.appendingPathComponent(fixture.rootName)))
    }

    private static func refusals() throws {
        let fixture = IntegrationFixture.v1
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }
        let seed = try IntegrationSwarm.makeSeed(fixture, workspace: workspace)
        defer { seed.session.close() }
        let session = seed.session
        let root = session.downloadDirectory
        guard let id = try session.snapshot().torrents.first?.id else {
            throw IntegrationTestError.bridge("seed assente")
        }

        for name in ["", ".", "..", "a/b", "../fuori", "a:b", "riga\nnuova", String(repeating: "x", count: 256)] {
            try assertRefused(session, id, name, code: VT_ERR_NAME_INVALID)
        }

        let folder = try workspace.directory("seed/Occupata")
        try Data("mio".utf8).write(to: folder.appendingPathComponent("data.bin"))
        try assertRefused(session, id, "Occupata", code: VT_ERR_FILE_EXISTS_IN_DESTINATION)
        try TestRunner.assertEqual(try Data(contentsOf: folder.appendingPathComponent("data.bin")), Data("mio".utf8))

        try FileManager.default.createSymbolicLink(
            atPath: root.appendingPathComponent("Collegamento").path, withDestinationPath: "/nonexistent")
        try assertRefused(session, id, "Collegamento", code: VT_ERR_FILE_EXISTS_IN_DESTINATION)
        try assertRefused(session, "0000000000000000000000000000000000000000", "x", code: VT_ERR_TORRENT_NOT_FOUND)
        try assertFiles(fixture, in: root.appendingPathComponent(fixture.rootName))

        // A magnet has no files to rename yet.
        let magnet = "magnet:?xt=urn:btih:1111111111111111111111111111111111111111"
        let added = magnet.withCString { uri in
            root.path.withCString { vt_add_magnet(session.pointer, uri, $0, 0, 0) }
        }
        try TestRunner.assertEqual(added, 0)
        try assertRefused(
            session, "1111111111111111111111111111111111111111", "x", code: VT_ERR_METADATA_UNAVAILABLE)

        // A file of the user's stays, and so does the folder around it.
        let notes = root.appendingPathComponent("\(fixture.rootName)/note.txt")
        try Data("appunti".utf8).write(to: notes)
        try rename(session, id, to: "Rinominata")
        try waitForName("Rinominata", session, id)
        try assertFiles(fixture, in: root.appendingPathComponent("Rinominata"))
        try TestRunner.assertEqual(try Data(contentsOf: notes), Data("appunti".utf8))
    }

    private static func singleFile() throws {
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }
        let download = try workspace.directory("single")
        let resume = try workspace.directory("single-resume")
        let bytes = Data((0..<32_768).map { UInt8($0 % 251) })
        try bytes.write(to: download.appendingPathComponent("vertex-single.bin"))
        let session = try BridgeSession(
            downloadDirectory: download, resumeDirectory: resume, port: try TestsSupport.freeTCPPort())
        defer { session.close() }
        try session.addTorrentFile(
            TestsSupport.fixturesDirectory.appendingPathComponent("fixture-single.torrent").path,
            savePath: download.path)
        try TestsSupport.waitFor("file singolo completo") {
            try session.snapshot().torrents.first?.finished == true
        }
        let id = try session.snapshot().torrents[0].id

        try rename(session, id, to: "altro.bin")
        // Quitting right away must still save the new name.
        session.close()
        try TestRunner.assertEqual(try Data(contentsOf: download.appendingPathComponent("altro.bin")), bytes)

        let reloaded = try BridgeSession(
            downloadDirectory: download, resumeDirectory: resume, port: try TestsSupport.freeTCPPort())
        defer { reloaded.close() }
        try TestsSupport.waitFor("nome conservato") {
            try reloaded.snapshot().torrents.contains { $0.name == "altro.bin" && $0.finished }
        }
        try TestRunner.assertEqual(try reloaded.detail(torrentID: id).files.map(\.path), ["altro.bin"])
        try TestRunner.assertFalse(exists(download.appendingPathComponent("vertex-single.bin")))
    }

    private static func rename(_ session: BridgeSession, _ id: String, to name: String) throws {
        let code = id.withCString { idPointer in
            name.withCString { vt_rename_content(session.pointer, idPointer, $0) }
        }
        if code != 0 {
            throw IntegrationTestError.bridge(session.lastError())
        }
    }

    private static func assertRefused(
        _ session: BridgeSession, _ id: String, _ name: String, code: some BinaryInteger
    ) throws {
        let result = id.withCString { idPointer in
            name.withCString { vt_rename_content(session.pointer, idPointer, $0) }
        }
        try TestRunner.assertTrue(result != 0, "Accettato: \(name)")
        try TestRunner.assertEqual(Int(vt_last_error_code(session.pointer)), Int(code), "Codice per \(name)")
        _ = session.lastError()
    }

    private static func waitForName(_ name: String, _ session: BridgeSession, _ id: String) throws {
        try TestsSupport.waitFor("nome \(name)", timeout: 15) {
            try session.snapshot().torrents.contains { $0.id == id && $0.name == name }
        }
    }

    private static func assertPaths(_ session: BridgeSession, _ id: String, root: String) throws {
        let paths = try session.detail(torrentID: id).files.map(\.path)
        try TestRunner.assertEqual(paths, ["\(root)/data.bin", "\(root)/second.bin"])
    }

    private static func assertFiles(_ fixture: IntegrationFixture, in folder: URL) throws {
        for file in fixture.files {
            try TestRunner.assertEqual(
                try Data(contentsOf: folder.appendingPathComponent(file.path)), try fixture.bytes(for: file.path))
        }
    }

    private static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}
