import CTorrent
import Foundation
import VertexKit

// MARK: - Lightweight Test Framework for CLT & CI

struct TestFailure: Error {
    let message: String
    let file: StaticString
    let line: UInt
}

final class TestRunner {
    struct TestRecord {
        let suite: String
        let name: String
        let duration: TimeInterval
        let failure: String?
    }

    nonisolated(unsafe) static var passed = 0
    nonisolated(unsafe) static var failed = 0
    nonisolated(unsafe) static var failures: [String] = []
    nonisolated(unsafe) static var records: [TestRecord] = []
    nonisolated(unsafe) static var suiteOrder: [String] = []
    nonisolated(unsafe) static var currentSuite = "Tests"

    static func beginSuite(_ name: String) {
        currentSuite = name
        if !suiteOrder.contains(name) {
            suiteOrder.append(name)
        }
    }

    static func run(_ name: String, _ testBlock: () throws -> Void, file: StaticString = #file, line: UInt = #line) {
        print("  • \(name)... ", terminator: "")
        fflush(stdout)
        let started = Date()
        let failureMessage: String?
        do {
            try testBlock()
            passed += 1
            failureMessage = nil
            print("\u{001B}[32m✓ PASS\u{001B}[0m")
        } catch let failure as TestFailure {
            failed += 1
            let detail = "    [\(name)] \(failure.message) (\(failure.file):\(failure.line))"
            failures.append(detail)
            failureMessage = "\(failure.message) (\(failure.file):\(failure.line))"
            print("\u{001B}[31m✗ FAIL\u{001B}[0m")
            print("\u{001B}[31m\(detail)\u{001B}[0m")
        } catch {
            failed += 1
            let detail = "    [\(name)] Unexpected error: \(error) (\(file):\(line))"
            failures.append(detail)
            failureMessage = "Unexpected error: \(error) (\(file):\(line))"
            print("\u{001B}[31m✗ ERROR\u{001B}[0m")
            print("\u{001B}[31m\(detail)\u{001B}[0m")
        }

        records.append(
            TestRecord(
                suite: currentSuite,
                name: name,
                duration: Date().timeIntervalSince(started),
                failure: failureMessage
            ))
    }

    static func writeJUnit(to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        func escape(_ value: String) -> String {
            value
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "'", with: "&apos;")
        }

        func timeString(_ value: TimeInterval) -> String {
            String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), value)
        }

        let totalTime = records.reduce(0) { $0 + $1.duration }
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        xml += "<testsuites tests=\"\(records.count)\" failures=\"\(failed)\" time=\""
        xml += timeString(totalTime) + "\">\n"

        for suite in suiteOrder {
            let suiteRecords = records.filter { $0.suite == suite }
            guard !suiteRecords.isEmpty else { continue }
            let suiteTime = suiteRecords.reduce(0) { $0 + $1.duration }
            let suiteFailures = suiteRecords.compactMap(\.failure).count
            xml += "  <testsuite name=\"\(escape(suite))\" tests=\"\(suiteRecords.count)\" "
            xml += "failures=\"\(suiteFailures)\" time=\"\(timeString(suiteTime))\">\n"
            for record in suiteRecords {
                xml += "    <testcase classname=\"\(escape(suite))\" name=\"\(escape(record.name))\" "
                xml += "time=\"\(timeString(record.duration))\">"
                if let failure = record.failure {
                    xml += "<failure message=\"\(escape(failure))\">\(escape(failure))</failure>"
                }
                xml += "</testcase>\n"
            }
            xml += "  </testsuite>\n"
        }

        xml += "</testsuites>\n"
        try xml.write(to: url, atomically: true, encoding: .utf8)
    }

    static func assertEqual<T: Equatable>(
        _ a: T, _ b: T, _ message: String = "", file: StaticString = #file, line: UInt = #line
    ) throws {
        if a != b {
            throw TestFailure(
                message: "Expected '\(b)', got '\(a)'" + (message.isEmpty ? "" : " (\(message))"),
                file: file,
                line: line
            )
        }
    }

    static func assertTrue(
        _ condition: Bool, _ message: String = "Expected true, got false", file: StaticString = #file,
        line: UInt = #line
    ) throws {
        if !condition {
            throw TestFailure(message: message, file: file, line: line)
        }
    }

    static func assertFalse(
        _ condition: Bool, _ message: String = "Expected false, got true", file: StaticString = #file,
        line: UInt = #line
    ) throws {
        if condition {
            throw TestFailure(message: message, file: file, line: line)
        }
    }

    @discardableResult
    static func assertNotNil<T>(
        _ value: T?, _ message: String = "Expected non-nil value", file: StaticString = #file, line: UInt = #line
    ) throws -> T {
        guard let value else {
            throw TestFailure(message: message, file: file, line: line)
        }
        return value
    }

    static func assertNil<T>(
        _ value: T?, _ message: String = "Expected nil value", file: StaticString = #file, line: UInt = #line
    ) throws {
        if value != nil {
            throw TestFailure(message: message, file: file, line: line)
        }
    }
}

// MARK: - Test Helpers

/// Runs a closure on the main actor from the synchronous test runner.
func onMain<T: Sendable>(_ body: @MainActor () throws -> T) rethrows -> T {
    try MainActor.assumeIsolated(body)
}

extension Torrent {
    static func test(
        id: String,
        name: String,
        stateCode: Int = 3,
        progress: Double = 0.0,
        size: Int64 = 1024,
        downloaded: Int64 = 0,
        uploaded: Int64 = 0,
        downloadRate: Int64 = 0,
        uploadRate: Int64 = 0,
        peers: Int = 0,
        seeds: Int = 0,
        eta: Int64 = 0,
        finished: Bool = false,
        seeding: Bool = false,
        paused: Bool = false,
        autoManaged: Bool = false,
        sequential: Bool = false,
        hasMetadata: Bool = true,
        savePath: String = "/tmp",
        ratio: Double = 0.0,
        added: Int64 = 0,
        error: String = "",
        v1ID: String? = nil,
        finishedSeconds: Int64 = 0,
        queuePosition: Int = -1
    ) -> Torrent {
        Torrent(
            id: id,
            name: name,
            stateCode: stateCode,
            progress: progress,
            size: size,
            downloaded: downloaded,
            uploaded: uploaded,
            downloadRate: downloadRate,
            uploadRate: uploadRate,
            peers: peers,
            seeds: seeds,
            eta: eta,
            finished: finished,
            seeding: seeding,
            paused: paused,
            autoManaged: autoManaged,
            sequential: sequential,
            hasMetadata: hasMetadata,
            savePath: savePath,
            ratio: ratio,
            added: added,
            error: error,
            v1ID: v1ID,
            finishedSeconds: finishedSeconds,
            queuePosition: queuePosition
        )
    }
}

extension String {
    /// Escapes what would break the hand-built JSON fixture: a torrent name
    /// containing a quote used to crash the whole test runner through `try!`.
    fileprivate var jsonEscaped: String {
        var result = ""
        result.reserveCapacity(count)
        for character in self {
            switch character {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default: result.append(character)
            }
        }
        return result
    }
}

extension VertexSnapshot {
    static func test(
        torrents: [Torrent] = [],
        stats: SessionStats = SessionStats(),
        proxy: ProxyInfo = ProxyInfo(),
        alertErrors: [String] = [],
        waiting: [(id: String, savePath: String)] = []
    ) -> VertexSnapshot {
        let waitingJSON = waiting.map {
            "{\"id\":\"\($0.id.jsonEscaped)\",\"name\":\"\",\"save_path\":\"\($0.savePath.jsonEscaped)\"}"
        }.joined(separator: ",")
        let proxyJSON = """
            {
                "enabled": \(proxy.enabled),
                "type": "\(proxy.type.jsonEscaped)",
                "hostname": "\(proxy.hostname.jsonEscaped)",
                "port": \(proxy.port),
                "auth": \(proxy.auth),
                "error": "\(proxy.error.jsonEscaped)",
                "errorCode": \(proxy.errorCode)
            }
            """
        let alertErrorsJSON = alertErrors.map { "\"\($0.jsonEscaped)\"" }
            .joined(separator: ",")
        let torrentsJSON = torrents.map { t in
            """
            {
                "id": "\(t.id.jsonEscaped)",
                "finished_seconds": \(t.finishedSeconds),
                "queue_position": \(t.queuePosition),
                "v1_id": \(t.v1ID.map { "\"\($0.jsonEscaped)\"" } ?? "null"),
                "name": "\(t.name.jsonEscaped)",
                "state_code": \(t.stateCode),
                "progress": \(t.progress),
                "size": \(t.size),
                "downloaded": \(t.downloaded),
                "uploaded": \(t.uploaded),
                "download_rate": \(t.downloadRate),
                "upload_rate": \(t.uploadRate),
                "peers": \(t.peers),
                "seeds": \(t.seeds),
                "eta": \(t.eta),
                "finished": \(t.finished),
                "seeding": \(t.seeding),
                "paused": \(t.paused),
                "auto_managed": \(t.autoManaged),
                "sequential": \(t.sequential),
                "has_metadata": \(t.hasMetadata),
                "save_path": "\(t.savePath.jsonEscaped)",
                "ratio": \(t.ratio),
                "added": \(t.added),
                "error": "\(t.error.jsonEscaped)"
            }
            """
        }.joined(separator: ",")

        let json = """
            {
                "download_rate": \(stats.downloadRate),
                "upload_rate": \(stats.uploadRate),
                "active": \(stats.active),
                "paused_count": \(stats.paused),
                "dht_nodes": \(stats.dhtNodes),
                "alert_error": "",
                "alert_errors": [\(alertErrorsJSON)],
                "waiting_torrents": [\(waitingJSON)],
                "proxy": \(proxyJSON),
                "listen_actual_port": \(stats.actualPort),
                "listening": \(stats.isListening),
                "bind_address": "\(stats.bindAddress.jsonEscaped)",
                "listen_error": "\(stats.listenError.jsonEscaped)",
                "portmap": {
                    "tcp": {"mapped": false, "external_port": 0, "transport": "", "error": ""},
                    "udp": {"mapped": false, "external_port": 0, "transport": "", "error": ""},
                    "error": ""
                },
                "port": \(stats.port),
                "torrents": [\(torrentsJSON)]
            }
            """
        return try! JSONDecoder().decode(VertexSnapshot.self, from: Data(json.utf8))
    }
}
