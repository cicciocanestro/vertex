import Darwin
import Foundation
import VertexKit

enum ProxyPasswordStorageTests {
    private static func restoreEnv(_ key: String, _ previous: String?) {
        if let previous {
            previous.withCString { _ = setenv(key, $0, 1) }
        } else {
            unsetenv(key)
        }
    }

    static func runAll() {
        print("\n\u{001B}[1m[Suite: ProxyPasswordStorageTests]\u{001B}[0m")

        TestRunner.run("PendingProxyPassword: la modifica non ancora salvata viene persistita all'uscita") {
            try onMain {
                PendingProxyPassword.reset()
                defer { PendingProxyPassword.reset() }

                var saved: [String] = []
                // Nothing typed: nothing to write, and the quit is not blocked.
                try TestRunner.assertTrue(
                    PendingProxyPassword.flushForTermination {
                        saved.append($0)
                        return true
                    })
                try TestRunner.assertEqual(saved, [])

                // Two keystrokes; the save of the older one finishing must not
                // forget the newer edit.
                PendingProxyPassword.record("abc")
                PendingProxyPassword.record("abcd")
                PendingProxyPassword.clear(ifStill: "abc")
                try TestRunner.assertEqual(PendingProxyPassword.value, "abcd")

                try TestRunner.assertTrue(
                    PendingProxyPassword.flushForTermination {
                        saved.append($0)
                        return true
                    })
                try TestRunner.assertEqual(saved, ["abcd"])
                try TestRunner.assertNil(PendingProxyPassword.value)

                // A failed write stays pending instead of being dropped.
                PendingProxyPassword.record("x")
                try TestRunner.assertFalse(PendingProxyPassword.flushForTermination { _ in false })
                try TestRunner.assertEqual(PendingProxyPassword.value, "x")

                // Clearing the password is an edit too: the empty string is saved.
                PendingProxyPassword.record("")
                try TestRunner.assertTrue(
                    PendingProxyPassword.flushForTermination {
                        saved.append($0)
                        return true
                    })
                try TestRunner.assertEqual(saved, ["abcd", ""])
                try TestRunner.assertNil(PendingProxyPassword.value)

                // Once the normal save has finished there is nothing left to do.
                PendingProxyPassword.record("done")
                PendingProxyPassword.clear(ifStill: "done")
                try TestRunner.assertTrue(
                    PendingProxyPassword.flushForTermination {
                        saved.append($0)
                        return true
                    })
                try TestRunner.assertEqual(saved, ["abcd", ""])
            }
        }

        TestRunner.run("ProxyPassword: file 0600 selezionato dalla preferenza") {
            let defaults = Preferences.userDefaults
            let previous = defaults.object(forKey: PrefKey.proxyPasswordInFile)
            let prevPasswordFile = getenv("VERTEX_PROXY_PASSWORD_FILE").map { String(cString: $0) }
            let workspace = try IntegrationWorkspace()
            defer {
                workspace.cleanup()
                if let previous {
                    defaults.set(previous, forKey: PrefKey.proxyPasswordInFile)
                } else {
                    defaults.removeObject(forKey: PrefKey.proxyPasswordInFile)
                }
                restoreEnv("VERTEX_PROXY_PASSWORD_FILE", prevPasswordFile)
            }

            let file = workspace.root.appendingPathComponent("proxy-password")
            file.path.withCString { path in
                _ = setenv("VERTEX_PROXY_PASSWORD_FILE", path, 1)
            }
            defaults.set(true, forKey: PrefKey.proxyPasswordInFile)

            try TestRunner.assertTrue(ProxyPasswordStore.write("s3cret"))
            switch ProxyPasswordStore.read() {
            case .success(let value):
                try TestRunner.assertEqual(value, "s3cret")
            case .failure:
                try TestRunner.assertTrue(false, "La lettura dal file deve riuscire")
            }

            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
            try TestRunner.assertEqual(
                permissions & 0o777,
                0o600,
                "Il file della password deve essere leggibile solo dal proprietario"
            )

            try TestRunner.assertTrue(ProxyPasswordStore.write(""))
            try TestRunner.assertFalse(
                FileManager.default.fileExists(atPath: file.path),
                "Una password vuota deve rimuovere il file"
            )
        }

        TestRunner.run("ProxyPassword: file esistente troppo permissivo riportato a 0600 alla lettura") {
            let defaults = Preferences.userDefaults
            let previous = defaults.object(forKey: PrefKey.proxyPasswordInFile)
            let prevPasswordFile = getenv("VERTEX_PROXY_PASSWORD_FILE").map { String(cString: $0) }
            let workspace = try IntegrationWorkspace()
            defer {
                workspace.cleanup()
                if let previous {
                    defaults.set(previous, forKey: PrefKey.proxyPasswordInFile)
                } else {
                    defaults.removeObject(forKey: PrefKey.proxyPasswordInFile)
                }
                restoreEnv("VERTEX_PROXY_PASSWORD_FILE", prevPasswordFile)
            }

            let file = workspace.root.appendingPathComponent("proxy-password")
            file.path.withCString { path in
                _ = setenv("VERTEX_PROXY_PASSWORD_FILE", path, 1)
            }
            defaults.set(true, forKey: PrefKey.proxyPasswordInFile)

            try Data("legacy".utf8).write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)

            switch ProxyPasswordStore.read() {
            case .success(let value):
                try TestRunner.assertEqual(value, "legacy")
            case .failure:
                try TestRunner.assertTrue(false, "La lettura dal file deve riuscire")
            }

            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
            try TestRunner.assertEqual(
                permissions & 0o777,
                0o600,
                "Un file leggibile da gruppo o altri deve essere ristretto a 0600"
            )
        }

        TestRunner.run("ProxyPassword: scrittura senza residui temporanei e con cartella 0700") {
            let defaults = Preferences.userDefaults
            let previous = defaults.object(forKey: PrefKey.proxyPasswordInFile)
            let prevPasswordFile = getenv("VERTEX_PROXY_PASSWORD_FILE").map { String(cString: $0) }
            let workspace = try IntegrationWorkspace()
            defer {
                workspace.cleanup()
                if let previous {
                    defaults.set(previous, forKey: PrefKey.proxyPasswordInFile)
                } else {
                    defaults.removeObject(forKey: PrefKey.proxyPasswordInFile)
                }
                restoreEnv("VERTEX_PROXY_PASSWORD_FILE", prevPasswordFile)
            }

            let folder = workspace.root.appendingPathComponent("existing-support")
            let file = folder.appendingPathComponent("proxy-password")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            file.path.withCString { path in
                _ = setenv("VERTEX_PROXY_PASSWORD_FILE", path, 1)
            }
            defaults.set(true, forKey: PrefKey.proxyPasswordInFile)

            try TestRunner.assertTrue(ProxyPasswordStore.write("first"))
            try TestRunner.assertTrue(ProxyPasswordStore.write("second"))

            let entries = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            try TestRunner.assertEqual(entries, ["proxy-password"], "Nessun file temporaneo deve restare")

            let attributes = try FileManager.default.attributesOfItem(atPath: folder.path)
            let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
            try TestRunner.assertEqual(
                permissions & 0o777,
                0o700,
                "Anche una cartella preesistente deve essere ristretta a 0700"
            )
            switch ProxyPasswordStore.read() {
            case .success(let value):
                try TestRunner.assertEqual(value, "second")
            case .failure:
                try TestRunner.assertTrue(false, "La lettura dal file deve riuscire")
            }
        }

        TestRunner.run("ProxyPassword: un symlink non viene letto né chmodato") {
            let defaults = Preferences.userDefaults
            let previous = defaults.object(forKey: PrefKey.proxyPasswordInFile)
            let prevPasswordFile = getenv("VERTEX_PROXY_PASSWORD_FILE").map { String(cString: $0) }
            let workspace = try IntegrationWorkspace()
            defer {
                workspace.cleanup()
                if let previous {
                    defaults.set(previous, forKey: PrefKey.proxyPasswordInFile)
                } else {
                    defaults.removeObject(forKey: PrefKey.proxyPasswordInFile)
                }
                restoreEnv("VERTEX_PROXY_PASSWORD_FILE", prevPasswordFile)
            }

            let target = workspace.root.appendingPathComponent("target.txt")
            let link = workspace.root.appendingPathComponent("proxy-password")
            try Data("not-a-password".utf8).write(to: target)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: target.path)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
            link.path.withCString { path in
                _ = setenv("VERTEX_PROXY_PASSWORD_FILE", path, 1)
            }
            defaults.set(true, forKey: PrefKey.proxyPasswordInFile)

            switch ProxyPasswordStore.read() {
            case .success(let value):
                try TestRunner.assertEqual(value, nil, "Un symlink non è un file di password")
            case .failure:
                try TestRunner.assertTrue(false, "Un symlink deve essere ignorato, non letto")
            }

            let targetAttributes = try FileManager.default.attributesOfItem(atPath: target.path)
            let targetPermissions = (targetAttributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
            try TestRunner.assertEqual(
                targetPermissions & 0o777,
                0o644,
                "Il file puntato non deve essere chmodato"
            )

            try TestRunner.assertTrue(ProxyPasswordStore.write("replacement"))
            let replaced = try FileManager.default.attributesOfItem(atPath: link.path)
            try TestRunner.assertEqual(replaced[.type] as? FileAttributeType, .typeRegular)
            let replacedPermissions = (replaced[.posixPermissions] as? NSNumber)?.intValue ?? 0
            try TestRunner.assertEqual(replacedPermissions & 0o777, 0o600)
            try TestRunner.assertEqual(
                try String(contentsOf: target, encoding: .utf8),
                "not-a-password",
                "Il file puntato deve restare intatto"
            )
        }

        TestRunner.run("ProxyPassword: Portachiavi disattivato nel runner") {
            let defaults = Preferences.userDefaults
            let previous = defaults.object(forKey: PrefKey.proxyPasswordInFile)
            defer {
                if let previous {
                    defaults.set(previous, forKey: PrefKey.proxyPasswordInFile)
                } else {
                    defaults.removeObject(forKey: PrefKey.proxyPasswordInFile)
                }
            }
            defaults.set(false, forKey: PrefKey.proxyPasswordInFile)

            switch ProxyPasswordStore.read() {
            case .failure(.disabled):
                break
            default:
                try TestRunner.assertTrue(
                    false,
                    "Con il Portachiavi disattivato la lettura deve riportare .disabled"
                )
            }
        }

        #if DEBUG
            TestRunner.run("ProxyPassword: migrazione con cache fredda e isolamento VERTEX_DATA_DIR") {
                let defaults = Preferences.userDefaults
                let previous = defaults.object(forKey: PrefKey.proxyPasswordInFile)
                let prevPasswordFile = getenv("VERTEX_PROXY_PASSWORD_FILE").map { String(cString: $0) }
                let prevDataDir = getenv("VERTEX_DATA_DIR").map { String(cString: $0) }
                let workspace = try IntegrationWorkspace()
                defer {
                    workspace.cleanup()
                    if let previous {
                        defaults.set(previous, forKey: PrefKey.proxyPasswordInFile)
                    } else {
                        defaults.removeObject(forKey: PrefKey.proxyPasswordInFile)
                    }
                    restoreEnv("VERTEX_PROXY_PASSWORD_FILE", prevPasswordFile)
                    restoreEnv("VERTEX_DATA_DIR", prevDataDir)
                }

                let dataDir = try workspace.directory("isolated-support")
                unsetenv("VERTEX_PROXY_PASSWORD_FILE")
                dataDir.path.withCString { _ = setenv("VERTEX_DATA_DIR", $0, 1) }
                defaults.set(true, forKey: PrefKey.proxyPasswordInFile)

                let defaultFile = dataDir.appendingPathComponent("proxy-password")
                try TestRunner.assertTrue(Preferences.setProxyPassword("keep-me"))
                try TestRunner.assertTrue(
                    FileManager.default.fileExists(atPath: defaultFile.path),
                    "Senza VERTEX_PROXY_PASSWORD_FILE il file deve risiedere in VERTEX_DATA_DIR"
                )
                try TestRunner.assertEqual(Preferences.proxyPassword, "keep-me")

                // Simulate cold cache before migrating file -> Keychain (Keychain is disabled in tests):
                // the source file must be read inside ioQueue and preserved when Keychain write fails.
                Preferences.resetProxyPasswordCacheForTesting()
                try TestRunner.assertFalse(Preferences.isProxyPasswordCacheLoaded)
                let migratedToKeychain = Preferences.migrateProxyPasswordStorage(toFile: false, value: "")
                try TestRunner.assertFalse(
                    migratedToKeychain,
                    "La migrazione verso Portachiavi disattivato deve fallire"
                )
                try TestRunner.assertEqual(
                    try String(contentsOf: defaultFile, encoding: .utf8),
                    "keep-me",
                    "Una migrazione fallita non deve cancellare il file sorgente"
                )

                // Simulate cold cache before migrating Keychain -> file when Keychain read fails:
                // must abort without creating or overwriting the target file.
                let targetFile = workspace.root.appendingPathComponent("should-not-exist")
                targetFile.path.withCString { _ = setenv("VERTEX_PROXY_PASSWORD_FILE", $0, 1) }
                Preferences.resetProxyPasswordCacheForTesting()
                let migratedToFile = Preferences.migrateProxyPasswordStorage(toFile: true, value: "")
                try TestRunner.assertFalse(
                    migratedToFile,
                    "La migrazione da Portachiavi illeggibile con cache fredda deve fallire"
                )
                try TestRunner.assertFalse(
                    FileManager.default.fileExists(atPath: targetFile.path),
                    "Nessun file deve essere scritto quando la sorgente fallisce"
                )

                // If the user already typed a new in-memory override while the cache
                // is still cold, migrating Keychain -> file must preserve that override
                // instead of overwriting or aborting on the unreadable source backend.
                Preferences.resetProxyPasswordCacheForTesting()
                Preferences.updateCachedProxyPassword("typed-before-flush")
                defaults.set(true, forKey: PrefKey.proxyPasswordInFile)
                let migratedWithOverride = Preferences.migrateProxyPasswordStorage(
                    toFile: true,
                    value: "typed-before-flush"
                )
                try TestRunner.assertTrue(
                    migratedWithOverride,
                    "La migrazione con override utente in cache deve salvare la password digitata"
                )
                try TestRunner.assertEqual(
                    try String(contentsOf: targetFile, encoding: .utf8),
                    "typed-before-flush"
                )
            }

            runFileBackendHardeningTests()
            runKeychainMigrationTests()
        #endif
    }

    #if DEBUG
        /// Runs `body` with a temporary password file and the file backend selected,
        /// restoring the preference, the environment and the in-memory cache afterwards.
        private static func withTemporaryPasswordFile(
            _ body: (URL, IntegrationWorkspace) throws -> Void
        ) throws {
            let defaults = Preferences.userDefaults
            let previous = defaults.object(forKey: PrefKey.proxyPasswordInFile)
            let prevPasswordFile = getenv("VERTEX_PROXY_PASSWORD_FILE").map { String(cString: $0) }
            let workspace = try IntegrationWorkspace()
            defer {
                workspace.cleanup()
                if let previous {
                    defaults.set(previous, forKey: PrefKey.proxyPasswordInFile)
                } else {
                    defaults.removeObject(forKey: PrefKey.proxyPasswordInFile)
                }
                restoreEnv("VERTEX_PROXY_PASSWORD_FILE", prevPasswordFile)
                Preferences.resetProxyPasswordCacheForTesting()
            }

            let file = workspace.root.appendingPathComponent("proxy-password")
            file.path.withCString { path in
                _ = setenv("VERTEX_PROXY_PASSWORD_FILE", path, 1)
            }
            defaults.set(true, forKey: PrefKey.proxyPasswordInFile)
            try body(file, workspace)
        }

        private static func runFileBackendHardeningTests() {
            TestRunner.run("ProxyPassword: file oltre il limite di 64 KiB rifiutato") {
                try withTemporaryPasswordFile { file, _ in
                    try Data(repeating: 0x61, count: 64 * 1024 + 1).write(to: file)
                    switch ProxyPasswordStore.read() {
                    case .failure(.unavailable):
                        break
                    default:
                        try TestRunner.assertTrue(false, "Un file troppo grande deve fallire la lettura")
                    }
                }
            }

            TestRunner.run("ProxyPassword: un percorso che non è un file regolare viene rifiutato") {
                try withTemporaryPasswordFile { file, _ in
                    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
                    switch ProxyPasswordStore.read() {
                    case .failure(.unavailable):
                        break
                    default:
                        try TestRunner.assertTrue(false, "Una cartella al posto del file non è una password")
                    }
                }
            }

            TestRunner.run("ProxyPassword: cartella mancante letta come assenza di password") {
                try withTemporaryPasswordFile { _, workspace in
                    let nested =
                        workspace.root
                        .appendingPathComponent("missing", isDirectory: true)
                        .appendingPathComponent("proxy-password")
                    nested.path.withCString { path in
                        _ = setenv("VERTEX_PROXY_PASSWORD_FILE", path, 1)
                    }
                    switch ProxyPasswordStore.read() {
                    case .success(let value):
                        try TestRunner.assertNil(value, "Una cartella assente non è un errore")
                    case .failure:
                        try TestRunner.assertTrue(false, "ENOENT deve essere trattato come assenza")
                    }
                }
            }

            TestRunner.run("ProxyPassword: un file illeggibile è un errore, non un'assenza") {
                try withTemporaryPasswordFile { file, _ in
                    try Data("hidden".utf8).write(to: file)
                    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
                    defer {
                        try? FileManager.default.setAttributes(
                            [.posixPermissions: 0o600],
                            ofItemAtPath: file.path
                        )
                    }
                    switch ProxyPasswordStore.read() {
                    case .failure(.unavailable):
                        break
                    default:
                        try TestRunner.assertTrue(false, "EACCES deve essere riportato come errore")
                    }
                }
            }

            TestRunner.run("ProxyPassword: scrittura fallita quando il percorso non è una cartella") {
                try withTemporaryPasswordFile { _, workspace in
                    let blocker = workspace.root.appendingPathComponent("blocker")
                    try Data("not-a-folder".utf8).write(to: blocker)
                    let file = blocker.appendingPathComponent("proxy-password")
                    file.path.withCString { path in
                        _ = setenv("VERTEX_PROXY_PASSWORD_FILE", path, 1)
                    }
                    try TestRunner.assertFalse(
                        ProxyPasswordStore.write("s3cret"),
                        "Una scrittura impossibile deve essere riportata, non inghiottita"
                    )
                }
            }

            TestRunner.run("ProxyPassword: un override vuoto ricade sulla cartella applicativa") {
                "".withCString { path in
                    _ = setenv("VERTEX_PROXY_PASSWORD_FILE", path, 1)
                }
                defer { unsetenv("VERTEX_PROXY_PASSWORD_FILE") }
                let expected = Preferences.appSupportDirectory.appendingPathComponent("proxy-password")
                try TestRunner.assertEqual(
                    ProxyPasswordStore.fileURL.path,
                    expected.path,
                    "Un override vuoto non deve produrre un percorso relativo"
                )
            }
        }

        private static func runKeychainMigrationTests() {
            TestRunner.run("ProxyPassword: migrazione file → Portachiavi sposta il valore") {
                let fake = FakeKeychainBackend()
                Keychain.useBackendForTesting(fake.backend)
                Keychain.setEnabledForTesting(true)
                defer {
                    Keychain.useBackendForTesting(nil)
                    Keychain.setEnabledForTesting(nil)
                }

                try withTemporaryPasswordFile { file, _ in
                    try TestRunner.assertTrue(ProxyPasswordStore.write("migrated"))
                    Preferences.resetProxyPasswordCacheForTesting()

                    try TestRunner.assertTrue(
                        Preferences.migrateProxyPasswordStorage(toFile: false, value: "")
                    )
                    try TestRunner.assertEqual(fake.stored, Data("migrated".utf8))
                    try TestRunner.assertFalse(
                        FileManager.default.fileExists(atPath: file.path),
                        "Dopo una migrazione riuscita la copia su file deve sparire"
                    )
                    try TestRunner.assertEqual(
                        Preferences.proxyPassword,
                        "migrated",
                        "La cache deve contenere il valore migrato"
                    )
                }
            }

            TestRunner.run("ProxyPassword: migrazione file → Portachiavi fallita conserva il file") {
                let fake = FakeKeychainBackend()
                fake.updateOutcome = .itemMissing
                fake.addOutcome = .failure(-25293)
                Keychain.useBackendForTesting(fake.backend)
                Keychain.setEnabledForTesting(true)
                defer {
                    Keychain.useBackendForTesting(nil)
                    Keychain.setEnabledForTesting(nil)
                }

                try withTemporaryPasswordFile { file, _ in
                    try TestRunner.assertTrue(ProxyPasswordStore.write("keep-me-in-file"))
                    Preferences.resetProxyPasswordCacheForTesting()

                    try TestRunner.assertFalse(
                        Preferences.migrateProxyPasswordStorage(toFile: false, value: "")
                    )
                    try TestRunner.assertEqual(
                        try String(contentsOf: file, encoding: .utf8),
                        "keep-me-in-file",
                        "Una migrazione fallita non deve cancellare la sorgente"
                    )
                }
            }

            TestRunner.run("ProxyPassword: migrazione Portachiavi → file scrive e cancella l'item") {
                let fake = FakeKeychainBackend()
                fake.stored = Data("from-keychain".utf8)
                Keychain.useBackendForTesting(fake.backend)
                Keychain.setEnabledForTesting(true)
                defer {
                    Keychain.useBackendForTesting(nil)
                    Keychain.setEnabledForTesting(nil)
                }

                try withTemporaryPasswordFile { file, _ in
                    Preferences.resetProxyPasswordCacheForTesting()
                    try TestRunner.assertTrue(
                        Preferences.migrateProxyPasswordStorage(toFile: true, value: "")
                    )
                    try TestRunner.assertEqual(try String(contentsOf: file, encoding: .utf8), "from-keychain")
                    try TestRunner.assertEqual(fake.deleteCount, 1, "L'item di partenza va rimosso")
                    try TestRunner.assertNil(fake.stored)
                }
            }

            TestRunner.run("ProxyPassword: migrazione Portachiavi → file fallisce se la cancellazione fallisce") {
                let fake = FakeKeychainBackend()
                fake.stored = Data("from-keychain".utf8)
                fake.deleteOutcome = .failure(-1)
                Keychain.useBackendForTesting(fake.backend)
                Keychain.setEnabledForTesting(true)
                defer {
                    Keychain.useBackendForTesting(nil)
                    Keychain.setEnabledForTesting(nil)
                }

                try withTemporaryPasswordFile { file, _ in
                    Preferences.resetProxyPasswordCacheForTesting()
                    // The file copy is written, but reporting success while
                    // the Keychain source survives would resurrect the
                    // password on the next toggle back.
                    try TestRunner.assertFalse(
                        Preferences.migrateProxyPasswordStorage(toFile: true, value: "")
                    )
                    try TestRunner.assertEqual(try String(contentsOf: file, encoding: .utf8), "from-keychain")
                    try TestRunner.assertNotNil(fake.stored)
                }
            }

            TestRunner.run("ProxyPassword: migrazione da Portachiavi vuoto non crea file") {
                let fake = FakeKeychainBackend()
                fake.stored = nil
                Keychain.useBackendForTesting(fake.backend)
                Keychain.setEnabledForTesting(true)
                defer {
                    Keychain.useBackendForTesting(nil)
                    Keychain.setEnabledForTesting(nil)
                }

                try withTemporaryPasswordFile { file, _ in
                    Preferences.resetProxyPasswordCacheForTesting()
                    try TestRunner.assertTrue(
                        Preferences.migrateProxyPasswordStorage(toFile: true, value: "")
                    )
                    try TestRunner.assertFalse(
                        FileManager.default.fileExists(atPath: file.path),
                        "Nessuna password significa nessun file"
                    )
                }
            }
        }
    #endif
}
