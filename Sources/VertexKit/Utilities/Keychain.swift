import Foundation
import Security

/// Minimal generic-password storage for the SOCKS5 credential. The app is not
/// sandboxed, so the login keychain is available; the password no longer lives
/// in the UserDefaults plist.
///
/// The type is `package` because `VertexTestRunner` drives the storage logic
/// through an injected backend; the Security framework is still the only
/// production implementation.
package enum Keychain {
    private static let service = "app.vertex.torrent"
    private static let account = "socks5-password"

    /// The three results of a Security call that the storage logic distinguishes.
    package enum Outcome: Equatable {
        case success
        case itemMissing
        case failure(OSStatus)

        package init(_ status: OSStatus) {
            switch status {
            case errSecSuccess: self = .success
            case errSecItemNotFound: self = .itemMissing
            default: self = .failure(status)
            }
        }
    }

    /// The four Security calls this store needs, reduced to `Outcome` so the
    /// read/write/delete logic can be exercised without the login keychain.
    /// `security` is a computed property, so the production implementation holds
    /// no shared state; only the test runner swaps in a fake, under DEBUG, where
    /// reading a real item would raise an access prompt.
    package struct Backend {
        package var update: (_ query: [String: Any], _ attributes: [String: Any]) -> Outcome
        package var add: (_ item: [String: Any]) -> Outcome
        package var copy: (_ query: [String: Any]) -> (Outcome, Data?)
        package var delete: (_ query: [String: Any]) -> Outcome

        package init(
            update: @escaping (_ query: [String: Any], _ attributes: [String: Any]) -> Outcome,
            add: @escaping (_ item: [String: Any]) -> Outcome,
            copy: @escaping (_ query: [String: Any]) -> (Outcome, Data?),
            delete: @escaping (_ query: [String: Any]) -> Outcome
        ) {
            self.update = update
            self.add = add
            self.copy = copy
            self.delete = delete
        }

        package static var security: Backend {
            Backend(
                update: { query, attributes in
                    Outcome(SecItemUpdate(query as CFDictionary, attributes as CFDictionary))
                },
                add: { item in
                    Outcome(SecItemAdd(item as CFDictionary, nil))
                },
                copy: { query in
                    var result: CFTypeRef?
                    let outcome = Outcome(SecItemCopyMatching(query as CFDictionary, &result))
                    return (outcome, result as? Data)
                },
                delete: { query in
                    Outcome(SecItemDelete(query as CFDictionary))
                }
            )
        }
    }

    #if DEBUG
        /// Test seams. Both are compiled out of release builds, so production
        /// behaviour cannot be redirected at runtime.
        nonisolated(unsafe) private static var backendOverride: Backend?
        nonisolated(unsafe) private static var enabledOverride: Bool?

        package static func useBackendForTesting(_ backend: Backend?) {
            backendOverride = backend
        }

        package static func setEnabledForTesting(_ enabled: Bool?) {
            enabledOverride = enabled
        }
    #endif

    private static var backend: Backend {
        #if DEBUG
            if let backendOverride { return backendOverride }
        #endif
        return .security
    }

    /// The custom test runner is a different ad-hoc binary: reading the app's
    /// keychain item would trigger an access prompt. Tests disable the
    /// keychain explicitly (Scripts/run-tests.sh) and via the process name.
    package static var isEnabled: Bool {
        #if DEBUG
            if let enabledOverride { return enabledOverride }
        #endif
        if ProcessInfo.processInfo.environment["VERTEX_KEYCHAIN_DISABLED"] == "1" {
            return false
        }
        return ProcessInfo.processInfo.processName != "VertexTestRunner"
    }

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    /// Stores (or deletes, when empty) the proxy password. Returns false when
    /// the keychain rejects the operation, so the caller can warn the user.
    @discardableResult
    package static func setProxyPassword(_ password: String) -> Bool {
        guard isEnabled else { return false }
        if password.isEmpty {
            return deleteProxyPassword()
        }

        let data = Data(password.utf8)
        let base = baseQuery
        switch backend.update(base, [kSecValueData as String: data]) {
        case .success:
            return true
        case .itemMissing:
            break
        case .failure:
            return false
        }

        var item = base
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return backend.add(item) == .success
    }

    package enum ReadError: Error, Equatable {
        case disabled
        case unexpectedStatus(OSStatus)
    }

    /// Reads the password, keeping "there is no item" (`success(nil)`) distinct
    /// from "the read failed": the caller must retry the latter instead of
    /// caching an empty password for the rest of the process.
    package static func readProxyPassword() -> Result<String?, ReadError> {
        guard isEnabled else { return .failure(.disabled) }
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        let (outcome, data) = backend.copy(query)
        switch outcome {
        case .itemMissing:
            return .success(nil)
        case .failure(let status):
            return .failure(.unexpectedStatus(status))
        case .success:
            guard let data, let value = String(data: data, encoding: .utf8) else {
                return .success(nil)
            }
            return .success(value)
        }
    }

    package static func proxyPassword() -> String? {
        if case .success(let value) = readProxyPassword() {
            return value
        }
        return nil
    }

    @discardableResult
    package static func deleteProxyPassword() -> Bool {
        guard isEnabled else { return false }
        switch backend.delete(baseQuery) {
        case .success, .itemMissing:
            return true
        case .failure:
            return false
        }
    }
}
