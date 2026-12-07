import Foundation
import Security
import VertexKit

#if DEBUG
    /// Recording fake of the Security calls. It lets the suite reach every branch
    /// of `Keychain` without creating a real item in the login keychain, which
    /// the runner is explicitly forbidden to touch.
    final class FakeKeychainBackend {
        var updateOutcome: Keychain.Outcome = .itemMissing
        var addOutcome: Keychain.Outcome = .success
        var deleteOutcome: Keychain.Outcome = .success
        /// Overrides what `copy` reports, independently of `stored`.
        var copyOutcome: Keychain.Outcome?
        var stored: Data?

        private(set) var updateCount = 0
        private(set) var addCount = 0
        private(set) var deleteCount = 0
        private(set) var lastAddedItem: [String: Any]?
        private(set) var lastCopiedQuery: [String: Any]?

        var backend: Keychain.Backend {
            Keychain.Backend(
                update: { [self] _, attributes in
                    self.updateCount += 1
                    if self.updateOutcome == .success,
                        let value = attributes[kSecValueData as String] as? Data
                    {
                        self.stored = value
                    }
                    return self.updateOutcome
                },
                add: { [self] item in
                    self.addCount += 1
                    self.lastAddedItem = item
                    if self.addOutcome == .success,
                        let value = item[kSecValueData as String] as? Data
                    {
                        self.stored = value
                    }
                    return self.addOutcome
                },
                copy: { [self] query in
                    self.lastCopiedQuery = query
                    let outcome = self.copyOutcome ?? (self.stored == nil ? .itemMissing : .success)
                    return (outcome, self.stored)
                },
                delete: { [self] _ in
                    self.deleteCount += 1
                    if self.deleteOutcome == .success || self.deleteOutcome == .itemMissing {
                        self.stored = nil
                    }
                    return self.deleteOutcome
                }
            )
        }
    }

    enum KeychainTests {
        /// Runs `body` with the fake backend and the keychain enabled, and always
        /// restores the production seams afterwards so no later suite inherits them.
        private static func withFake(_ body: (FakeKeychainBackend) throws -> Void) throws {
            let fake = FakeKeychainBackend()
            Keychain.useBackendForTesting(fake.backend)
            Keychain.setEnabledForTesting(true)
            defer {
                Keychain.useBackendForTesting(nil)
                Keychain.setEnabledForTesting(nil)
            }
            try body(fake)
        }

        static func runAll() {
            print("\n\u{001B}[1m[Suite: KeychainTests]\u{001B}[0m")

            TestRunner.run("Portachiavi: aggiornamento di un item esistente") {
                try withFake { fake in
                    fake.updateOutcome = .success
                    try TestRunner.assertTrue(Keychain.setProxyPassword("s3cret"))
                    try TestRunner.assertEqual(fake.updateCount, 1)
                    try TestRunner.assertEqual(fake.addCount, 0, "Un update riuscito non deve creare un secondo item")
                    try TestRunner.assertEqual(fake.stored, Data("s3cret".utf8))
                }
            }

            TestRunner.run("Portachiavi: creazione quando l'item non esiste") {
                try withFake { fake in
                    fake.updateOutcome = .itemMissing
                    fake.addOutcome = .success
                    try TestRunner.assertTrue(Keychain.setProxyPassword("s3cret"))
                    try TestRunner.assertEqual(fake.updateCount, 1)
                    try TestRunner.assertEqual(fake.addCount, 1, "Item assente: dopo l'update si crea")

                    let item = try TestRunner.assertNotNil(fake.lastAddedItem)
                    try TestRunner.assertEqual(
                        item[kSecAttrAccessible as String] as? String,
                        kSecAttrAccessibleAfterFirstUnlock as String,
                        "Il nuovo item deve essere leggibile dopo il primo sblocco"
                    )
                    try TestRunner.assertEqual(item[kSecAttrService as String] as? String, "app.vertex.torrent")
                    try TestRunner.assertEqual(item[kSecAttrAccount as String] as? String, "socks5-password")
                }
            }

            TestRunner.run("Portachiavi: un errore di aggiornamento non tenta la creazione") {
                try withFake { fake in
                    fake.updateOutcome = .failure(-34018)
                    try TestRunner.assertFalse(Keychain.setProxyPassword("s3cret"))
                    try TestRunner.assertEqual(fake.addCount, 0, "Un errore reale non è 'item assente'")
                }
            }

            TestRunner.run("Portachiavi: errore di creazione riportato al chiamante") {
                try withFake { fake in
                    fake.updateOutcome = .itemMissing
                    fake.addOutcome = .failure(-25293)
                    try TestRunner.assertFalse(Keychain.setProxyPassword("s3cret"))
                    try TestRunner.assertEqual(fake.addCount, 1)
                }
            }

            TestRunner.run("Portachiavi: una password vuota cancella l'item") {
                try withFake { fake in
                    fake.stored = Data("old".utf8)
                    fake.deleteOutcome = .success
                    try TestRunner.assertTrue(Keychain.setProxyPassword(""))
                    try TestRunner.assertEqual(fake.deleteCount, 1)
                    try TestRunner.assertEqual(fake.updateCount, 0, "Una password vuota non passa dall'update")
                    try TestRunner.assertNil(fake.stored)
                }
            }

            TestRunner.run("Portachiavi: cancellazione idempotente senza item") {
                try withFake { fake in
                    fake.deleteOutcome = .itemMissing
                    try TestRunner.assertTrue(
                        Keychain.deleteProxyPassword(),
                        "Cancellare un item assente non è un errore"
                    )
                }
            }

            TestRunner.run("Portachiavi: cancellazione fallita riportata al chiamante") {
                try withFake { fake in
                    fake.deleteOutcome = .failure(-1)
                    try TestRunner.assertFalse(Keychain.deleteProxyPassword())
                }
            }

            TestRunner.run("Portachiavi: lettura riuscita con la query attesa") {
                try withFake { fake in
                    fake.stored = Data("from-item".utf8)
                    try TestRunner.assertEqual(Keychain.readProxyPassword(), .success("from-item"))
                    try TestRunner.assertEqual(Keychain.proxyPassword(), "from-item")

                    let query = try TestRunner.assertNotNil(fake.lastCopiedQuery)
                    try TestRunner.assertEqual(
                        query[kSecClass as String] as? String,
                        kSecClassGenericPassword as String
                    )
                    try TestRunner.assertEqual(query[kSecReturnData as String] as? Bool, true)
                    try TestRunner.assertEqual(query[kSecMatchLimit as String] as? String, kSecMatchLimitOne as String)
                }
            }

            TestRunner.run("Portachiavi: nessun item è assenza, non errore") {
                try withFake { fake in
                    fake.stored = nil
                    try TestRunner.assertEqual(
                        Keychain.readProxyPassword(),
                        .success(nil),
                        "L'assenza di item non deve essere confusa con una lettura fallita"
                    )
                    try TestRunner.assertNil(Keychain.proxyPassword())
                }
            }

            TestRunner.run("Portachiavi: errore di lettura riporta lo status") {
                try withFake { fake in
                    fake.copyOutcome = .failure(-25308)
                    try TestRunner.assertEqual(
                        Keychain.readProxyPassword(),
                        .failure(.unexpectedStatus(-25308))
                    )
                    try TestRunner.assertNil(Keychain.proxyPassword())
                }
            }

            TestRunner.run("Portachiavi: contenuto non UTF-8 trattato come assente") {
                try withFake { fake in
                    fake.copyOutcome = .success
                    fake.stored = Data([0xFF, 0xFE])
                    try TestRunner.assertEqual(Keychain.readProxyPassword(), .success(nil))
                }
            }

            TestRunner.run("Portachiavi: operazioni disattivate") {
                try withFake { fake in
                    Keychain.setEnabledForTesting(false)
                    try TestRunner.assertFalse(Keychain.isEnabled)
                    try TestRunner.assertFalse(Keychain.setProxyPassword("s3cret"))
                    try TestRunner.assertFalse(Keychain.deleteProxyPassword())
                    try TestRunner.assertEqual(Keychain.readProxyPassword(), .failure(.disabled))
                    try TestRunner.assertNil(Keychain.proxyPassword())
                    try TestRunner.assertEqual(fake.updateCount, 0, "Disattivato: nessuna chiamata al backend")
                    try TestRunner.assertEqual(fake.addCount, 0)
                    try TestRunner.assertEqual(fake.deleteCount, 0)
                }
            }

            TestRunner.run("Portachiavi: mappatura degli status della Security framework") {
                try TestRunner.assertEqual(Keychain.Outcome(errSecSuccess), .success)
                try TestRunner.assertEqual(Keychain.Outcome(errSecItemNotFound), .itemMissing)
                try TestRunner.assertEqual(
                    Keychain.Outcome(-25300),
                    .itemMissing,
                    "-25300 è errSecItemNotFound: non deve essere scambiato per un errore generico"
                )
                try TestRunner.assertEqual(
                    Keychain.Outcome(errSecAuthFailed),
                    .failure(errSecAuthFailed),
                    "Un vero errore deve restare un errore, non un item assente"
                )
            }

            TestRunner.run("Portachiavi: il backend di produzione non viene interrogato dai test") {
                // No seams: the production path is selected and must stay inert. Only
                // the four closures are built here; none of them is invoked, because
                // that would read or write the real login keychain.
                Keychain.setEnabledForTesting(nil)
                Keychain.useBackendForTesting(nil)
                _ = Keychain.Backend.security
                try TestRunner.assertFalse(Keychain.isEnabled)
                try TestRunner.assertFalse(
                    Keychain.setProxyPassword("never-written"),
                    "Disattivato: nessuna scrittura deve raggiungere il Portachiavi"
                )
                try TestRunner.assertEqual(Keychain.readProxyPassword(), .failure(.disabled))
            }

            TestRunner.run("Portachiavi: disattivato anche dal nome del processo e dall'ambiente") {
                // No override: the real rule runs. Both the env flag and the runner
                // process name must keep the login keychain out of test reach.
                Keychain.setEnabledForTesting(nil)
                let previous = getenv("VERTEX_KEYCHAIN_DISABLED").map { String(cString: $0) }
                defer {
                    if let previous {
                        previous.withCString { _ = setenv("VERTEX_KEYCHAIN_DISABLED", $0, 1) }
                    } else {
                        unsetenv("VERTEX_KEYCHAIN_DISABLED")
                    }
                }

                "1".withCString { _ = setenv("VERTEX_KEYCHAIN_DISABLED", $0, 1) }
                try TestRunner.assertFalse(Keychain.isEnabled, "VERTEX_KEYCHAIN_DISABLED=1 deve disattivare")

                unsetenv("VERTEX_KEYCHAIN_DISABLED")
                try TestRunner.assertFalse(
                    Keychain.isEnabled,
                    "Il binario VertexTestRunner non deve leggere il Portachiavi dell'app"
                )
            }
        }
    }
#endif
