import Foundation
import VertexKit

/// Reads RLIMIT_NOFILE's hard ceiling so the test can state the expectation
/// without assuming this machine's launchd configuration.
private func currentHardFileLimit() -> rlim_t? {
    var limit = rlimit()
    guard getrlimit(RLIMIT_NOFILE, &limit) == 0 else { return nil }
    return limit.rlim_max == rlim_t(Int64.max) ? nil : limit.rlim_max
}

enum PreferencesTests {
    static func runAll() {
        print("\n\u{001B}[1m[Suite: PreferencesTests]\u{001B}[0m")

        TestRunner.run("LimitBytes: clamping e prevenzione overflow Int32") {
            try TestRunner.assertEqual(Preferences.limitBytes(fromKB: 0), 0)
            try TestRunner.assertEqual(Preferences.limitBytes(fromKB: 1024), 1024 * 1024)
            try TestRunner.assertEqual(Preferences.limitBytes(fromKB: -50), 0)

            // Test overflow avoidance con valori molto grandi
            let maxLimit = Preferences.limitBytes(fromKB: Int.max)
            try TestRunner.assertTrue(maxLimit > 0, "Il limite deve rimanere positivo")
            try TestRunner.assertTrue(maxLimit <= Int32.max, "Il limite deve rientrare in Int32")
        }

        TestRunner.run("Limite torrent attivi: validazione") {
            try TestRunner.assertTrue(Preferences.isValidActiveLimit(0))
            try TestRunner.assertTrue(Preferences.isValidActiveLimit(1))
            try TestRunner.assertTrue(Preferences.isValidActiveLimit(Preferences.maximumActiveTorrents))
            try TestRunner.assertFalse(Preferences.isValidActiveLimit(-1))
            try TestRunner.assertFalse(
                Preferences.isValidActiveLimit(Preferences.maximumActiveTorrents + 1)
            )
        }

        TestRunner.run("Limite rapporto seed: validazione") {
            try TestRunner.assertTrue(Preferences.isValidSeedRatio(0.0))
            try TestRunner.assertTrue(Preferences.isValidSeedRatio(1.5))
            try TestRunner.assertTrue(Preferences.isValidSeedRatio(Preferences.maximumSeedRatio))
            try TestRunner.assertFalse(Preferences.isValidSeedRatio(-0.1))
            try TestRunner.assertFalse(Preferences.isValidSeedRatio(Preferences.maximumSeedRatio + 1))
            try TestRunner.assertFalse(Preferences.isValidSeedRatio(Double.nan))
            try TestRunner.assertFalse(Preferences.isValidSeedRatio(Double.infinity))

            try TestRunner.assertEqual(Preferences.clampedSeedRatio(1.5), 1.5)
            try TestRunner.assertEqual(Preferences.clampedSeedRatio(-2), 0.0)
            try TestRunner.assertEqual(Preferences.clampedSeedRatio(200), Preferences.maximumSeedRatio)
            try TestRunner.assertEqual(Preferences.clampedSeedRatio(Double.nan), 0.0)
        }

        TestRunner.run("Limiti KB/s: validazione dei valori ammessi") {
            try TestRunner.assertTrue(Preferences.isValidLimitKB(0))
            try TestRunner.assertTrue(Preferences.isValidLimitKB(1024))
            try TestRunner.assertTrue(Preferences.isValidLimitKB(Preferences.maximumLimitKB))
            try TestRunner.assertFalse(Preferences.isValidLimitKB(-1))
            try TestRunner.assertFalse(Preferences.isValidLimitKB(Preferences.maximumLimitKB + 1))
        }

        TestRunner.run("ValidPort: validazione range porte TCP/UDP") {
            try TestRunner.assertEqual(Preferences.validPort(6881), 6881)
            try TestRunner.assertEqual(Preferences.validPort(80), 80)
            try TestRunner.assertEqual(Preferences.validPort(65535), 65535)
            // Fuori range: fallback a 6881
            try TestRunner.assertEqual(Preferences.validPort(0), 6881)
            try TestRunner.assertEqual(Preferences.validPort(-1), 6881)
            try TestRunner.assertEqual(Preferences.validPort(70000), 6881)
            try TestRunner.assertTrue(Preferences.isValidPort(1))
            try TestRunner.assertTrue(Preferences.isValidPort(6881))
            try TestRunner.assertTrue(Preferences.isValidPort(65535))
            try TestRunner.assertFalse(Preferences.isValidPort(0))
            try TestRunner.assertFalse(Preferences.isValidPort(-1))
            try TestRunner.assertFalse(Preferences.isValidPort(65536))
        }

        TestRunner.run("BindAddress: solo indirizzi IPv4 letterali") {
            // Nomi di interfaccia, hostname e IPv6 non sono accettati: il
            // bridge riceve il valore così com'è e solo un indirizzo letterale
            // vincola sia il socket in ascolto sia la sorgente in uscita.
            // Startup must fail closed on a persisted invalid value: map it
            // to an intentionally unavailable address (bridge guard pauses
            // the session) instead of "" (every interface).
            try TestRunner.assertEqual(Preferences.startupBindAddress(nil), "")
            try TestRunner.assertEqual(Preferences.startupBindAddress(""), "")
            try TestRunner.assertEqual(Preferences.startupBindAddress("   "), "")
            try TestRunner.assertEqual(Preferences.startupBindAddress("10.8.0.2"), "10.8.0.2")
            try TestRunner.assertEqual(Preferences.startupBindAddress(" 10.8.0.2 "), "10.8.0.2")
            try TestRunner.assertEqual(
                Preferences.startupBindAddress("utun3"),
                Preferences.unavailableBindAddress
            )
            try TestRunner.assertEqual(
                Preferences.startupBindAddress("localhost"),
                Preferences.unavailableBindAddress
            )
            try TestRunner.assertEqual(
                Preferences.startupBindAddress("::1"),
                Preferences.unavailableBindAddress
            )
            try TestRunner.assertEqual(
                Preferences.startupBindAddress("10.8.0.256"),
                Preferences.unavailableBindAddress
            )

            try TestRunner.assertTrue(Preferences.isValidIPv4("192.168.1.10"))
            try TestRunner.assertFalse(Preferences.isValidIPv4("0.0.0.0"))  // rejected: not a usable bind address
            try TestRunner.assertFalse(Preferences.isValidIPv4("127.0.0.1"))  // rejected: loopback
            try TestRunner.assertFalse(Preferences.isValidIPv4("169.254.1.1"))  // rejected: link-local
            try TestRunner.assertFalse(Preferences.isValidIPv4("224.0.0.1"))  // rejected: multicast
            try TestRunner.assertFalse(Preferences.isValidIPv4("255.255.255.255"))  // rejected: broadcast
            try TestRunner.assertFalse(Preferences.isValidIPv4("192.168.1"))  // rejected: short form
            try TestRunner.assertFalse(Preferences.isValidIPv4("192.168.001.001"))  // rejected: leading zeros
            try TestRunner.assertFalse(Preferences.isValidIPv4("192.168.1.10.1"))
        }

        TestRunner.run("Defaults: unica fonte per i valori registrati") {
            let defaults = PrefDefault.dictionary
            let expectedKeys: Set<String> = [
                PrefKey.downloadPath,
                PrefKey.downloadLimitKB,
                PrefKey.uploadLimitKB,
                PrefKey.listenPort,
                PrefKey.maxActiveTorrents,
                PrefKey.connectionsLimit,
                PrefKey.bindAddress,
                PrefKey.bindInterfaceName,
                PrefKey.dhtEnabled,
                PrefKey.pexEnabled,
                PrefKey.lsdEnabled,
                PrefKey.upnpEnabled,
                PrefKey.utpEnabled,
                PrefKey.startPaused,
                PrefKey.sequentialDefault,
                PrefKey.seedRatioLimit,
                PrefKey.seedTimeLimitHours,
                PrefKey.notificationsEnabled,
                PrefKey.preventSleep,
                PrefKey.appearance,
                PrefKey.uiDensity,
                PrefKey.proxyEnabled,
                PrefKey.proxyHost,
                PrefKey.proxyPort,
                PrefKey.proxyUser,
                PrefKey.proxyPassword,
                PrefKey.proxyPasswordInFile,
                PrefKey.proxyAllowDHT,
                PrefKey.watchFolderEnabled,
                PrefKey.watchFolderPath,
                PrefKey.menuBarExtraEnabled,
                PrefKey.altSpeedEnabled,
                PrefKey.altDownloadLimitKB,
                PrefKey.altUploadLimitKB,
            ]
            try TestRunner.assertEqual(Set(defaults.keys), expectedKeys)
            try TestRunner.assertEqual(defaults[PrefKey.downloadPath] as? String, Preferences.suggestedDownloadPath)
            try TestRunner.assertEqual(defaults[PrefKey.listenPort] as? Int, 6881)
            try TestRunner.assertEqual(defaults[PrefKey.maxActiveTorrents] as? Int, 0)
            try TestRunner.assertEqual(defaults[PrefKey.connectionsLimit] as? Int, 400)
            try TestRunner.assertEqual(defaults[PrefKey.bindAddress] as? String, "")
            try TestRunner.assertEqual(defaults[PrefKey.downloadLimitKB] as? Int, 0)
            try TestRunner.assertEqual(defaults[PrefKey.uploadLimitKB] as? Int, 0)
            try TestRunner.assertEqual(defaults[PrefKey.dhtEnabled] as? Bool, true)
            try TestRunner.assertEqual(defaults[PrefKey.pexEnabled] as? Bool, true)
            try TestRunner.assertEqual(defaults[PrefKey.upnpEnabled] as? Bool, true)
            try TestRunner.assertEqual(defaults[PrefKey.utpEnabled] as? Bool, true)
            try TestRunner.assertEqual(defaults[PrefKey.startPaused] as? Bool, false)
            try TestRunner.assertEqual(defaults[PrefKey.seedRatioLimit] as? Double, 0.0)
            try TestRunner.assertEqual(defaults[PrefKey.notificationsEnabled] as? Bool, false)
            try TestRunner.assertEqual(defaults[PrefKey.appearance] as? String, "system")
            try TestRunner.assertEqual(defaults[PrefKey.proxyEnabled] as? Bool, false)
            try TestRunner.assertEqual(defaults[PrefKey.proxyPasswordInFile] as? Bool, false)
            try TestRunner.assertEqual(defaults[PrefKey.proxyHost] as? String, "127.0.0.1")
            try TestRunner.assertEqual(defaults[PrefKey.proxyPort] as? Int, 1080)
            try TestRunner.assertEqual(defaults[PrefKey.proxyUser] as? String, "")
            try TestRunner.assertEqual(defaults[PrefKey.proxyPassword] as? String, "")
            try TestRunner.assertEqual(defaults[PrefKey.proxyAllowDHT] as? Bool, false)
            try TestRunner.assertEqual(defaults[PrefKey.watchFolderEnabled] as? Bool, false)
            try TestRunner.assertEqual(defaults[PrefKey.watchFolderPath] as? String, "")
            try TestRunner.assertEqual(defaults[PrefKey.menuBarExtraEnabled] as? Bool, true)
            try TestRunner.assertEqual(defaults[PrefKey.altSpeedEnabled] as? Bool, false)
            try TestRunner.assertEqual(defaults[PrefKey.altDownloadLimitKB] as? Int, 1000)
            try TestRunner.assertEqual(defaults[PrefKey.altUploadLimitKB] as? Int, 150)
        }

        TestRunner.run("ResolvedDownloadPath: sanitizzazione e percorsi fallback") {
            let fallback = Preferences.suggestedDownloadPath
            try TestRunner.assertEqual(Preferences.resolvedDownloadPath(""), fallback)
            try TestRunner.assertEqual(Preferences.resolvedDownloadPath("   "), fallback)
            try TestRunner.assertEqual(Preferences.resolvedDownloadPath(nil), fallback)

            // Espansione tilde
            let tildePath = Preferences.resolvedDownloadPath("~/Downloads")
            try TestRunner.assertFalse(tildePath.hasPrefix("~"), "La tilde deve essere espansa")

            // Se il percorso finisce per .torrent (errore comune di selezione file)
            let torrentFilePath = "/tmp/sample_download/test.torrent"
            let resolvedTorrentDir = Preferences.resolvedDownloadPath(torrentFilePath)
            try TestRunner.assertEqual(resolvedTorrentDir, "/tmp/sample_download")
        }

        TestRunner.run("Startup validation: valori fuori range vengono ripristinati") {
            // LOW #9: validateAllPreferences() resets a corrupted plist to defaults.
            // Snapshot and restore the affected keys so the test does not leak into
            // the real user defaults.
            let defaults = Preferences.userDefaults
            // Every key the validation may touch, including the ones it only
            // clamps indirectly: a partial backup leaked values into the real
            // preference domain of the test binary (and skipped maxActiveTorrents,
            // which the test asserts below).
            let keys = [
                PrefKey.listenPort, PrefKey.downloadLimitKB, PrefKey.uploadLimitKB,
                PrefKey.maxActiveTorrents, PrefKey.bindAddress, PrefKey.appearance,
                PrefKey.uiDensity, PrefKey.downloadPath, PrefKey.proxyPort, PrefKey.proxyHost,
                PrefKey.proxyUser, PrefKey.proxyPassword, PrefKey.proxyEnabled,
                PrefKey.proxyPasswordInFile, PrefKey.seedRatioLimit, PrefKey.seedTimeLimitHours,
                PrefKey.dhtEnabled,
                PrefKey.pexEnabled, PrefKey.lsdEnabled, PrefKey.upnpEnabled,
                PrefKey.startPaused, PrefKey.sequentialDefault, PrefKey.notificationsEnabled,
            ]
            let backup: [String: Any?] = Dictionary(
                uniqueKeysWithValues: keys.map { ($0, defaults.object(forKey: $0)) })
            defer {
                for (key, value) in backup {
                    if let value = value {
                        defaults.set(value, forKey: key)
                    } else {
                        defaults.removeObject(forKey: key)
                    }
                }
            }

            // Corrupt every preference at once.
            defaults.set(99999, forKey: PrefKey.listenPort)
            defaults.set(-5, forKey: PrefKey.downloadLimitKB)
            // Int32.max is above the representable KB range: it must be clamped
            // to the maximum valid limit rather than left as a raw sentinel.
            defaults.set(Int32.max, forKey: PrefKey.uploadLimitKB)
            defaults.set("utun3", forKey: PrefKey.bindAddress)
            defaults.set("chartreuse", forKey: PrefKey.appearance)
            defaults.set("ultra-wide", forKey: PrefKey.uiDensity)
            defaults.set(88888, forKey: PrefKey.proxyPort)
            defaults.set("  proxy.local  ", forKey: PrefKey.proxyHost)
            defaults.set(-10.5, forKey: PrefKey.seedRatioLimit)
            // A .torrent file is a common mis-selection: the path must be resolved
            // to its parent directory rather than left pointing at the file.
            defaults.set("/tmp/corrupt-download.torrent", forKey: PrefKey.downloadPath)

            TorrentEngine.validateAllPreferences()

            try TestRunner.assertEqual(defaults.integer(forKey: PrefKey.listenPort), 6881)
            try TestRunner.assertEqual(defaults.integer(forKey: PrefKey.downloadLimitKB), 0)
            try TestRunner.assertEqual(
                defaults.integer(forKey: PrefKey.uploadLimitKB),
                Preferences.maximumLimitKB
            )
            // An invalid bind value is preserved (fixable in Settings), not
            // erased to "" (all interfaces); startupBindAddress fails closed.
            try TestRunner.assertEqual(defaults.string(forKey: PrefKey.bindAddress), "utun3")
            try TestRunner.assertEqual(
                defaults.string(forKey: PrefKey.appearance),
                PrefDefault.appearance
            )
            try TestRunner.assertEqual(
                defaults.string(forKey: PrefKey.uiDensity),
                PrefDefault.uiDensity
            )
            try TestRunner.assertEqual(
                defaults.integer(forKey: PrefKey.maxActiveTorrents),
                PrefDefault.maxActiveTorrents
            )
            defaults.set(-10, forKey: PrefKey.maxActiveTorrents)
            TorrentEngine.validateAllPreferences()
            try TestRunner.assertEqual(defaults.integer(forKey: PrefKey.maxActiveTorrents), 0)

            defaults.set(5_000, forKey: PrefKey.maxActiveTorrents)
            TorrentEngine.validateAllPreferences()
            try TestRunner.assertEqual(
                defaults.integer(forKey: PrefKey.maxActiveTorrents),
                Preferences.maximumActiveTorrents,
                "Un maxActiveTorrents sopra il limite deve essere clampato a 1000 anziché azzerato"
            )
            defaults.set(PrefDefault.maxActiveTorrents, forKey: PrefKey.maxActiveTorrents)

            try TestRunner.assertEqual(defaults.double(forKey: PrefKey.seedRatioLimit), 0.0)
            try TestRunner.assertEqual(defaults.integer(forKey: PrefKey.proxyPort), 1080)
            try TestRunner.assertEqual(defaults.string(forKey: PrefKey.proxyHost), "proxy.local")
            try TestRunner.assertEqual(
                defaults.string(forKey: PrefKey.downloadPath),
                "/tmp"
            )

            // Empty proxyHost / out-of-range proxyPort: when proxyEnabled == true, both runtime
            // currentConfiguration and startup validateAllPreferences() preserve the invalid values
            // so startup enters fail-closed instead of routing to 127.0.0.1:1080. When
            // proxyEnabled == false, startup validation resets them to PrefDefault.
            defaults.set(true, forKey: PrefKey.proxyEnabled)
            defaults.set("   ", forKey: PrefKey.proxyHost)
            defaults.set(88888, forKey: PrefKey.proxyPort)
            let runtimeConfig = TorrentEngine.currentConfiguration(resolvedDownloadPathOverride: "/tmp")
            try TestRunner.assertEqual(
                runtimeConfig.proxyHost,
                "",
                "Con proxyEnabled attivo non deve sostituire un host vuoto con 127.0.0.1"
            )
            try TestRunner.assertEqual(
                runtimeConfig.proxyPort,
                88888,
                "Con proxyEnabled attivo non deve sostituire una porta non valida con 1080"
            )
            TorrentEngine.validateAllPreferences()
            try TestRunner.assertEqual(
                defaults.string(forKey: PrefKey.proxyHost),
                "",
                "validateAllPreferences deve preservare host vuoto quando proxyEnabled è attivo"
            )
            try TestRunner.assertEqual(
                defaults.integer(forKey: PrefKey.proxyPort),
                88888,
                "validateAllPreferences deve preservare porta fuori range quando proxyEnabled è attivo"
            )

            defaults.set(false, forKey: PrefKey.proxyEnabled)
            defaults.set("   ", forKey: PrefKey.proxyHost)
            defaults.set(0, forKey: PrefKey.proxyPort)
            TorrentEngine.validateAllPreferences()
            try TestRunner.assertEqual(defaults.string(forKey: PrefKey.proxyHost), PrefDefault.proxyHost)
            try TestRunner.assertEqual(defaults.integer(forKey: PrefKey.proxyPort), PrefDefault.proxyPort)
        }

        TestRunner.run("Isolamento ambiente: suite UserDefaults e cartelle dati/download") {
            let workspace = try IntegrationWorkspace()
            let suiteName = "app.vertex.tests.\(UUID().uuidString)"
            let dataDir = try workspace.directory("isolated-data")
            let downloadsDir = try workspace.directory("isolated-downloads")
            let sentinelKey = "vertexIsolationProbe"
            let standardBefore = UserDefaults.standard.object(forKey: sentinelKey)
            let prevSuite = getenv("VERTEX_DEFAULTS_SUITE").map { String(cString: $0) }
            let prevData = getenv("VERTEX_DATA_DIR").map { String(cString: $0) }
            let prevDownloads = getenv("VERTEX_DOWNLOADS_DIR").map { String(cString: $0) }

            suiteName.withCString { _ = setenv("VERTEX_DEFAULTS_SUITE", $0, 1) }
            dataDir.path.withCString { _ = setenv("VERTEX_DATA_DIR", $0, 1) }
            downloadsDir.path.withCString { _ = setenv("VERTEX_DOWNLOADS_DIR", $0, 1) }
            defer {
                if let prevSuite {
                    prevSuite.withCString { _ = setenv("VERTEX_DEFAULTS_SUITE", $0, 1) }
                } else {
                    unsetenv("VERTEX_DEFAULTS_SUITE")
                }
                if let prevData {
                    prevData.withCString { _ = setenv("VERTEX_DATA_DIR", $0, 1) }
                } else {
                    unsetenv("VERTEX_DATA_DIR")
                }
                if let prevDownloads {
                    prevDownloads.withCString { _ = setenv("VERTEX_DOWNLOADS_DIR", $0, 1) }
                } else {
                    unsetenv("VERTEX_DOWNLOADS_DIR")
                }
                UserDefaults().removePersistentDomain(forName: suiteName)
                if let standardBefore {
                    UserDefaults.standard.set(standardBefore, forKey: sentinelKey)
                } else {
                    UserDefaults.standard.removeObject(forKey: sentinelKey)
                }
                workspace.cleanup()
            }

            Preferences.userDefaults.set("isolated", forKey: sentinelKey)
            try TestRunner.assertEqual(Preferences.userDefaults.string(forKey: sentinelKey), "isolated")
            try TestRunner.assertFalse(
                UserDefaults.standard.string(forKey: sentinelKey) == "isolated",
                "La suite isolata non deve scrivere in UserDefaults.standard"
            )
            try TestRunner.assertEqual(Preferences.suggestedDownloadPath, downloadsDir.path)
            try TestRunner.assertEqual(PrefDefault.downloadPath, downloadsDir.path)
            try TestRunner.assertEqual(
                Preferences.appSupportDirectory.standardizedFileURL.path,
                dataDir.standardizedFileURL.path
            )
            try TestRunner.assertEqual(
                Preferences.resumeDirectory.standardizedFileURL.path,
                dataDir.appendingPathComponent("resume", isDirectory: true).standardizedFileURL.path
            )
        }

        #if DEBUG
            TestRunner.run("ProxyPassword cache: migrazione su file vuoto e separazione override utente") {
                let workspace = try IntegrationWorkspace()
                let defaults = Preferences.userDefaults
                let savedInFile = defaults.object(forKey: PrefKey.proxyPasswordInFile)
                let savedLegacy = defaults.object(forKey: PrefKey.proxyPassword)
                let prevPasswordFile = getenv("VERTEX_PROXY_PASSWORD_FILE").map { String(cString: $0) }
                defer {
                    Preferences.resetProxyPasswordCacheForTesting()
                    if let prevPasswordFile {
                        prevPasswordFile.withCString { _ = setenv("VERTEX_PROXY_PASSWORD_FILE", $0, 1) }
                    } else {
                        unsetenv("VERTEX_PROXY_PASSWORD_FILE")
                    }
                    if let savedInFile {
                        defaults.set(savedInFile, forKey: PrefKey.proxyPasswordInFile)
                    } else {
                        defaults.removeObject(forKey: PrefKey.proxyPasswordInFile)
                    }
                    if let savedLegacy {
                        defaults.set(savedLegacy, forKey: PrefKey.proxyPassword)
                    } else {
                        defaults.removeObject(forKey: PrefKey.proxyPassword)
                    }
                    workspace.cleanup()
                }

                // #2: an empty (0-byte) backend entry must not discard a non-empty legacy password.
                let emptyFile = workspace.root.appendingPathComponent("empty-proxy-pass")
                try Data().write(to: emptyFile)
                emptyFile.path.withCString { _ = setenv("VERTEX_PROXY_PASSWORD_FILE", $0, 1) }
                defaults.set(true, forKey: PrefKey.proxyPasswordInFile)
                defaults.set("legacy-secret", forKey: PrefKey.proxyPassword)
                Preferences.resetProxyPasswordCacheForTesting()

                Preferences.warmProxyPasswordCache()
                try TestRunner.assertTrue(Preferences.isProxyPasswordCacheLoaded)
                try TestRunner.assertEqual(Preferences.proxyPassword, "legacy-secret")
                try TestRunner.assertNil(defaults.string(forKey: PrefKey.proxyPassword))
                try TestRunner.assertEqual(
                    try String(contentsOf: emptyFile, encoding: .utf8),
                    "legacy-secret"
                )

                // #3: clearing an unloaded cache leaves isProxyPasswordCacheLoaded == false so
                // background Keychain retries stay armed, whereas a non-empty user override
                // preserves the user's input against late warm calls.
                Preferences.resetProxyPasswordCacheForTesting()
                Preferences.updateCachedProxyPassword("")
                try TestRunner.assertFalse(
                    Preferences.isProxyPasswordCacheLoaded,
                    "Uno svuotamento con cache fredda non deve marcare il Keychain come caricato"
                )
                try TestRunner.assertFalse(Preferences.hasUserProxyPasswordOverride)

                Preferences.updateCachedProxyPassword("typed-override")
                try TestRunner.assertFalse(Preferences.isProxyPasswordCacheLoaded)
                try TestRunner.assertTrue(Preferences.hasUserProxyPasswordOverride)
                try TestRunner.assertEqual(Preferences.proxyPassword, "typed-override")

                // Even though emptyFile holds "legacy-secret", warmProxyPasswordCache must not
                // clobber the active user override in memory.
                Preferences.warmProxyPasswordCache()
                try TestRunner.assertEqual(Preferences.proxyPassword, "typed-override")
            }

            TestRunner.run("WatchFolder e modalità velocità ridotta: validazione e limiti") {
                try TestRunner.assertEqual(Preferences.normalizedWatchFolderPath(nil), "")
                try TestRunner.assertEqual(Preferences.normalizedWatchFolderPath("   "), "")
                let tildeWatch = Preferences.normalizedWatchFolderPath("~/Downloads/Torrents")
                try TestRunner.assertFalse(tildeWatch.hasPrefix("~"))
                try TestRunner.assertEqual(
                    Preferences.normalizedWatchFolderPath("/tmp/watch/sample.torrent"),
                    "/tmp/watch"
                )

                let defaults = Preferences.userDefaults
                let keys = [
                    PrefKey.watchFolderEnabled, PrefKey.watchFolderPath,
                    PrefKey.altSpeedEnabled, PrefKey.altDownloadLimitKB,
                    PrefKey.altUploadLimitKB, PrefKey.downloadLimitKB,
                    PrefKey.uploadLimitKB,
                ]
                let backup: [String: Any?] = Dictionary(
                    uniqueKeysWithValues: keys.map { ($0, defaults.object(forKey: $0)) })
                defer {
                    for (key, value) in backup {
                        if let value {
                            defaults.set(value, forKey: key)
                        } else {
                            defaults.removeObject(forKey: key)
                        }
                    }
                }

                defaults.set(true, forKey: PrefKey.watchFolderEnabled)
                defaults.set("   ", forKey: PrefKey.watchFolderPath)
                defaults.set(-10, forKey: PrefKey.altDownloadLimitKB)
                defaults.set(Int32.max, forKey: PrefKey.altUploadLimitKB)

                TorrentEngine.validateAllPreferences()

                try TestRunner.assertEqual(defaults.string(forKey: PrefKey.watchFolderPath), "")
                try TestRunner.assertFalse(
                    defaults.bool(forKey: PrefKey.watchFolderEnabled),
                    "Watch folder senza percorso valido va disattivata in avvio"
                )
                try TestRunner.assertEqual(defaults.integer(forKey: PrefKey.altDownloadLimitKB), 0)
                try TestRunner.assertEqual(
                    defaults.integer(forKey: PrefKey.altUploadLimitKB),
                    Preferences.maximumLimitKB
                )

                defaults.set(2000, forKey: PrefKey.downloadLimitKB)
                defaults.set(300, forKey: PrefKey.uploadLimitKB)
                defaults.set(500, forKey: PrefKey.altDownloadLimitKB)
                defaults.set(80, forKey: PrefKey.altUploadLimitKB)

                defaults.set(false, forKey: PrefKey.altSpeedEnabled)
                let normalConfig = TorrentEngine.currentConfiguration(resolvedDownloadPathOverride: "/tmp")
                try TestRunner.assertEqual(normalConfig.downloadLimit, Int32(2000 * 1024))
                try TestRunner.assertEqual(normalConfig.uploadLimit, Int32(300 * 1024))

                defaults.set(true, forKey: PrefKey.altSpeedEnabled)
                let altConfig = TorrentEngine.currentConfiguration(resolvedDownloadPathOverride: "/tmp")
                try TestRunner.assertEqual(altConfig.downloadLimit, Int32(500 * 1024))
                try TestRunner.assertEqual(altConfig.uploadLimit, Int32(80 * 1024))
            }
        #endif

        TestRunner.run("Limite connessioni: validazione e clamping nella configurazione") {
            try TestRunner.assertTrue(Preferences.isValidConnectionsLimit(1))
            try TestRunner.assertTrue(Preferences.isValidConnectionsLimit(400))
            try TestRunner.assertTrue(Preferences.isValidConnectionsLimit(Preferences.maximumConnections))
            try TestRunner.assertFalse(Preferences.isValidConnectionsLimit(0))
            try TestRunner.assertFalse(Preferences.isValidConnectionsLimit(-1))
            try TestRunner.assertFalse(
                Preferences.isValidConnectionsLimit(Preferences.maximumConnections + 1)
            )

            let defaults = Preferences.userDefaults
            let backup: [String: Any?] = Dictionary(
                uniqueKeysWithValues: [
                    PrefKey.connectionsLimit, PrefKey.downloadPath,
                ].map { ($0, defaults.object(forKey: $0)) })
            defer {
                for (key, value) in backup {
                    if let value {
                        defaults.set(value, forKey: key)
                    } else {
                        defaults.removeObject(forKey: key)
                    }
                }
            }

            defaults.set(750, forKey: PrefKey.connectionsLimit)
            let configured = TorrentEngine.currentConfiguration(resolvedDownloadPathOverride: "/tmp")
            try TestRunner.assertEqual(configured.connectionsLimit, 750)

            // Above the ceiling it clamps rather than reaching libtorrent.
            defaults.set(99_999, forKey: PrefKey.connectionsLimit)
            let clamped = TorrentEngine.currentConfiguration(resolvedDownloadPathOverride: "/tmp")
            try TestRunner.assertEqual(clamped.connectionsLimit, Int32(Preferences.maximumConnections))

            // 0 is "no connections" in libtorrent, never "unlimited".
            defaults.set(0, forKey: PrefKey.connectionsLimit)
            let floor = TorrentEngine.currentConfiguration(resolvedDownloadPathOverride: "/tmp")
            try TestRunner.assertEqual(floor.connectionsLimit, 1)
        }

        TestRunner.run("Limite connessioni: l'avvio alza RLIMIT_NOFILE") {
            // The inherited soft limit must not stay below the ceiling the user
            // can configure, or accept() fails with EMFILE.
            let before = FileDescriptorLimit.raise(desiredDescriptors: 400)
            try TestRunner.assertNotNil(before)
            if let before, let hardValue = currentHardFileLimit() {
                let expected = min(rlim_t(400 + Int(FileDescriptorLimit.extraDescriptors)), hardValue)
                try TestRunner.assertTrue(
                    before >= expected || hardValue < expected,
                    "Il limite soft deve arrivare almeno a 528 quando il massimo lo consente"
                )
            }
        }

        TestRunner.run("Limite connessioni: un limite di file illimitato non viene abbassato") {
            let infinity = FileDescriptorLimit.infinity
            func raised(_ soft: rlim_t, _ hard: rlim_t) -> rlim_t? {
                FileDescriptorLimit.raisedLimit(soft: soft, hard: hard, desiredDescriptors: 400)
            }
            try TestRunner.assertNil(raised(infinity, infinity))
            try TestRunner.assertNil(raised(4096, infinity))
            try TestRunner.assertEqual(raised(256, infinity), 528)
            try TestRunner.assertEqual(raised(256, 300), 300)
        }

        TestRunner.run("Limiti per torrent: persistenza, rimozione, prune e JSON corrotto") {
            let defaults = Preferences.userDefaults
            let backup = defaults.object(forKey: PrefKey.torrentLimits)
            defer {
                if let backup {
                    defaults.set(backup, forKey: PrefKey.torrentLimits)
                } else {
                    defaults.removeObject(forKey: PrefKey.torrentLimits)
                }
            }

            UserDefaults.standard.removeObject(forKey: PrefKey.torrentLimits)
            defaults.removeObject(forKey: PrefKey.torrentLimits)
            try TestRunner.assertTrue(Preferences.torrentLimits().isEmpty)

            // Round-trip: store, read back, remove with nil.
            Preferences.setTorrentLimit(
                Preferences.TorrentLimit(downloadKB: 512, uploadKB: 64),
                keyedBy: "torrent-a"
            )
            let stored = Preferences.torrentLimits()
            try TestRunner.assertEqual(stored["torrent-a"]?.downloadKB, 512)
            try TestRunner.assertEqual(stored["torrent-a"]?.uploadKB, 64)

            Preferences.setTorrentLimit(nil, keyedBy: "torrent-a")
            try TestRunner.assertTrue(Preferences.torrentLimits().isEmpty)

            // An "unlimited" limit is the same as no limit: it must not be stored.
            Preferences.setTorrentLimit(
                Preferences.TorrentLimit(downloadKB: 0, uploadKB: 0),
                keyedBy: "torrent-b"
            )
            try TestRunner.assertTrue(Preferences.torrentLimits().isEmpty)

            // Prune keeps only live ids.
            Preferences.setTorrentLimit(Preferences.TorrentLimit(downloadKB: 10), keyedBy: "live")
            Preferences.setTorrentLimit(Preferences.TorrentLimit(downloadKB: 20), keyedBy: "dead")
            Preferences.pruneTorrentLimits(keeping: ["live"])
            let pruned = Preferences.torrentLimits()
            try TestRunner.assertEqual(pruned.count, 1)
            try TestRunner.assertNotNil(pruned["live"])
            try TestRunner.assertNil(pruned["dead"])

            // Corrupted JSON must not crash: the dictionary simply reads as empty.
            defaults.set(Data("not json at all".utf8), forKey: PrefKey.torrentLimits)
            try TestRunner.assertTrue(Preferences.torrentLimits().isEmpty)

            // Out-of-range values are clamped on construction.
            let clamped = Preferences.TorrentLimit(downloadKB: -5, uploadKB: Int.max)
            try TestRunner.assertEqual(clamped.downloadKB, 0)
            try TestRunner.assertEqual(clamped.uploadKB, Preferences.maximumLimitKB)
            try TestRunner.assertTrue(Preferences.TorrentLimit().isUnlimited)
        }
    }
}
