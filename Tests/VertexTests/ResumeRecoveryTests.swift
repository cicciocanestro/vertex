import CTorrent
import CryptoKit
import Foundation
import VertexKit

/// Resume files that used to be lost or rewritten at startup: valid files above
/// the old 10 MiB cap and torrents whose download folder is unreachable.
enum ResumeRecoveryTests {
    static func runAll() {
        print("\n\u{001B}[1m[Suite: ResumeRecoveryTests]\u{001B}[0m")

        TestRunner.run("Resume: un file valido oltre 10 MiB viene caricato") {
            let workspace = try IntegrationWorkspace()
            defer { workspace.cleanup() }
            let resumeFile = try makeResumeFile(in: workspace)
            try padResumeFile(resumeFile)

            let session = try openSession(workspace)
            defer { session.close() }
            let snapshot = try session.snapshot()
            try TestRunner.assertEqual(snapshot.torrents.count, 1, "Un resume v2 grande non deve sparire")
            try TestRunner.assertTrue(snapshot.alertErrors.isEmpty)
            try TestRunner.assertFalse(
                FileManager.default.fileExists(atPath: resumeFile.path + ".bad"),
                "Un resume valido non deve finire in quarantena"
            )
        }

        TestRunner.run("Resume: un file scartato solo per dimensione viene recuperato") {
            let workspace = try IntegrationWorkspace()
            defer { workspace.cleanup() }
            let resumeFile = try makeResumeFile(in: workspace)
            try padResumeFile(resumeFile)
            let bad = URL(fileURLWithPath: resumeFile.path + ".bad")
            try FileManager.default.moveItem(at: resumeFile, to: bad)

            let session = try openSession(workspace)
            defer { session.close() }
            try TestRunner.assertEqual(try session.snapshot().torrents.count, 1)
            try TestRunner.assertTrue(FileManager.default.fileExists(atPath: resumeFile.path))
            try TestRunner.assertFalse(FileManager.default.fileExists(atPath: bad.path))

            // Removing the torrent must also forget any quarantined copy, or the
            // next start would bring it back.
            try Data(count: 11 * 1024 * 1024).write(to: bad)
            let id = try TestRunner.assertNotNil(try session.snapshot().torrents.first?.id)
            try session.control(torrentID: id, action: "remove")
            try TestRunner.assertFalse(FileManager.default.fileExists(atPath: bad.path))
        }

        TestRunner.run("Resume: un file corrotto va in quarantena con un avviso") {
            let workspace = try IntegrationWorkspace()
            defer { workspace.cleanup() }
            let resumeDirectory = try workspace.directory("resume")
            let broken = resumeDirectory.appendingPathComponent("broken.resume")
            try Data("non è un resume".utf8).write(to: broken)

            let session = try openSession(workspace)
            defer { session.close() }
            let alerts = try session.snapshot().alertErrors
            try TestRunner.assertEqual(alerts.count, 1, "La quarantena non deve essere silenziosa")
            try TestRunner.assertTrue(alerts.first?.contains("broken.resume.bad") == true)
            try TestRunner.assertTrue(FileManager.default.fileExists(atPath: broken.path + ".bad"))
        }

        TestRunner.run("Resume: disco assente, il torrent attende e torna nella sua cartella") {
            let workspace = try IntegrationWorkspace()
            defer { workspace.cleanup() }
            let volumes = try workspace.directory("volumes")
            let disk = volumes.appendingPathComponent("disk", isDirectory: true)
            let unplugged = workspace.root.appendingPathComponent("unplugged", isDirectory: true)
            let destination = disk.appendingPathComponent("dl", isDirectory: true)
            let resumeFile = try makeResumeFile(in: workspace, savePath: destination.path)
            let original = try Data(contentsOf: resumeFile)

            // Like /Volumes: the mount point is gone and cannot be recreated.
            try FileManager.default.moveItem(at: disk, to: unplugged)
            try setPermissions(0o555, volumes)
            defer { try? setPermissions(0o755, volumes) }

            let offline = try openSession(workspace)
            let snapshot = try offline.snapshot()
            offline.close()
            try TestRunner.assertEqual(snapshot.torrents.count, 0, "Non va spostato nella cartella predefinita")
            try TestRunner.assertEqual(snapshot.waitingTorrents.map(\.savePath), [destination.path])
            try TestRunner.assertEqual(try Data(contentsOf: resumeFile), original, "Il .resume resta intatto")

            let session = try openSession(workspace)
            defer { session.close() }
            try TestRunner.assertEqual(try session.snapshot().waitingTorrents.count, 1)
            try setPermissions(0o755, volumes)
            try FileManager.default.moveItem(at: unplugged, to: disk)
            try TestsSupport.waitFor("torrent caricato al ritorno del disco", timeout: 15) {
                try session.snapshot().torrents.count == 1
            }
            let restored = try session.snapshot()
            try TestRunner.assertEqual(restored.torrents.first?.savePath, destination.path)
            try TestRunner.assertTrue(restored.waitingTorrents.isEmpty)
        }

        TestRunner.run("Resume: riaggiungere un torrent in attesa sceglie la nuova cartella") {
            let workspace = try IntegrationWorkspace()
            defer { workspace.cleanup() }
            let volumes = try workspace.directory("volumes")
            let disk = volumes.appendingPathComponent("disk", isDirectory: true)
            _ = try makeResumeFile(in: workspace, savePath: disk.path)
            try FileManager.default.removeItem(at: disk)
            try setPermissions(0o555, volumes)
            defer { try? setPermissions(0o755, volumes) }

            let session = try openSession(workspace)
            defer { session.close() }
            try TestRunner.assertEqual(try session.snapshot().waitingTorrents.count, 1)
            try session.addTorrentFile(
                IntegrationFixture.v1.torrentURL.path,
                savePath: session.downloadDirectory.path,
                paused: true
            )
            let snapshot = try session.snapshot()
            try TestRunner.assertEqual(snapshot.torrents.first?.savePath, session.downloadDirectory.path)
            try TestRunner.assertTrue(snapshot.waitingTorrents.isEmpty, "L'attesa finisce con la nuova aggiunta")
        }

        TestRunner.run("Snapshot: un torrent ibrido espone anche l'id v1") {
            let workspace = try IntegrationWorkspace()
            defer { workspace.cleanup() }
            // Single 16 KiB block: its SHA-256 is the whole v2 merkle tree.
            let payload = Data(repeating: 7, count: 16_384)
            var info = Data("d9:file treed5:h.bind0:d6:lengthi16384e11:pieces root32:".utf8)
            info.append(contentsOf: SHA256.hash(data: payload))
            info.append(Data("eee6:lengthi16384e12:meta versioni2e4:name5:h.bin".utf8))
            info.append(Data("12:piece lengthi16384e6:pieces20:".utf8))
            info.append(contentsOf: Insecure.SHA1.hash(data: payload))
            info.append(UInt8(ascii: "e"))
            let file = workspace.root.appendingPathComponent("hybrid.torrent")
            try (Data("d4:info".utf8) + info + Data("12:piece layersdee".utf8)).write(to: file)

            func hex(_ bytes: some Sequence<UInt8>) -> String {
                bytes.map { String(format: "%02x", $0) }.joined()
            }
            let session = try openSession(workspace)
            defer { session.close() }
            try session.addTorrentFile(file.path, savePath: session.downloadDirectory.path, paused: true)
            let torrent = try TestRunner.assertNotNil(try session.snapshot().torrents.first)
            try TestRunner.assertEqual(torrent.id, hex(SHA256.hash(data: info).prefix(20)))
            try TestRunner.assertEqual(torrent.v1ID, Optional(hex(Insecure.SHA1.hash(data: info))))
        }
    }

    // MARK: - Helpers

    private static func openSession(_ workspace: IntegrationWorkspace) throws -> BridgeSession {
        try BridgeSession(
            downloadDirectory: try workspace.directory("downloads"),
            resumeDirectory: try workspace.directory("resume"),
            port: try TestsSupport.freeTCPPort()
        )
    }

    /// Adds the v1 fixture, closes the session and returns its resume file.
    private static func makeResumeFile(
        in workspace: IntegrationWorkspace,
        savePath: String? = nil
    ) throws -> URL {
        let session = try openSession(workspace)
        defer { session.close() }
        try session.addTorrentFile(
            IntegrationFixture.v1.torrentURL.path,
            savePath: savePath ?? session.downloadDirectory.path,
            paused: true
        )
        let id = try session.waitForTorrent(IntegrationFixture.v1.rootName).id
        session.close()
        let file = session.resumeDirectory.appendingPathComponent("\(id).resume")
        try TestRunner.assertTrue(FileManager.default.fileExists(atPath: file.path))
        return file
    }

    /// Grows a resume file past 10 MiB with an extra bencoded key, the way the
    /// v2 hash trees do, while keeping it valid.
    private static func padResumeFile(_ url: URL) throws {
        var data = try Data(contentsOf: url)
        try TestRunner.assertEqual(data.last, UInt8(ascii: "e"))
        data.removeLast()
        let size = 11 * 1024 * 1024
        data.append(Data("9:zzpadding\(size):".utf8))
        data.append(Data(count: size))
        data.append(UInt8(ascii: "e"))
        try data.write(to: url)
    }

    private static func setPermissions(_ mode: Int, _ url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }
}
