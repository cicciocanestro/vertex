#if DEBUG
    import Darwin
    import Foundation
    @testable import VertexKit

    /// Drives `WatchFolderMonitor` directly, with injected import and trash
    /// handlers, so the windows the security hardening exists for can be forced
    /// deterministically instead of hoping for a race: a file replaced between
    /// the scan and the trash, a trash that fails, a candidate that is a symlink
    /// or not a regular file, and a watched folder that disappears.
    enum WatchFolderMonitorTests {
        static func runAll() {
            print("\n\u{001B}[1m[Suite: WatchFolderMonitorTests]\u{001B}[0m")

            TestRunner.run("Watch Folder: un file sostituito prima del Cestino non viene toccato") {
                let workspace = try IntegrationWorkspace()
                let inbox = try workspace.directory("toctou")
                let target = inbox.appendingPathComponent("v1.torrent")
                try Data("originale".utf8).write(to: target)

                let trashCalls = Locked(0)
                let replaced = Locked(false)
                let monitor = onMain {
                    WatchFolderMonitor(
                        settleInterval: 0.05,
                        retryInterval: 0.05,
                        importHandler: { url, _, complete in
                            // Atomic replace (what a browser download does):
                            // the staging file exists alongside the original,
                            // so its inode is guaranteed different even on
                            // filesystems that immediately recycle inodes.
                            if !replaced.value {
                                replaced.value = true
                                let staging = url.deletingLastPathComponent()
                                    .appendingPathComponent(".staging-\(UUID().uuidString).tmp")
                                try? Data("sostituto".utf8).write(to: staging)
                                _ = try? FileManager.default.replaceItem(
                                    at: url,
                                    withItemAt: staging,
                                    backupItemName: nil,
                                    options: [],
                                    resultingItemURL: nil
                                )
                            }
                            complete(.trashSource)
                        },
                        trashHandler: { _, _, _ in trashCalls.mutate { $0 += 1 } }
                    )
                }
                defer { onMain { monitor.stop() } }
                onMain { monitor.configure(enabled: true, path: inbox.path) }

                try waitUntil("il file viene sostituito durante l'import") { replaced.value }
                // Nothing to observe on success by design: assert the absence of the
                // side effect for a bounded window instead of sampling once.
                try TestsSupport.waitUntilStable(
                    "un file sostituito non deve mai raggiungere il Cestino"
                ) { trashCalls.value == 0 }
                try TestRunner.assertTrue(
                    FileManager.default.fileExists(atPath: target.path),
                    "Il file sostitutivo non deve essere rimosso"
                )
                try TestRunner.assertEqual(
                    try String(contentsOf: target, encoding: .utf8),
                    "sostituto",
                    "Il contenuto dell'attaccante deve restare intatto"
                )
            }

            TestRunner.run("Watch Folder: un Cestino fallito non perde il file e non riprova subito") {
                let workspace = try IntegrationWorkspace()
                let inbox = try workspace.directory("trash-fails")
                let target = inbox.appendingPathComponent("v1.torrent")
                try Data("contenuto".utf8).write(to: target)

                let imports = Locked(0)
                let trashCalls = Locked(0)
                let monitor = onMain {
                    WatchFolderMonitor(
                        settleInterval: 0.05,
                        retryInterval: 0.05,
                        importHandler: { _, _, complete in
                            imports.mutate { $0 += 1 }
                            complete(.trashSource)
                        },
                        trashHandler: { _, _, _ in
                            trashCalls.mutate { $0 += 1 }
                            throw CocoaError(.fileWriteNoPermission)
                        }
                    )
                }
                defer { onMain { monitor.stop() } }
                onMain { monitor.configure(enabled: true, path: inbox.path) }

                try waitUntil("primo tentativo di import") { imports.value == 1 && trashCalls.value >= 1 }
                try TestsSupport.waitUntilStable(
                    "un Cestino fallito non deve trasformarsi in un loop di tentativi",
                    duration: 0.8
                ) { imports.value == 1 }
                try TestRunner.assertTrue(
                    FileManager.default.fileExists(atPath: target.path),
                    "Se il Cestino fallisce il file resta nella cartella"
                )

                // A writer replaces the file the way a browser download does (write
                // then rename): the directory entry changes, so the monitor sees it.
                try Data("contenuto modificato".utf8).write(to: target, options: .atomic)
                onMain { monitor.triggerScan() }
                try waitUntil("un file modificato viene riprovato") { imports.value >= 2 }
            }

            TestRunner.run("Watch Folder: keepSource ignora il file finché non cambia") {
                let workspace = try IntegrationWorkspace()
                let inbox = try workspace.directory("keep-source")
                let target = inbox.appendingPathComponent("v1.torrent")
                try Data("contenuto".utf8).write(to: target)

                let imports = Locked(0)
                let monitor = onMain {
                    WatchFolderMonitor(
                        settleInterval: 0.05,
                        retryInterval: 0.05,
                        importHandler: { _, _, complete in
                            imports.mutate { $0 += 1 }
                            complete(.keepSourceAndIgnoreUntilModified)
                        },
                        trashHandler: { _, _, _ in }
                    )
                }
                defer { onMain { monitor.stop() } }
                onMain { monitor.configure(enabled: true, path: inbox.path) }

                try waitUntil("primo import del file tenuto") { imports.value == 1 }
                try TestsSupport.waitUntilStable(
                    "un file tenuto non deve essere reimportato a ogni scansione",
                    duration: 0.8
                ) { imports.value == 1 }

                try Data("contenuto v2".utf8).write(to: target, options: .atomic)
                onMain { monitor.triggerScan() }
                try waitUntil("la modifica riammette il file") { imports.value >= 2 }
            }

            TestRunner.run("Watch Folder: un file completato sul posto viene importato") {
                let workspace = try IntegrationWorkspace()
                let inbox = try workspace.directory("slow-copy")
                let empty = inbox.appendingPathComponent("vuoto.torrent")
                let partial = inbox.appendingPathComponent("parziale.torrent")
                try Data().write(to: empty)
                try Data("met".utf8).write(to: partial)

                let accepted = Locked<Set<String>>([])
                let rejected = Locked(0)
                let monitor = onMain {
                    WatchFolderMonitor(
                        settleInterval: 0.05,
                        retryInterval: 0.05,
                        importHandler: { url, data, complete in
                            if data == Data("completo".utf8) {
                                accepted.mutate { $0.insert(url.lastPathComponent) }
                            } else {
                                rejected.mutate { $0 += 1 }
                            }
                            complete(.keepSourceAndIgnoreUntilModified)
                        },
                        trashHandler: { _, _, _ in }
                    )
                }
                defer { onMain { monitor.stop() } }
                onMain { monitor.configure(enabled: true, path: inbox.path) }
                try waitUntil("il file parziale viene rifiutato") { rejected.value == 1 }

                // Written in place: the directory itself does not change, so the
                // monitor gets no event.
                for url in [empty, partial] {
                    let handle = try FileHandle(forWritingTo: url)
                    try handle.write(contentsOf: Data("completo".utf8))
                    try handle.close()
                }
                try waitUntil("i file completati vengono importati") {
                    accepted.value == ["vuoto.torrent", "parziale.torrent"]
                }
                try TestRunner.assertEqual(rejected.value, 1, "Il file parziale non va riproposto uguale")
            }

            TestRunner.run("Watch Folder: i candidati non regolari non vengono importati") {
                let workspace = try IntegrationWorkspace()
                let inbox = try workspace.directory("candidates")

                try FileManager.default.createSymbolicLink(
                    at: inbox.appendingPathComponent("link.torrent"),
                    withDestinationURL: IntegrationFixture.v1.torrentURL
                )
                try FileManager.default.createDirectory(
                    at: inbox.appendingPathComponent("cartella.torrent"),
                    withIntermediateDirectories: true
                )
                try Data().write(to: inbox.appendingPathComponent("vuoto.torrent"))
                let big = inbox.appendingPathComponent("enorme.torrent")
                FileManager.default.createFile(atPath: big.path, contents: nil)
                let bigHandle = try FileHandle(forWritingTo: big)
                try bigHandle.truncate(atOffset: 10 * 1024 * 1024 + 1)
                try bigHandle.close()
                try Data("non e un torrent".utf8).write(to: inbox.appendingPathComponent("readme.txt"))
                let valid = inbox.appendingPathComponent("valido.torrent")
                try FileManager.default.copyItem(at: IntegrationFixture.v1.torrentURL, to: valid)

                let imported = Locked([String]())
                let monitor = onMain {
                    WatchFolderMonitor(
                        settleInterval: 0.05,
                        retryInterval: 0.05,
                        importHandler: { url, data, complete in
                            imported.mutate { $0.append("\(url.lastPathComponent):\(data.count)") }
                            complete(.keepSourceAndIgnoreUntilModified)
                        },
                        trashHandler: { _, _, _ in }
                    )
                }
                defer { onMain { monitor.stop() } }
                onMain { monitor.configure(enabled: true, path: inbox.path) }

                try waitUntil("import del solo candidato valido") { imported.value.count == 1 }
                try TestsSupport.waitUntilStable(
                    "nessun altro file della cartella deve essere importato",
                    duration: 0.6
                ) { imported.value.count == 1 }
                try TestRunner.assertEqual(imported.value.first?.hasPrefix("valido.torrent:"), true)
                try TestRunner.assertTrue(
                    FileManager.default.fileExists(atPath: inbox.appendingPathComponent("link.torrent").path),
                    "Un symlink non va importato né rimosso"
                )
                try TestRunner.assertTrue(
                    FileManager.default.fileExists(atPath: big.path),
                    "Un file oltre il limite non va toccato"
                )
            }

            TestRunner.run("Watch Folder: la verifica del Cestino ripristina una sostituzione") {
                let workspace = try IntegrationWorkspace()
                let inbox = try workspace.directory("verify")
                let source = inbox.appendingPathComponent("verifica.torrent")
                try Data("contenuto reale".utf8).write(to: source)
                let trashRoot = Preferences.appSupportDirectory.appendingPathComponent(".Trash", isDirectory: true)
                try? FileManager.default.removeItem(at: trashRoot)
                defer { try? FileManager.default.removeItem(at: trashRoot) }

                let signature = try signatureOf(source)
                // The file the app read is not the file that reached the trash.
                var threw = false
                do {
                    try WatchFolderMonitor.defaultTrashFile(
                        at: source,
                        expectedSignature: signature,
                        expectedContents: Data("altro contenuto".utf8)
                    )
                } catch {
                    threw = true
                }
                try TestRunner.assertTrue(threw, "Contenuto diverso: il Cestino deve fallire")
                try TestRunner.assertTrue(
                    FileManager.default.fileExists(atPath: source.path),
                    "Una sostituzione imprevista va ripristinata al suo posto"
                )
                let afterFailure = (try? FileManager.default.contentsOfDirectory(atPath: trashRoot.path)) ?? []
                try TestRunner.assertEqual(afterFailure.count, 0, "Nessun file deve restare nel Cestino")

                // With the correct expectation the same file is trashed normally.
                try WatchFolderMonitor.defaultTrashFile(
                    at: source,
                    expectedSignature: signature,
                    expectedContents: Data("contenuto reale".utf8)
                )
                try TestRunner.assertFalse(
                    FileManager.default.fileExists(atPath: source.path),
                    "Dopo un Cestino riuscito il file non è più nella cartella"
                )
                let trashed = (try? FileManager.default.contentsOfDirectory(atPath: trashRoot.path)) ?? []
                try TestRunner.assertEqual(trashed, ["verifica.torrent"])
            }

            TestRunner.run("Watch Folder: nomi uguali nel Cestino isolato non si sovrascrivono") {
                let workspace = try IntegrationWorkspace()
                let first = try workspace.directory("dup-one")
                let second = try workspace.directory("dup-two")
                let trashRoot = Preferences.appSupportDirectory.appendingPathComponent(".Trash", isDirectory: true)
                try? FileManager.default.removeItem(at: trashRoot)
                defer { try? FileManager.default.removeItem(at: trashRoot) }

                for (folder, contents) in [(first, "primo"), (second, "secondo")] {
                    let url = folder.appendingPathComponent("dup.torrent")
                    try Data(contents.utf8).write(to: url)
                    try WatchFolderMonitor.defaultTrashFile(
                        at: url,
                        expectedSignature: try signatureOf(url),
                        expectedContents: Data(contents.utf8)
                    )
                }

                let trashed = ((try? FileManager.default.contentsOfDirectory(atPath: trashRoot.path)) ?? []).sorted()
                try TestRunner.assertEqual(
                    trashed,
                    ["dup-2.torrent", "dup.torrent"],
                    "Il secondo file con lo stesso nome non deve sovrascrivere il primo"
                )
            }

            TestRunner.run("Watch Folder: disabilitato, fermato e cartella ricreata") {
                let workspace = try IntegrationWorkspace()
                let inbox = workspace.root.appendingPathComponent("lifecycle", isDirectory: true)
                try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
                let target = inbox.appendingPathComponent("v1.torrent")
                try Data("contenuto".utf8).write(to: target)

                let imports = Locked(0)
                let monitor = onMain {
                    WatchFolderMonitor(
                        settleInterval: 0.05,
                        retryInterval: 0.05,
                        importHandler: { _, _, complete in
                            imports.mutate { $0 += 1 }
                            complete(.keepSourceAndIgnoreUntilModified)
                        },
                        trashHandler: { _, _, _ in }
                    )
                }
                defer { onMain { monitor.stop() } }

                // Disabled: a scan is a no-op.
                onMain { monitor.configure(enabled: false, path: inbox.path) }
                onMain { monitor.triggerScan() }
                try TestsSupport.waitUntilStable(
                    "con la cartella monitorata disattivata non si importa nulla",
                    duration: 0.4
                ) { imports.value == 0 }

                // Enabling twice with the same values must not restart anything.
                onMain { monitor.configure(enabled: true, path: inbox.path) }
                try waitUntil("import dopo l'attivazione") { imports.value == 1 }
                onMain { monitor.configure(enabled: true, path: inbox.path) }
                try TestsSupport.waitUntilStable(
                    "riconfigurare gli stessi valori non deve reimportare",
                    duration: 0.4
                ) { imports.value == 1 }

                // The folder disappears: the source is torn down and a retry timer
                // waits for it to come back.
                try FileManager.default.removeItem(at: inbox)
                try TestsSupport.waitUntilStable("la cartella rimossa non fa danni", duration: 0.4) {
                    imports.value == 1
                }
                try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
                try Data("tornato".utf8).write(to: target)
                try waitUntil("dopo la ricreazione la cartella torna monitorata", timeout: 8) {
                    imports.value >= 2
                }

                // stop() detaches everything.
                onMain { monitor.stop() }
                try Data("dopo lo stop".utf8).write(to: target, options: .atomic)
                onMain { monitor.triggerScan() }
                let afterStop = imports.value
                try TestsSupport.waitUntilStable(
                    "dopo stop() non si importa più nulla",
                    duration: 0.4
                ) { imports.value == afterStop }
            }
        }

        private static func signatureOf(_ url: URL) throws -> WatchFolderMonitor.FileSignature {
            var info = stat()
            guard Darwin.lstat(url.path, &info) == 0 else {
                throw IntegrationTestError.io("lstat fallita su \(url.path)")
            }
            return WatchFolderMonitor.FileSignature(
                dev: info.st_dev,
                ino: info.st_ino,
                size: Int64(info.st_size),
                mtimeSec: Int(info.st_mtimespec.tv_sec),
                mtimeNsec: Int(info.st_mtimespec.tv_nsec)
            )
        }

        // MARK: - Helpers

        private static func waitUntil(
            _ description: String,
            timeout: TimeInterval = 5,
            _ condition: () -> Bool
        ) throws {
            try TestsSupport.waitFor(description, timeout: timeout) {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                return condition()
            }
        }
    }

    /// Small lock-protected box: the monitor's queues and the main actor both read
    /// these counters.
    final class Locked<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: T

        init(_ value: T) {
            storage = value
        }

        var value: T {
            get {
                lock.lock()
                defer { lock.unlock() }
                return storage
            }
            set {
                lock.lock()
                storage = newValue
                lock.unlock()
            }
        }

        func mutate(_ body: (inout T) -> Void) {
            lock.lock()
            body(&storage)
            lock.unlock()
        }
    }
#endif
