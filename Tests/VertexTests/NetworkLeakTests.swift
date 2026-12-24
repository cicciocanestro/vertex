import CTorrent
import Darwin
import Foundation
import VertexKit

/// Minimal loopback listeners used by the leak test. They count TCP accepts,
/// which is enough to prove where libtorrent tried to connect: a direct tracker
/// connection and a SOCKS5 connection are distinguishable without pcap.
final class LocalTCPListener: @unchecked Sendable {
    private let listenFD: Int32
    private let lock = NSLock()
    private let exitSemaphore = DispatchSemaphore(value: 0)
    private var accepted = 0
    private var started = false
    private var stopping = false
    private var closed = false
    private var handler: ((Int32) -> Void)?
    private(set) var port: Int = 0

    init() throws {
        listenFD = socket(AF_INET, SOCK_STREAM, 0)
        guard listenFD >= 0 else {
            throw IntegrationTestError.io("socket() fallita")
        }
        var reuse: Int32 = 1
        setsockopt(
            listenFD, SOL_SOCKET, SO_REUSEADDR, &reuse,
            socklen_t(MemoryLayout<Int32>.size)
        )

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listenFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(listenFD, 32) == 0 else {
            close(listenFD)
            throw IntegrationTestError.io("bind/listen fallita")
        }

        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &actual) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(listenFD, $0, &length)
            }
        }
        guard named == 0 else {
            close(listenFD)
            throw IntegrationTestError.io("getsockname fallita")
        }
        port = Int(UInt16(bigEndian: actual.sin_port))
    }

    func start(handler: @escaping (Int32) -> Void) {
        lock.lock()
        guard !started, !stopping else {
            lock.unlock()
            return
        }
        started = true
        self.handler = handler
        lock.unlock()
        let thread = Thread { [weak self] in
            self?.acceptLoop()
        }
        thread.name = "vertex-test-listener"
        thread.start()
    }

    var acceptedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return accepted
    }

    func stop() {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        stopping = true
        closed = true
        let wasStarted = started
        lock.unlock()

        _ = shutdown(listenFD, SHUT_RDWR)
        if wasStarted {
            exitSemaphore.wait()
        }
        close(listenFD)
    }

    private func acceptLoop() {
        defer { exitSemaphore.signal() }
        while true {
            lock.lock()
            let shouldStop = stopping
            lock.unlock()
            if shouldStop { return }

            var pfd = pollfd(fd: listenFD, events: Int16(POLLIN), revents: 0)
            let pollRes = Darwin.poll(&pfd, 1, 50)
            if pollRes <= 0 {
                lock.lock()
                let done = stopping
                lock.unlock()
                if done { return }
                continue
            }

            lock.lock()
            if stopping {
                lock.unlock()
                return
            }
            lock.unlock()

            let client = accept(listenFD, nil, nil)
            if client < 0 {
                lock.lock()
                let done = stopping
                lock.unlock()
                if done { return }
                continue
            }
            var timeout = timeval(tv_sec: 1, tv_usec: 0)
            setsockopt(
                client, SOL_SOCKET, SO_RCVTIMEO, &timeout,
                socklen_t(MemoryLayout<timeval>.size)
            )
            lock.lock()
            accepted += 1
            let handler = self.handler
            lock.unlock()
            handler?(client)
            close(client)
        }
    }
}

private enum Loopback {
    static func readExact(_ fd: Int32, count: Int) -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: count)
        var offset = 0
        while offset < count {
            let read = buffer.withUnsafeMutableBytes { raw in
                recv(fd, raw.baseAddress!.advanced(by: offset), count - offset, 0)
            }
            if read <= 0 { return nil }
            offset += read
        }
        return buffer
    }

    /// Completes the SOCKS5 greeting, records the requested host, then fails the
    /// CONNECT: the tracker announce cannot succeed, but the attempt is visible.
    static func handleSOCKS5(_ fd: Int32) {
        guard let greeting = readExact(fd, count: 2), greeting[0] == 0x05 else { return }
        let methods = Int(greeting[1])
        guard readExact(fd, count: methods) != nil else { return }
        _ = [UInt8]([0x05, 0x00]).withUnsafeBytes { send(fd, $0.baseAddress, 2, 0) }

        guard let header = readExact(fd, count: 4), header[0] == 0x05 else { return }
        switch header[3] {
        case 0x01:
            _ = readExact(fd, count: 4)
        case 0x03:
            guard let length = readExact(fd, count: 1) else { return }
            _ = readExact(fd, count: Int(length[0]))
        case 0x04:
            _ = readExact(fd, count: 16)
        default:
            return
        }
        _ = readExact(fd, count: 2)
        _ = [UInt8]([0x05, 0x01, 0x00, 0x01, 0, 0, 0, 0, 0, 0]).withUnsafeBytes {
            send(fd, $0.baseAddress, 10, 0)
        }
    }
}

enum NetworkLeakTests {
    static func runAll() {
        print("\n\u{001B}[1m[Suite: NetworkLeakTests]\u{001B}[0m")

        TestRunner.run("Rete: con il proxy attivo non c'è traffico diretto verso il tracker") {
            try assertNoDirectTrackerTraffic(proxyEnabled: true)
        }

        TestRunner.run("Rete: senza proxy il tracker diretto viene contattato (controllo)") {
            try assertNoDirectTrackerTraffic(proxyEnabled: false)
        }

        TestRunner.run("Rete: disattivazione proxy ri-annuncia subito i torrent attivi senza attese") {
            try assertImmediateReannounceOnProxyDisable()
        }

        TestRunner.run("Rete: senza proxy, con l'interfaccia assente all'avvio nulla viene risolto") {
            try assertNothingResolvesWithAbsentInterface()
        }

        TestRunner.run("Rete: senza proxy, il tunnel che cade ferma sessione e DHT e al ritorno riprende") {
            try assertTunnelDropStopsSessionWithoutProxy()
        }
    }

    /// Bound to an address this Mac does not have: libtorrent opens no socket,
    /// so no tracker is announced, but the DHT would still resolve its
    /// bootstrap hosts with the system resolver unless the bridge keeps it off.
    private static func assertNothingResolvesWithAbsentInterface() throws {
        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }
        let download = try workspace.directory("downloads")
        let resume = try workspace.directory("resume")

        let session = try createSession(
            download: download,
            resume: resume,
            port: try TestsSupport.freeTCPPort(),
            proxyPort: nil,
            bindAddress: "203.0.113.9",
            enableDHT: true
        )
        defer { vt_session_destroy(session) }

        let id = String(repeating: "c", count: 40)
        try addMagnet(
            session, id: id, download: download,
            tracker: "http://vertex-test.invalid/announce")

        try TestRunner.assertEqual(
            vt_dht_enabled(session), 0,
            "DHT acceso con l'interfaccia assente: i nodi di bootstrap vengono risolti"
        )
        try TestsSupport.waitUntilStable("nessun annuncio al tracker", duration: 1.5) {
            vt_session_poll(session)
            return trackerMessages(session, id: id).allSatisfy(\.isEmpty)
        }
    }

    private static func assertTunnelDropStopsSessionWithoutProxy() throws {
        let tracker = try LocalTCPListener()
        defer { tracker.stop() }
        tracker.start { _ in }

        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }
        let download = try workspace.directory("downloads")
        let resume = try workspace.directory("resume")

        let session = try createSession(
            download: download,
            resume: resume,
            port: try TestsSupport.freeTCPPort(),
            proxyPort: nil,
            bindAddress: "127.0.0.1",
            enableDHT: true
        )
        defer { vt_session_destroy(session) }

        let id = String(repeating: "d", count: 40)
        try addMagnet(
            session, id: id, download: download,
            tracker: "http://127.0.0.1:\(tracker.port)/announce")
        _ = id.withCString { vt_control(session, $0, "reannounce") }
        try waitUntil("primo annuncio dal loopback", timeout: 10) {
            vt_session_poll(session)
            return tracker.acceptedCount > 0
        }
        try TestRunner.assertEqual(vt_dht_enabled(session), 1)

        try TestRunner.assertEqual(vt_simulate_bound_address_absent(session, 1), 0)
        vt_session_poll(session)
        try TestRunner.assertEqual(
            vt_dht_enabled(session), 0, "DHT ancora acceso con il tunnel caduto")
        try TestRunner.assertFalse(try snapshot(session).listening)

        // The "stopped" announce that pausing sends may still be in flight.
        Thread.sleep(forTimeInterval: 1.5)
        let afterDrop = tracker.acceptedCount
        _ = id.withCString { vt_control(session, $0, "reannounce") }
        try TestsSupport.waitUntilStable("nessun annuncio a tunnel caduto", duration: 1.5) {
            vt_session_poll(session)
            return tracker.acceptedCount == afterDrop
        }

        try TestRunner.assertEqual(vt_simulate_bound_address_absent(session, 0), 0)
        try waitUntil("ripresa al ritorno del tunnel", timeout: 10) {
            vt_session_poll(session)
            return tracker.acceptedCount > afterDrop
        }
        try TestRunner.assertEqual(vt_dht_enabled(session), 1)
    }

    private static func addMagnet(
        _ session: OpaquePointer, id: String, download: URL, tracker: String
    ) throws {
        let magnet = "magnet:?xt=urn:btih:\(id)&dn=bound-test"
        let added = magnet.withCString { uri in
            download.path.withCString { vt_add_magnet(session, uri, $0, 0, 0) }
        }
        guard added == 0,
            id.withCString({ idPtr in tracker.withCString { vt_set_trackers(session, idPtr, $0) } }) == 0
        else {
            throw IntegrationTestError.bridge("add magnet: \(lastError(session))")
        }
    }

    private static func snapshot(_ session: OpaquePointer) throws -> VertexSnapshot {
        guard let pointer = vt_snapshot_json(session) else {
            throw IntegrationTestError.bridge("snapshot: \(lastError(session))")
        }
        defer { vt_free_string(pointer) }
        return try JSONDecoder().decode(VertexSnapshot.self, from: Data(String(cString: pointer).utf8))
    }

    private static func trackerMessages(_ session: OpaquePointer, id: String) -> [String] {
        guard let pointer = id.withCString({ vt_detail_json(session, $0) }) else { return [] }
        defer { vt_free_string(pointer) }
        let detail = try? JSONDecoder().decode(TorrentDetail.self, from: Data(String(cString: pointer).utf8))
        return detail?.trackers.map(\.message) ?? []
    }

    /// Runs a direct tracker stub and a SOCKS5 stub, then adds a magnet whose
    /// only tracker is the direct stub.
    ///
    /// - proxy enabled: libtorrent must reach the SOCKS5 stub and never open a
    ///   TCP connection to the tracker.
    /// - proxy disabled: the tracker must receive a connection, otherwise the
    ///   negative assertion above would be vacuous.
    private static func assertNoDirectTrackerTraffic(proxyEnabled: Bool) throws {
        let direct = try LocalTCPListener()
        let proxy = try LocalTCPListener()
        defer {
            direct.stop()
            proxy.stop()
        }

        direct.start { _ in
            // Close immediately: the accept itself is the measurement.
        }
        proxy.start { fd in
            Loopback.handleSOCKS5(fd)
        }

        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }
        let download = try workspace.directory("downloads")
        let resume = try workspace.directory("resume")

        let session = try createSession(
            download: download,
            resume: resume,
            port: try TestsSupport.freeTCPPort(),
            proxyPort: proxyEnabled ? proxy.port : nil
        )
        defer { vt_session_destroy(session) }

        let id = String(repeating: "a", count: 40)
        let magnet = "magnet:?xt=urn:btih:\(id)&dn=leak-test"
        let added = magnet.withCString { uri in
            download.path.withCString { path in
                vt_add_magnet(session, uri, path, 0, 0)
            }
        }
        guard added == 0 else {
            throw IntegrationTestError.bridge(
                "add magnet: \(lastError(session))"
            )
        }

        let trackerURL = "http://127.0.0.1:\(direct.port)/announce"
        guard id.withCString({ idPtr in trackerURL.withCString { vt_set_trackers(session, idPtr, $0) } }) == 0 else {
            throw IntegrationTestError.bridge("set trackers: \(lastError(session))")
        }
        _ = id.withCString { vt_control(session, $0, "reannounce") }

        if proxyEnabled {
            try waitUntil("connessione al proxy", timeout: 10) {
                vt_session_poll(session)
                return proxy.acceptedCount > 0
            }
            try TestsSupport.waitUntilStable(
                "nessuna connessione diretta al tracker con il proxy attivo",
                duration: 2.0
            ) {
                vt_session_poll(session)
                return direct.acceptedCount == 0
            }
            try TestRunner.assertEqual(
                direct.acceptedCount, 0,
                "Con il proxy attivo il tracker ha ricevuto \(direct.acceptedCount) connessioni dirette"
            )
        } else {
            try waitUntil("connessione diretta al tracker", timeout: 10) {
                vt_session_poll(session)
                return direct.acceptedCount > 0
            }
            try TestRunner.assertTrue(
                direct.acceptedCount > 0,
                "Senza proxy il tracker diretto deve essere contattato"
            )
        }
    }

    private static func assertImmediateReannounceOnProxyDisable() throws {
        let direct = try LocalTCPListener()
        let pausedTracker = try LocalTCPListener()
        let proxy = try LocalTCPListener()
        defer {
            direct.stop()
            pausedTracker.stop()
            proxy.stop()
        }

        direct.start { _ in }
        pausedTracker.start { _ in }
        proxy.start { fd in
            Loopback.handleSOCKS5(fd)
        }

        let workspace = try IntegrationWorkspace()
        defer { workspace.cleanup() }
        let download = try workspace.directory("downloads")
        let resume = try workspace.directory("resume")

        let session = try createSession(
            download: download,
            resume: resume,
            port: try TestsSupport.freeTCPPort(),
            proxyPort: proxy.port
        )
        defer { vt_session_destroy(session) }

        let activeID = String(repeating: "a", count: 40)
        let activeMagnet = "magnet:?xt=urn:btih:\(activeID)&dn=reannounce-active"
        let activeAdded = activeMagnet.withCString { uri in
            download.path.withCString { vt_add_magnet(session, uri, $0, 0, 0) }
        }
        guard activeAdded == 0 else {
            throw IntegrationTestError.bridge("add active magnet: \(lastError(session))")
        }

        let pausedID = String(repeating: "b", count: 40)
        let pausedMagnet = "magnet:?xt=urn:btih:\(pausedID)&dn=reannounce-paused"
        let pausedAdded = pausedMagnet.withCString { uri in
            download.path.withCString { vt_add_magnet(session, uri, $0, 1, 0) }
        }
        guard pausedAdded == 0 else {
            throw IntegrationTestError.bridge("add paused magnet: \(lastError(session))")
        }

        let activeTrackerURL = "http://127.0.0.1:\(direct.port)/announce"
        guard
            activeID.withCString({ idPtr in
                activeTrackerURL.withCString { vt_set_trackers(session, idPtr, $0) }
            }) == 0
        else {
            throw IntegrationTestError.bridge("set active trackers: \(lastError(session))")
        }

        let pausedTrackerURL = "http://127.0.0.1:\(pausedTracker.port)/announce"
        guard
            pausedID.withCString({ idPtr in
                pausedTrackerURL.withCString { vt_set_trackers(session, idPtr, $0) }
            }) == 0
        else {
            throw IntegrationTestError.bridge("set paused trackers: \(lastError(session))")
        }

        _ = activeID.withCString { vt_control(session, $0, "reannounce") }
        try waitUntil("connessione iniziale al proxy", timeout: 10) {
            vt_session_poll(session)
            return proxy.acceptedCount > 0
        }
        try TestRunner.assertEqual(
            direct.acceptedCount, 0,
            "Con il proxy attivo il tracker diretto non deve ricevere connessioni"
        )

        // Disable proxy without calling vt_control("reannounce"): the bridge
        // must immediately force_reannounce active torrents while skipping paused ones.
        let disabled = "".withCString { host in
            "".withCString { user in
                "".withCString { pass in
                    vt_apply_proxy_settings(session, 0, host, 0, user, pass)
                }
            }
        }
        try TestRunner.assertEqual(disabled, 0)

        try waitUntil("ri-annuncio automatico al tracker diretto", timeout: 10) {
            vt_session_poll(session)
            return direct.acceptedCount > 0
        }
        try TestsSupport.waitUntilStable(
            "nessun annuncio per il torrent in pausa",
            duration: 0.5
        ) {
            vt_session_poll(session)
            return pausedTracker.acceptedCount == 0
        }
    }

    private static func createSession(
        download: URL,
        resume: URL,
        port: Int,
        proxyPort: Int?,
        bindAddress: String = "",
        enableDHT: Bool = false
    ) throws -> OpaquePointer {
        var errorPointer: UnsafeMutablePointer<CChar>?
        let host = proxyPort == nil ? "" : "127.0.0.1"
        let session = download.path.withCString { downloadPath in
            resume.path.withCString { resumePath in
                host.withCString { hostPointer in
                    "".withCString { userPointer in
                        "".withCString { passPointer in
                            "test".withCString { versionPointer in
                                bindAddress.withCString { bindPointer in
                                    vt_session_create_configured_v4(
                                        downloadPath,
                                        resumePath,
                                        Int32(port),
                                        0,  // download limit
                                        0,  // upload limit
                                        enableDHT ? 1 : 0,
                                        0,  // PEX
                                        0,  // LSD
                                        0,  // UPnP
                                        1,  // uTP
                                        bindPointer,
                                        proxyPort == nil ? 0 : 1,
                                        hostPointer,
                                        Int32(proxyPort ?? 0),
                                        userPointer,
                                        passPointer,
                                        0,  // DHT through the proxy
                                        0,  // active torrent limit
                                        400,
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
        if let errorPointer {
            let message = String(cString: errorPointer)
            vt_free_string(errorPointer)
            if session == nil {
                throw IntegrationTestError.bridge("create: \(message)")
            }
        }
        guard let session else {
            throw IntegrationTestError.bridge("create: nil")
        }
        return session
    }

    private static func lastError(_ session: OpaquePointer) -> String {
        guard let pointer = vt_last_error(session) else { return "sconosciuto" }
        defer { vt_free_string(pointer) }
        return String(cString: pointer)
    }

    private static func waitUntil(
        _ label: String,
        timeout: TimeInterval,
        _ condition: () -> Bool
    ) throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            Thread.sleep(forTimeInterval: 0.05)
        }
        throw IntegrationTestError.timeout(label)
    }
}
