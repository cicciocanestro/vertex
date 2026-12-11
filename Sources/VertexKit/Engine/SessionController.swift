import CTorrent
import Foundation

package struct SessionCreationOutcome: Sendable {
    package let started: Bool
    package let configuration: SessionConfiguration
    package let error: String?
}

package struct SessionOperationOutcome: Sendable {
    package let code: Int32
    package let error: String
    /// Explicit VT_ERR_* code reported by the bridge: VT_ERR_NONE when the
    /// failure text comes from libtorrent or POSIX and must be classified by
    /// message.
    package let errorCode: Int

    package init(code: Int32, error: String, errorCode: Int = VT_ERR_NONE) {
        self.code = code
        self.error = error
        self.errorCode = errorCode
    }
}

/// Owns the libtorrent session pointer.
///
/// Every `vt_*` call goes through this actor: the pointer never leaves it, so
/// the engine needs no serial queue, no ownership box and no generation tokens.
/// Creation, destruction, polling and detail reads are therefore serialized by
/// the actor itself, and the heavy work (resume directory, Keychain validation,
/// JSON decoding) happens off the main actor.
#if DEBUG
    /// Lock-protected carrier for the test pointer: an `OpaquePointer` is not
    /// Sendable, and `destroy()` / `create()` swap the underlying C++ session
    /// during PEX restarts and shutdown. Clearing the pointer under `lock` before
    /// `vt_session_destroy` prevents any concurrent `pollNowForTesting()` call
    /// from touching a freed `vt_session`.
    package final class TestSessionBox: @unchecked Sendable {
        private let lock = NSLock()
        private var pointer: OpaquePointer?

        package init(_ value: OpaquePointer?) {
            self.pointer = value
        }

        package func set(_ value: OpaquePointer?) {
            lock.lock()
            pointer = value
            lock.unlock()
        }

        package func withPointer<R>(_ body: (OpaquePointer) -> R) -> R? {
            lock.lock()
            defer { lock.unlock() }
            guard let pointer else { return nil }
            return body(pointer)
        }
    }
#endif

package actor SessionController {
    private var pointer: OpaquePointer?
    private var lastSnapshotProblem: String?
    private var detailProblems: [String: String] = [:]

    #if DEBUG
        /// Read-only alias for the synchronous test helpers.
        nonisolated let testPointerBox: TestSessionBox
    #endif

    /// Whether the initial session was created. Readable synchronously by the
    /// DEBUG initializer, before any async call.
    package nonisolated let started: Bool

    package init() {
        pointer = nil
        started = false
        #if DEBUG
            testPointerBox = TestSessionBox(nil)
        #endif
    }

    /// Synchronous variant used by the DEBUG test initializer: the heavy work
    /// must run on the caller's thread there, and no pointer crosses an
    /// isolation boundary.
    #if DEBUG
        package init(configuration: SessionConfiguration) {
            let creation = Self.makeSession(configuration)
            pointer = creation.pointer
            started = creation.pointer != nil
            testPointerBox = TestSessionBox(creation.pointer)
        }
    #endif

    package var isActive: Bool { pointer != nil }

    /// Validates the preferences (on cold startup, when `validatePreferences` is
    /// true and no explicit override was supplied), builds the configuration and
    /// starts libtorrent on the actor's executor (never on the main thread).
    package func create(
        configuration override: SessionConfiguration?,
        validatePreferences: Bool = true
    ) async -> SessionCreationOutcome {
        if validatePreferences && override == nil {
            TorrentEngine.validateAllPreferences()
        }
        let configuration = override ?? TorrentEngine.currentConfiguration()
        // Destroy any previous session BEFORE creating the new one: two
        // sessions must never coexist on the same resume directory/listen
        // port, and a failed creation must not silently keep the old
        // pointer alive behind a reported failure. Current callers already
        // destroy first; this makes the precondition self-enforcing.
        if let pointer {
            #if DEBUG
                testPointerBox.set(nil)
            #endif
            vt_session_destroy(pointer)
            self.pointer = nil
        }
        let creation = Self.makeSession(configuration)
        guard let created = creation.pointer else {
            Log.session.error("session creation failed: \(creation.error ?? "unknown", privacy: .private)")
            return SessionCreationOutcome(
                started: false,
                configuration: configuration,
                error: creation.error
            )
        }
        pointer = created
        #if DEBUG
            testPointerBox.set(created)
        #endif
        Log.session.notice("session created")
        return SessionCreationOutcome(started: true, configuration: configuration, error: nil)
    }

    package func destroy() {
        if let pointer {
            #if DEBUG
                testPointerBox.set(nil)
            #endif
            vt_session_destroy(pointer)
            self.pointer = nil
            Log.session.notice("session destroyed")
        }
    }

    package func poll() -> VertexSnapshot? {
        guard let pointer else { return nil }
        let outcome = Self.readSnapshot(pointer)
        if let problem = outcome.problem {
            if lastSnapshotProblem != problem {
                Log.session.error("snapshot JSON unavailable: \(problem, privacy: .private)")
                lastSnapshotProblem = problem
            }
        } else if lastSnapshotProblem != nil {
            lastSnapshotProblem = nil
            Log.session.notice("snapshot JSON recovered")
        }
        return outcome.snapshot
    }

    package func detail(id: String) -> TorrentDetail? {
        guard let pointer else { return nil }
        let outcome = Self.readDetail(pointer, id: id)
        if let problem = outcome.problem {
            if detailProblems[id] != problem {
                if detailProblems.count >= 16, let oldest = detailProblems.keys.first {
                    detailProblems.removeValue(forKey: oldest)
                }
                detailProblems[id] = problem
                Log.session.error(
                    "detail JSON unavailable for \(id, privacy: .private): \(problem, privacy: .private)"
                )
            }
        } else if detailProblems.removeValue(forKey: id) != nil {
            Log.session.notice("detail JSON recovered")
        }
        return outcome.detail
    }

    package func perform(
        _ operation: @Sendable (OpaquePointer) -> Int32
    ) -> SessionOperationOutcome {
        guard let pointer else {
            return SessionOperationOutcome(code: -1, error: "Motore non disponibile.")
        }
        let result = operation(pointer)
        let failure = result != 0 ? Self.readLastError(pointer) : (code: VT_ERR_NONE, message: "")
        if result != 0 {
            Log.session.debug("operation failed (\(result)): \(failure.message, privacy: .private)")
        }
        return SessionOperationOutcome(
            code: result,
            error: failure.message,
            errorCode: failure.code
        )
    }

    // MARK: - Bridge helpers (no actor state)

    nonisolated static func readLastError(_ session: OpaquePointer) -> (code: Int, message: String) {
        // The code must be read before the message: vt_last_error clears both.
        let code = Int(vt_last_error_code(session))
        guard let pointer = vt_last_error(session) else { return (Int(VT_ERR_NONE), "") }
        defer { vt_free_string(pointer) }
        return (code, String(cString: pointer))
    }

    nonisolated static func readSnapshot(
        _ session: OpaquePointer
    ) -> (snapshot: VertexSnapshot?, problem: String?) {
        vt_session_poll(session)
        guard let pointer = vt_snapshot_json(session) else {
            return (nil, "vt_snapshot_json returned null")
        }
        let json = String(cString: pointer)
        vt_free_string(pointer)
        return decodeSnapshot(Data(json.utf8))
    }

    package nonisolated static func decodeSnapshot(
        _ data: Data
    ) -> (snapshot: VertexSnapshot?, problem: String?) {
        do {
            return (try JSONDecoder().decode(VertexSnapshot.self, from: data), nil)
        } catch {
            return (nil, String(describing: error))
        }
    }

    nonisolated static func readDetail(
        _ session: OpaquePointer,
        id: String
    ) -> (detail: TorrentDetail?, problem: String?) {
        let pointer = id.withCString { vt_detail_json(session, $0) }
        guard let pointer else {
            return (nil, "vt_detail_json returned null")
        }
        let json = String(cString: pointer)
        vt_free_string(pointer)
        return decodeDetail(Data(json.utf8))
    }

    package nonisolated static func decodeDetail(
        _ data: Data
    ) -> (detail: TorrentDetail?, problem: String?) {
        do {
            return (try JSONDecoder().decode(TorrentDetail.self, from: data), nil)
        } catch {
            return (nil, String(describing: error))
        }
    }

    nonisolated static func makeSession(
        _ configuration: SessionConfiguration
    ) -> (pointer: OpaquePointer?, error: String?) {
        do {
            try FileManager.default.createDirectory(
                atPath: configuration.downloadPath,
                withIntermediateDirectories: true
            )
            try FileManager.default.createDirectory(
                atPath: configuration.resumePath,
                withIntermediateDirectories: true
            )
        } catch {
            return (nil, error.localizedDescription)
        }

        var errorPointer: UnsafeMutablePointer<CChar>?
        let version = AppInfo.version == "—" ? "" : AppInfo.version
        let pointer = configuration.downloadPath.withCString { downloadPath in
            configuration.resumePath.withCString { resumePath in
                configuration.bindAddress.withCString { bindAddress in
                    configuration.proxyHost.withCString { hostPointer in
                        configuration.proxyUser.withCString { userPointer in
                            configuration.proxyPassword.withCString { passPointer in
                                version.withCString { versionPointer in
                                    vt_session_create_configured_v4(
                                        downloadPath,
                                        resumePath,
                                        configuration.port,
                                        configuration.downloadLimit,
                                        configuration.uploadLimit,
                                        configuration.dht ? 1 : 0,
                                        configuration.pex ? 1 : 0,
                                        configuration.lsd ? 1 : 0,
                                        configuration.upnp ? 1 : 0,
                                        configuration.utp ? 1 : 0,
                                        bindAddress,
                                        configuration.proxyEnabled ? 1 : 0,
                                        hostPointer,
                                        configuration.proxyPort,
                                        userPointer,
                                        passPointer,
                                        configuration.proxyAllowDHT ? 1 : 0,
                                        configuration.maxActive,
                                        configuration.connectionsLimit,
                                        versionPointer,
                                        &errorPointer
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }

        let error = errorPointer.map { String(cString: $0) }
        if let errorPointer {
            vt_free_string(errorPointer)
        }

        return (pointer, error)
    }
}
