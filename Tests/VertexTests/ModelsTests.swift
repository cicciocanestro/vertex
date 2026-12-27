import Foundation
import VertexKit

enum ModelsTests {
    static func runAll() {
        print("\n\u{001B}[1m[Suite: ModelsTests]\u{001B}[0m")

        TestRunner.run("Snapshot JSON Decoding: parsing completo") {
            let json = """
                {
                    "download_rate": 1048576,
                    "upload_rate": 524288,
                    "active": 2,
                    "paused_count": 1,
                    "dht_nodes": 128,
                    "alert_error": "",
                    "listen_actual_port": 6881,
                    "listening": true,
                    "bind_address": "10.8.0.2",
                    "listen_error": "",
                    "portmap": {
                        "tcp": {"mapped": true, "external_port": 6881, "transport": "UPnP", "error": ""},
                        "udp": {"mapped": false, "external_port": 0, "transport": "", "error": ""},
                        "error": ""
                    },
                    "proxy": {
                        "enabled": true,
                        "type": "SOCKS5",
                        "hostname": "127.0.0.1",
                        "port": 1080
                    },
                    "port": 6881,
                    "torrents": [
                        {
                            "id": "abc123def456",
                            "name": "Ubuntu 24.04 LTS Desktop",
                            "state_code": 3,
                            "progress": 0.65,
                            "size": 4294967296,
                            "downloaded": 2791728742,
                            "uploaded": 104857600,
                            "download_rate": 1048576,
                            "upload_rate": 524288,
                            "peers": 42,
                            "seeds": 150,
                            "eta": 1433,
                            "finished": false,
                            "seeding": false,
                            "paused": false,
                            "sequential": true,
                            "has_metadata": true,
                            "save_path": "/Users/test/Downloads/Vertex",
                            "ratio": 0.037,
                            "added": 1729600000,
                            "error": ""
                        }
                    ]
                }
                """

            guard let data = json.data(using: .utf8) else {
                try TestRunner.assertTrue(false, "Impossibile convertire JSON in Data")
                return
            }

            let decoder = JSONDecoder()
            let snapshot = try decoder.decode(VertexSnapshot.self, from: data)

            try TestRunner.assertEqual(snapshot.downloadRate, 1_048_576)
            try TestRunner.assertEqual(snapshot.uploadRate, 524288)
            try TestRunner.assertEqual(snapshot.active, 2)
            try TestRunner.assertEqual(snapshot.dhtNodes, 128)
            try TestRunner.assertEqual(snapshot.alertError, "")
            try TestRunner.assertEqual(snapshot.listening, true)
            try TestRunner.assertEqual(snapshot.listenActualPort, 6881)
            try TestRunner.assertEqual(snapshot.portmap.tcp.mapped, true)
            try TestRunner.assertEqual(snapshot.portmap.tcp.externalPort, 6881)
            try TestRunner.assertEqual(snapshot.bindAddress, "10.8.0.2")
            try TestRunner.assertEqual(snapshot.listenError, "")
            try TestRunner.assertTrue(snapshot.stats.isBoundToAddress)
            try TestRunner.assertEqual(snapshot.stats.bindAddress, "10.8.0.2")
            try TestRunner.assertTrue(snapshot.stats.isProxyActive)
            try TestRunner.assertEqual(snapshot.stats.proxy.hostname, "127.0.0.1")
            try TestRunner.assertEqual(snapshot.stats.proxy.port, 1080)
            try TestRunner.assertFalse(snapshot.stats.proxy.hasError)
            try TestRunner.assertEqual(snapshot.stats.proxy.error, "")
            try TestRunner.assertEqual(snapshot.torrents.count, 1)

            let t = snapshot.torrents[0]
            try TestRunner.assertEqual(t.id, "abc123def456")
            try TestRunner.assertEqual(t.name, "Ubuntu 24.04 LTS Desktop")
            try TestRunner.assertEqual(t.stateCode, 3)
            try TestRunner.assertEqual(t.progress, 0.65)
            try TestRunner.assertEqual(t.size, 4_294_967_296)
            try TestRunner.assertEqual(t.peers, 42)
            try TestRunner.assertEqual(t.seeds, 150)
            try TestRunner.assertEqual(t.sequential, true)
            try TestRunner.assertEqual(t.hasMetadata, true)
            try TestRunner.assertEqual(t.error, "")
        }

        TestRunner.run("Snapshot JSON Decoding: ETA sconosciuta conserva -1") {
            // The C++ bridge emits -1 when the ETA cannot be computed (paused,
            // metadata, verification, no payload rate). The model must keep that
            // sentinel: clamping it to 0 made InspectorView show "Completato".
            let json = """
                {
                    "download_rate": 0,
                    "upload_rate": 0,
                    "active": 0,
                    "paused_count": 2,
                    "dht_nodes": 0,
                    "alert_error": "",
                    "listen_actual_port": 6881,
                    "listening": true,
                    "bind_address": "",
                    "listen_error": "",
                    "portmap": {
                        "tcp": {"mapped": false, "external_port": 0, "transport": "", "error": ""},
                        "udp": {"mapped": false, "external_port": 0, "transport": "", "error": ""},
                        "error": ""
                    },
                    "proxy": {
                        "enabled": false,
                        "type": "None",
                        "hostname": "",
                        "port": 0
                    },
                    "port": 6881,
                    "torrents": [
                        {
                            "id": "paused123456",
                            "name": "Torrent in pausa",
                            "state_code": 3,
                            "progress": 0.4,
                            "size": 1000,
                            "downloaded": 400,
                            "uploaded": 0,
                            "download_rate": 0,
                            "upload_rate": 0,
                            "peers": 0,
                            "seeds": 0,
                            "eta": -1,
                            "finished": false,
                            "seeding": false,
                            "paused": true,
                            "sequential": false,
                            "has_metadata": true,
                            "save_path": "/tmp",
                            "ratio": 0,
                            "added": 0,
                            "error": ""
                        },
                        {
                            "id": "metadata1234",
                            "name": "Torrent senza metadati",
                            "state_code": 2,
                            "progress": 0,
                            "size": 0,
                            "downloaded": 0,
                            "uploaded": 0,
                            "download_rate": 0,
                            "upload_rate": 0,
                            "peers": 3,
                            "seeds": 0,
                            "eta": -42,
                            "finished": false,
                            "seeding": false,
                            "paused": false,
                            "sequential": false,
                            "has_metadata": false,
                            "save_path": "/tmp",
                            "ratio": 0,
                            "added": 0,
                            "error": ""
                        }
                    ]
                }
                """
            guard let data = json.data(using: .utf8) else {
                try TestRunner.assertTrue(false, "Impossibile convertire JSON in Data")
                return
            }

            let snapshot = try JSONDecoder().decode(VertexSnapshot.self, from: data)
            try TestRunner.assertEqual(snapshot.torrents.count, 2)
            try TestRunner.assertEqual(snapshot.torrents[0].eta, -1)
            try TestRunner.assertEqual(Fmt.eta(snapshot.torrents[0].eta), "—")
            // Anything below -1 is clamped to the sentinel, never to 0.
            try TestRunner.assertEqual(snapshot.torrents[1].eta, -1)
            try TestRunner.assertEqual(Fmt.eta(snapshot.torrents[1].eta), "—")
        }

        TestRunner.run("PortMapSnapshot: errori TCP e UDP separati") {
            let json = """
                {
                    "tcp": {
                        "mapped": false,
                        "external_port": 0,
                        "transport": "",
                        "error": "UPnP: timeout"
                    },
                    "udp": {
                        "mapped": true,
                        "external_port": 6881,
                        "transport": "NAT-PMP",
                        "error": ""
                    },
                    "error": ""
                }
                """
            guard let data = json.data(using: .utf8) else {
                try TestRunner.assertTrue(false, "Impossibile convertire JSON in Data")
                return
            }

            let portmap = try JSONDecoder().decode(PortMapSnapshot.self, from: data)
            try TestRunner.assertEqual(portmap.tcp.error, "UPnP: timeout")
            try TestRunner.assertTrue(portmap.tcp.hasError)
            try TestRunner.assertFalse(portmap.tcp.mapped)
            try TestRunner.assertEqual(portmap.udp.error, "")
            try TestRunner.assertFalse(portmap.udp.hasError)
            try TestRunner.assertTrue(portmap.udp.mapped)
            try TestRunner.assertEqual(portmap.udp.transport, "NAT-PMP")
            try TestRunner.assertTrue(portmap.hasError)
        }

        TestRunner.run("TorrentDetail JSON Decoding") {
            let json = """
                {
                    "files": [
                        {
                            "index": 0,
                            "path": "ubuntu-24.04-desktop-arm64.iso",
                            "size": 4294967296,
                            "progress": 0.65,
                            "priority": 4
                        }
                    ],
                    "trackers": [
                        {
                            "url": "https://torrent.ubuntu.com/announce",
                            "verified": true,
                            "fails": 0,
                            "message": "OK",
                            "peers": 42,
                            "seeds": 150
                        }
                    ],
                    "metadata": true
                }
                """
            guard let data = json.data(using: .utf8) else {
                try TestRunner.assertTrue(false, "Impossibile convertire JSON in Data")
                return
            }

            let detail = try JSONDecoder().decode(TorrentDetail.self, from: data)
            try TestRunner.assertEqual(detail.metadata, true)
            try TestRunner.assertEqual(detail.trackers.count, 1)
            try TestRunner.assertEqual(detail.trackers[0].url, "https://torrent.ubuntu.com/announce")
            try TestRunner.assertEqual(detail.trackers[0].verified, true)
            try TestRunner.assertEqual(detail.trackers[0].fails, 0)
            try TestRunner.assertEqual(detail.files.count, 1)
            try TestRunner.assertEqual(detail.files[0].path, "ubuntu-24.04-desktop-arm64.iso")
            try TestRunner.assertEqual(detail.files[0].priority, 4)
            try TestRunner.assertEqual(detail.files[0].isWanted, true)
            try TestRunner.assertEqual(detail.peers.count, 0)

            let withPeersJSON = """
                {
                    "files": [],
                    "trackers": [],
                    "peers": [
                        {
                            "endpoint": "198.51.100.12:51413",
                            "client": "Vertex/1.14.2",
                            "progress": 0.85,
                            "download_rate": 262144,
                            "upload_rate": 65536,
                            "flags": "DUPE",
                            "source": "DHT"
                        }
                    ],
                    "metadata": true
                }
                """
            let withPeers = try JSONDecoder().decode(TorrentDetail.self, from: Data(withPeersJSON.utf8))
            try TestRunner.assertEqual(withPeers.peers.count, 1)
            try TestRunner.assertEqual(withPeers.peers[0].endpoint, "198.51.100.12:51413")
            try TestRunner.assertEqual(withPeers.peers[0].client, "Vertex/1.14.2")
            try TestRunner.assertEqual(withPeers.peers[0].progress, 0.85)
            try TestRunner.assertEqual(withPeers.peers[0].downloadRate, 262144)
            try TestRunner.assertEqual(withPeers.peers[0].uploadRate, 65536)
            try TestRunner.assertEqual(withPeers.peers[0].flags, "DUPE")
            try TestRunner.assertEqual(withPeers.peers[0].source, "DHT")

            let clampedFilesJSON = """
                {
                    "files": [
                        {"index": -5, "path": "clamped.bin", "size": -42, "progress": 2.5, "priority": 99}
                    ],
                    "trackers": [],
                    "metadata": true
                }
                """
            let clampedDetail = try JSONDecoder().decode(TorrentDetail.self, from: Data(clampedFilesJSON.utf8))
            try TestRunner.assertEqual(clampedDetail.files[0].index, 0)
            try TestRunner.assertEqual(clampedDetail.files[0].size, 0)
            try TestRunner.assertEqual(clampedDetail.files[0].progress, 1.0)
            try TestRunner.assertEqual(clampedDetail.files[0].priority, 7)
        }

        TestRunner.run("TorrentFilter: logica di filtraggio") {
            // States and flags as libtorrent actually reports them: a fully
            // downloaded torrent is a pure seeder (state 5, is_seeding true),
            // even when paused; state 4 only happens when some pieces are
            // filtered (files set to Skip).
            let activeDownloading = Torrent.test(id: "1", name: "T1", stateCode: 3)
            let pausedTorrent = Torrent.test(id: "2", name: "T2", stateCode: 3, paused: true)
            let seedingTorrent = Torrent.test(
                id: "3", name: "T3", stateCode: 5, uploadRate: 1024, finished: true, seeding: true)
            let pausedCompleted = Torrent.test(
                id: "4", name: "T4", stateCode: 5, finished: true, seeding: true, paused: true
            )
            let skippedFilesCompleted = Torrent.test(id: "5", name: "T5", stateCode: 4, finished: true)
            let checking = Torrent.test(id: "6", name: "T6", stateCode: 1)
            let idleCompleted = Torrent.test(
                id: "7", name: "T7", stateCode: 5, uploadRate: 0, finished: true, seeding: true)

            let all = [
                activeDownloading,
                pausedTorrent,
                seedingTorrent,
                pausedCompleted,
                skippedFilesCompleted,
                checking,
                idleCompleted,
            ]

            // A finished download with filtered pieces is "completato".
            try TestRunner.assertEqual(TorrentFilter.category(for: skippedFilesCompleted), .completed)
            try TestRunner.assertEqual(skippedFilesCompleted.phase, .completed)
            // An active seeder with upload > 0 is seeding.
            try TestRunner.assertEqual(TorrentFilter.category(for: seedingTorrent), .seeding)
            try TestRunner.assertEqual(seedingTorrent.phase, .seeding)
            // A finished torrent that is paused shows as .completedPaused phase (green ring with ⏸ icon, pill "Completato · In pausa") and categorizes in paused filter.
            try TestRunner.assertEqual(pausedCompleted.phase, .completedPaused)
            try TestRunner.assertEqual(TorrentFilter.category(for: pausedCompleted), .paused)
            // A finished torrent in seed with uploadRate == 0 shows as .completed phase (green ✓) and categorizes in completed.
            try TestRunner.assertEqual(idleCompleted.phase, .completed)
            try TestRunner.assertEqual(TorrentFilter.category(for: idleCompleted), .completed)

            let filteredDownloading = all.filter { TorrentFilter.downloading.matches($0) }
            try TestRunner.assertEqual(filteredDownloading.map(\.id), ["1", "6"])

            let filteredPaused = all.filter { TorrentFilter.paused.matches($0) }
            try TestRunner.assertEqual(filteredPaused.map(\.id), ["2", "4"])

            let filteredSeeding = all.filter { TorrentFilter.seeding.matches($0) }
            try TestRunner.assertEqual(filteredSeeding.map(\.id), ["3"])

            // "Completati" is the overlapping bucket: every finished torrent,
            // seeded ones included, so the chip is not empty for a normal
            // library (where every finished torrent is a seeder).
            let filteredCompleted = all.filter { TorrentFilter.completed.matches($0) }
            try TestRunner.assertEqual(filteredCompleted.map(\.id), ["3", "4", "5", "7"])
            try TestRunner.assertTrue(
                filteredCompleted.contains { TorrentFilter.seeding.matches($0) },
                "Un torrent in seed deve comparire anche tra i completati"
            )
            try TestRunner.assertFalse(
                filteredCompleted.contains { $0.id == "1" || $0.id == "2" || $0.id == "6" },
                "I torrent non finiti non sono completati"
            )

            // The three primary buckets plus the state-4 group are exclusive
            // and cover the whole list exactly once.
            let completedGroup = all.filter { TorrentFilter.category(for: $0) == .completed }
            try TestRunner.assertEqual(completedGroup.map(\.id), ["5", "7"])
            let exclusive = filteredDownloading + filteredPaused + filteredSeeding + completedGroup
            try TestRunner.assertEqual(exclusive.count, all.count)
            try TestRunner.assertEqual(Set(exclusive.map(\.id)), Set(all.map(\.id)))
            try TestRunner.assertFalse(filteredSeeding.contains { $0.id == "4" || $0.id == "5" || $0.id == "7" })

            let counts = TorrentListPipeline.applyWithCounts(
                to: all,
                filter: .all,
                search: "",
                sort: .recent
            ).counts
            try TestRunner.assertEqual(counts[.all, default: -1], 7)
            try TestRunner.assertEqual(counts[.downloading, default: -1], 2)
            try TestRunner.assertEqual(counts[.seeding, default: -1], 1)
            try TestRunner.assertEqual(counts[.paused, default: -1], 2)
            try TestRunner.assertEqual(counts[.completed, default: -1], 4)
        }

        TestRunner.run("FileListOrder: cartelle, numeri, dimensione e indici") {
            func file(_ index: Int, _ path: String, _ size: Int64) -> TorrentFile {
                TorrentFile(index: index, path: path, size: size, progress: 0, priority: 4)
            }
            let files = [
                file(0, "show/Episode 10.mkv", 300), file(1, "show/episode 2.mkv", 100),
                file(2, "show extras/a.srt", 300), file(3, "show/subs/a.srt", 5),
            ]
            func order(_ sort: FileSort, _ ascending: Bool) -> [Int] {
                FileListOrder.positions(of: files, sort: sort, ascending: ascending).map { files[$0].index }
            }

            // "show" stays whole even though "show extras/" sorts before "show/"
            // as a plain string; 2 comes before 10.
            try TestRunner.assertEqual(order(.name, true), [1, 0, 3, 2])
            try TestRunner.assertEqual(order(.name, false), [2, 3, 0, 1])
            // Equal sizes read A→Z in both directions.
            try TestRunner.assertEqual(order(.size, false), [0, 2, 1, 3])
            try TestRunner.assertEqual(order(.size, true), [3, 1, 0, 2])

            try TestRunner.assertTrue(
                FileListOrder.positions(of: [TorrentFile](), sort: .name, ascending: true).isEmpty)
            try TestRunner.assertEqual(FileSort.name.defaultAscending, true)
            try TestRunner.assertEqual(FileSort.size.defaultAscending, false)
        }

        TestRunner.run("TorrentListPipeline: filtro, ricerca e ordinamento") {
            let tA = Torrent.test(id: "A", name: "Alpha", progress: 0.1, size: 100, downloadRate: 50, added: 100)
            let tB = Torrent.test(id: "B", name: "Beta", progress: 0.9, size: 500, downloadRate: 500, added: 200)

            // `ascending: false` means "descending" for every criterion; the
            // filter bar asks for `defaultAscending` when the user picks one,
            // which is A→Z only for names.
            let byNameDescending = TorrentListPipeline.apply(to: [tA, tB], filter: .all, search: "", sort: .name)
            try TestRunner.assertEqual(byNameDescending.map(\.id), ["B", "A"])

            try TestRunner.assertEqual(TorrentSort.name.defaultAscending, true)
            try TestRunner.assertEqual(TorrentSort.recent.defaultAscending, false)
            try TestRunner.assertEqual(TorrentSort.size.defaultAscending, false)

            let byProgress = TorrentListPipeline.apply(to: [tA, tB], filter: .all, search: "", sort: .progress)
            try TestRunner.assertEqual(byProgress.first?.id, "B")

            let bySize = TorrentListPipeline.apply(to: [tA, tB], filter: .all, search: "", sort: .size)
            try TestRunner.assertEqual(bySize.first?.id, "B")

            let bySpeed = TorrentListPipeline.apply(to: [tA, tB], filter: .all, search: "", sort: .speed)
            try TestRunner.assertEqual(bySpeed.first?.id, "B")

            // Upload-only seeders must rank by combined throughput (downloadRate + uploadRate),
            // and ties must break deterministically by id.
            let seederOnly = Torrent.test(id: "S", name: "Seeder", downloadRate: 0, uploadRate: 1_200)
            let byCombinedSpeed = TorrentListPipeline.apply(
                to: [tA, tB, seederOnly], filter: .all, search: "", sort: .speed
            )
            try TestRunner.assertEqual(byCombinedSpeed.map(\.id), ["S", "B", "A"])

            let tie1 = Torrent.test(id: "id-1", name: "Same", size: 500, downloadRate: 100, added: 10)
            let tie2 = Torrent.test(id: "id-2", name: "Same", size: 500, downloadRate: 100, added: 10)
            let tieForward = TorrentListPipeline.apply(to: [tie2, tie1], filter: .all, search: "", sort: .speed)
            let tieReverse = TorrentListPipeline.apply(to: [tie1, tie2], filter: .all, search: "", sort: .speed)
            try TestRunner.assertEqual(tieForward.map(\.id), tieReverse.map(\.id))

            let byRecent = TorrentListPipeline.apply(to: [tA, tB], filter: .all, search: "", sort: .recent)
            try TestRunner.assertEqual(byRecent.first?.id, "B")

            // Ascending / inverted sort order for every criterion.
            let byNameAscending = TorrentListPipeline.apply(
                to: [tA, tB], filter: .all, search: "", sort: .name, ascending: true)
            try TestRunner.assertEqual(byNameAscending.map(\.id), ["A", "B"])

            // Names are compared with `localizedStandardCompare`: an uppercase
            // name must not sort before a lowercase one of the same letter.
            let lower = Torrent.test(id: "L", name: "alpha")
            let upper = Torrent.test(id: "U", name: "Beta")
            let caseInsensitive = TorrentListPipeline.apply(
                to: [upper, lower], filter: .all, search: "", sort: .name, ascending: true
            )
            try TestRunner.assertEqual(caseInsensitive.map(\.id), ["L", "U"])

            let byProgressAsc = TorrentListPipeline.apply(
                to: [tA, tB], filter: .all, search: "", sort: .progress, ascending: true)
            try TestRunner.assertEqual(byProgressAsc.first?.id, "A")

            let bySizeAsc = TorrentListPipeline.apply(
                to: [tA, tB], filter: .all, search: "", sort: .size, ascending: true)
            try TestRunner.assertEqual(bySizeAsc.first?.id, "A")

            let bySpeedAsc = TorrentListPipeline.apply(
                to: [tA, tB], filter: .all, search: "", sort: .speed, ascending: true)
            try TestRunner.assertEqual(bySpeedAsc.first?.id, "A")

            let byRecentAsc = TorrentListPipeline.apply(
                to: [tA, tB], filter: .all, search: "", sort: .recent, ascending: true)
            try TestRunner.assertEqual(byRecentAsc.first?.id, "A")

            let searched = TorrentListPipeline.apply(to: [tA, tB], filter: .all, search: "alp", sort: .name)
            try TestRunner.assertEqual(searched.map(\.id), ["A"])

            let paused = Torrent.test(id: "P", name: "Paused", paused: true)
            let filtered = TorrentListPipeline.apply(to: [tA, paused], filter: .paused, search: "", sort: .name)
            try TestRunner.assertEqual(filtered.map(\.id), ["P"])

            let result = TorrentListPipeline.applyWithCounts(
                to: [tA, paused],
                filter: .all,
                search: "",
                sort: .name,
                ascending: true
            )
            try TestRunner.assertEqual(result.torrents.map(\.id), ["A", "P"])
            try TestRunner.assertEqual(result.counts[.all, default: -1], 2)
            try TestRunner.assertEqual(result.counts[.downloading, default: -1], 1)
            try TestRunner.assertEqual(result.counts[.paused, default: -1], 1)
            try TestRunner.assertEqual(result.counts[.completed, default: -1], 0)
            try TestRunner.assertEqual(result.counts[.seeding, default: -1], 0)

            // Load smoke test: the list pipeline must stay linear enough for a
            // realistic library and keep the exclusive counts consistent.
            var many: [Torrent] = []
            many.reserveCapacity(5_000)
            for index in 0..<5_000 {
                many.append(
                    Torrent.test(
                        id: String(index),
                        name: "Torrent \(index)",
                        progress: Double(index % 100) / 100,
                        size: Int64(index),
                        downloadRate: Int64(index % 7),
                        finished: index % 3 == 0,
                        paused: index % 5 == 0,
                        added: Int64(index)
                    ))
            }
            let load = TorrentListPipeline.applyWithCounts(
                to: many,
                filter: .all,
                search: "Torrent",
                sort: .name
            )
            // No wall-clock assertion: a seconds threshold on a shared CI runner
            // is a flake generator, not a regression test.
            try TestRunner.assertEqual(load.torrents.count, 5_000)
            try TestRunner.assertEqual(load.counts[.all, default: -1], 5_000)
        }

        TestRunner.run("Coda: fase queued, categoria e decodifica") {
            // libtorrent pauses the torrents that do not fit in the active limit
            // and keeps them auto-managed: that is the queued state.
            let queued = Torrent.test(
                id: "Q", name: "Queued", paused: true, autoManaged: true
            )
            let queuedSeed = Torrent.test(
                id: "QS", name: "QueuedSeed", stateCode: 5, finished: true,
                seeding: true, paused: true, autoManaged: true
            )
            let manualPause = Torrent.test(
                id: "P", name: "Paused", paused: true, autoManaged: false
            )

            try TestRunner.assertEqual(queued.phase, .queued)
            try TestRunner.assertTrue(queued.isQueued)
            try TestRunner.assertEqual(manualPause.phase, .paused)
            try TestRunner.assertFalse(manualPause.isQueued)

            // The queue does not invent a new bucket: a waiting torrent belongs to
            // the list it will run in, and "Paused" keeps meaning "paused by you".
            try TestRunner.assertEqual(TorrentFilter.category(for: queued), .downloading)
            try TestRunner.assertEqual(TorrentFilter.category(for: queuedSeed), .seeding)
            try TestRunner.assertEqual(TorrentFilter.category(for: manualPause), .paused)
            try TestRunner.assertTrue(TorrentFilter.downloading.matches(queued))
            try TestRunner.assertFalse(TorrentFilter.paused.matches(queued))

            try TestRunner.assertEqual(TorrentPhase.queued.label, L("In coda"))

            // A blocked network replaces only the states that claim to be exchanging data.
            for phase in [TorrentPhase.downloading, .metadata, .seeding] {
                try TestRunner.assertEqual(phase.statusLabel(networkBlocked: true), L("Rete bloccata"))
                try TestRunner.assertEqual(phase.statusLabel(networkBlocked: false), phase.label)
            }
            for phase in [TorrentPhase.checking, .completed, .completedPaused, .paused, .queued] {
                try TestRunner.assertEqual(phase.statusLabel(networkBlocked: true), phase.label)
            }

            let withFlag = """
                {"id":"a","name":"A","state_code":3,"progress":0.1,"size":10,"downloaded":1,
                 "uploaded":0,"download_rate":0,"upload_rate":0,"peers":0,"seeds":0,"eta":-1,
                 "finished":false,"seeding":false,"paused":true,"auto_managed":true,
                 "sequential":false,"has_metadata":true,"save_path":"/tmp","ratio":0,"added":0,
                 "error":""}
                """
            let decoded = try JSONDecoder().decode(Torrent.self, from: Data(withFlag.utf8))
            try TestRunner.assertTrue(decoded.autoManaged)
            try TestRunner.assertEqual(decoded.phase, .queued)

            let withoutFlag = withFlag.replacingOccurrences(of: "\"auto_managed\":true,", with: "")
            let legacy = try JSONDecoder().decode(Torrent.self, from: Data(withoutFlag.utf8))
            try TestRunner.assertFalse(legacy.autoManaged)
            try TestRunner.assertEqual(legacy.phase, .paused)
        }

        TestRunner.run("Modelli: limiti per torrent e contatori di sessione tollerano campi assenti") {
            // A snapshot produced before this feature has neither field: it must
            // decode to the "unlimited" sentinel instead of failing the poll.
            let legacyJSON = """
                {"id":"a","name":"A","state_code":3,"progress":1.0,"size":10,"downloaded":10,
                 "uploaded":2,"download_rate":0,"upload_rate":0,"peers":1,"seeds":2,"eta":0,
                 "finished":true,"seeding":false,"paused":false,
                 "sequential":false,"has_metadata":true,"save_path":"/tmp","ratio":0.2,"added":0,
                 "error":""}
                """
            let legacy = try JSONDecoder().decode(Torrent.self, from: Data(legacyJSON.utf8))
            try TestRunner.assertEqual(legacy.downloadLimitBytes, -1)
            try TestRunner.assertEqual(legacy.uploadLimitBytes, -1)
            try TestRunner.assertFalse(legacy.hasTorrentLimit)

            let limitedJSON = legacyJSON.replacingOccurrences(
                of: "\"error\":\"\"",
                with: "\"error\":\"\",\"download_limit\":262144,\"upload_limit\":0"
            )
            let limited = try JSONDecoder().decode(Torrent.self, from: Data(limitedJSON.utf8))
            try TestRunner.assertEqual(limited.downloadLimitBytes, 262_144)
            // 0 is the "explicitly cleared" value from libtorrent: it is not a cap.
            try TestRunner.assertEqual(limited.uploadLimitBytes, 0)
            try TestRunner.assertTrue(limited.hasTorrentLimit)

            // Session counters: absent keys decode as nil, not as zero.
            let counters = try JSONDecoder().decode(
                SessionCounters.self,
                from: Data(#"{"peers_connected":3,"payload_down":null}"#.utf8)
            )
            try TestRunner.assertEqual(counters.peersConnected, 3)
            try TestRunner.assertNil(counters.payloadDown)
            try TestRunner.assertNil(counters.diskQueue)
            try TestRunner.assertTrue(counters.hasSample)

            let emptyCounters = try JSONDecoder().decode(SessionCounters.self, from: Data("{}".utf8))
            try TestRunner.assertFalse(emptyCounters.hasSample)
        }

        TestRunner.run("Navigazione da tastiera: limiti della lista") {
            try TestRunner.assertNil(TorrentListNavigation.nextIndex(current: nil, count: 0, delta: 1))
            try TestRunner.assertEqual(TorrentListNavigation.nextIndex(current: nil, count: 3, delta: 1), 0)
            try TestRunner.assertEqual(TorrentListNavigation.nextIndex(current: 0, count: 3, delta: -1), 0)
            try TestRunner.assertEqual(TorrentListNavigation.nextIndex(current: 2, count: 3, delta: 1), 2)
            try TestRunner.assertEqual(TorrentListNavigation.nextIndex(current: 1, count: 3, delta: -1), 0)
            try TestRunner.assertEqual(TorrentListNavigation.nextIndex(current: 1, count: 3, delta: 1), 2)
        }

        TestRunner.run("RuntimeErrorLocalizer: traduzione errori torrent, proxy e portmap") {
            let diskFull = Torrent.test(id: "1", name: "Disk", error: "No space left on device")
            try TestRunner.assertEqual(diskFull.error, "No space left on device")
            try TestRunner.assertEqual(diskFull.localizedError, L("Spazio su disco insufficiente."))

            let hashErr = Torrent.test(id: "2", name: "Hash", error: "hash check failed")
            try TestRunner.assertEqual(hashErr.localizedError, L("Verifica dati non riuscita (pezzi corrotti)."))

            let socksAuth = ProxyInfo(
                enabled: true, type: "SOCKS5", hostname: "127.0.0.1", port: 1080, auth: true,
                error: "SOCKS authentication error")
            try TestRunner.assertEqual(socksAuth.localizedError, L("Autenticazione SOCKS5 rifiutata"))

            let socksGeneral = ProxyInfo(
                enabled: true, type: "SOCKS5", hostname: "127.0.0.1", port: 1080, error: "SOCKS general failure")
            try TestRunner.assertEqual(socksGeneral.localizedError, L("Errore generale del proxy SOCKS5"))

            let upnpTimeout = PortMapInfo(error: "UPnP: timeout")
            try TestRunner.assertEqual(upnpTimeout.error, "UPnP: timeout")
            try TestRunner.assertEqual(upnpTimeout.localizedError, "UPnP: " + L("tempo scaduto"))

            let natpmpAuth = PortMapInfo(
                error: "NAT-PMP: not authorized to create port map (enable NAT-PMP on your router)")
            try TestRunner.assertEqual(
                natpmpAuth.localizedError,
                "NAT-PMP: " + L("non autorizzato (abilita NAT-PMP sul router)")
            )
            try TestRunner.assertEqual(
                RuntimeErrorLocalizer.torrent("Impossibile salvare i dati di ripresa."),
                L("Impossibile salvare i dati di ripresa.")
            )
        }

        TestRunner.run("SessionController: errori di decoding osservabili") {
            let snapshot = SessionController.decodeSnapshot(Data("{}".utf8))
            try TestRunner.assertNil(snapshot.snapshot)
            try TestRunner.assertNotNil(snapshot.problem)

            let detail = SessionController.decodeDetail(Data("not-json".utf8))
            try TestRunner.assertNil(detail.detail)
            try TestRunner.assertNotNil(detail.problem)
        }

        TestRunner.run("TorrentListSelection: clic singolo, Cmd-clic, Shift-clic e Cmd-A") {
            let visible = ["t1", "t2", "t3", "t4", "t5"]

            let first = TorrentListSelection.handleClick(
                on: "t2", in: visible, current: [], anchor: nil, command: false, shift: false
            )
            try TestRunner.assertEqual(first.selectedIDs, ["t2"])
            try TestRunner.assertEqual(first.anchorID, "t2")

            // Cmd-click adds without clearing
            let cmdAdd = TorrentListSelection.handleClick(
                on: "t4", in: visible, current: first.selectedIDs, anchor: first.anchorID, command: true, shift: false
            )
            try TestRunner.assertEqual(cmdAdd.selectedIDs, ["t2", "t4"])
            try TestRunner.assertEqual(cmdAdd.anchorID, "t4")

            // Cmd-click on an already selected item removes it
            let cmdRemove = TorrentListSelection.handleClick(
                on: "t4", in: visible, current: cmdAdd.selectedIDs, anchor: cmdAdd.anchorID, command: true, shift: false
            )
            try TestRunner.assertEqual(cmdRemove.selectedIDs, ["t2"])

            // Shift-click selects contiguous range from anchor ("t2" -> "t5")
            let shiftRange = TorrentListSelection.handleClick(
                on: "t5", in: visible, current: ["t2"], anchor: "t2", command: false, shift: true
            )
            try TestRunner.assertEqual(shiftRange.selectedIDs, ["t2", "t3", "t4", "t5"])
            try TestRunner.assertEqual(shiftRange.anchorID, "t2")

            // Reverse Shift-click ("t2" -> "t1")
            let reverseRange = TorrentListSelection.handleClick(
                on: "t1", in: visible, current: shiftRange.selectedIDs, anchor: shiftRange.anchorID, command: false,
                shift: true
            )
            try TestRunner.assertEqual(reverseRange.selectedIDs, ["t1", "t2"])

            // Select All
            let all = TorrentListSelection.selectAll(in: visible, currentAnchor: "t2")
            try TestRunner.assertEqual(all.selectedIDs, Set(visible))
            try TestRunner.assertEqual(all.anchorID, "t2")
        }

        TestRunner.run("TorrentListSelection: la selezione dei comandi di riga ignora i torrent non più visibili") {
            let visible = [
                Torrent.test(id: "t1", name: "uno"),
                Torrent.test(id: "t2", name: "due"),
                Torrent.test(id: "t3", name: "tre"),
            ]

            // t9 left the filtered list (e.g. it finished while "In download"
            // was active) but is still in the engine's selection.
            let selected = TorrentListSelection.visibleSelection(
                in: visible, selectedIDs: ["t3", "t1", "t9"])
            try TestRunner.assertEqual(selected.map(\.id), ["t1", "t3"], "Ordine di lista, senza t9")

            // Only one visible row left: the row action must treat it as a
            // single selection, not as a batch that includes an invisible torrent.
            let single = TorrentListSelection.visibleSelection(in: visible, selectedIDs: ["t2", "t9"])
            try TestRunner.assertEqual(single.map(\.id), ["t2"])

            try TestRunner.assertTrue(
                TorrentListSelection.visibleSelection(in: visible, selectedIDs: []).isEmpty,
                "Nessuna selezione")
            try TestRunner.assertTrue(
                TorrentListSelection.visibleSelection(in: visible, selectedIDs: ["t9"]).isEmpty,
                "Selezione fuori dalla lista")
            try TestRunner.assertTrue(
                TorrentListSelection.visibleSelection(in: [], selectedIDs: ["t1"]).isEmpty,
                "Lista vuota")
        }

        TestRunner.run("Snapshot: coda degli errori asincroni") {
            let json = """
                {
                    "download_rate": 0, "upload_rate": 0, "active": 0, "paused_count": 0,
                    "dht_nodes": 0, "alert_error": "secondo", "alert_errors": ["primo", "secondo"],
                    "listen_actual_port": 0, "listening": false, "bind_address": "",
                    "listen_error": "",
                    "portmap": {
                        "tcp": {"mapped": false, "external_port": 0, "transport": "", "error": ""},
                        "udp": {"mapped": false, "external_port": 0, "transport": "", "error": ""},
                        "error": ""
                    },
                    "port": 0, "torrents": []
                }
                """
            let snapshot = try JSONDecoder().decode(VertexSnapshot.self, from: Data(json.utf8))
            try TestRunner.assertEqual(snapshot.alertErrors, ["primo", "secondo"])
            try TestRunner.assertEqual(snapshot.alertError, "secondo")

            // Older payloads without the array keep working.
            let legacy = json.replacingOccurrences(
                of: "\"alert_error\": \"secondo\", \"alert_errors\": [\"primo\", \"secondo\"],",
                with: "\"alert_error\": \"unico\","
            )
            let fallback = try JSONDecoder().decode(VertexSnapshot.self, from: Data(legacy.utf8))
            try TestRunner.assertEqual(fallback.alertErrors, [])
            try TestRunner.assertEqual(fallback.alertError, "unico")
        }

        TestRunner.run("Modelli: stateCode 4 senza finished, saturazione velocità, NaN e tracker multi-tier") {
            let allSkipped = Torrent.test(id: "skip-all", name: "Skipped", stateCode: 4, finished: false)
            try TestRunner.assertEqual(allSkipped.phase, .downloading)
            try TestRunner.assertEqual(TorrentFilter.category(for: allSkipped), .downloading)
            try TestRunner.assertFalse(TorrentFilter.completed.matches(allSkipped))

            let allSkippedPaused = Torrent.test(
                id: "skip-paused", name: "SkippedPaused", stateCode: 4, finished: false, paused: true
            )
            try TestRunner.assertEqual(allSkippedPaused.phase, .paused)
            try TestRunner.assertEqual(TorrentFilter.category(for: allSkippedPaused), .paused)

            let queuedCompleted = Torrent.test(
                id: "queued-done", name: "QueuedDone", stateCode: 4,
                finished: true, seeding: false, paused: true, autoManaged: true
            )
            try TestRunner.assertEqual(queuedCompleted.phase, .queued)
            try TestRunner.assertEqual(TorrentFilter.category(for: queuedCompleted), .completed)

            let extremeA = Torrent.test(
                id: "ext-a", name: "ExtremeA", downloadRate: Int64.max, uploadRate: Int64.max
            )
            let extremeB = Torrent.test(
                id: "ext-b", name: "ExtremeB", downloadRate: Int64.max - 1, uploadRate: Int64.max
            )
            let sortedExtreme = TorrentListPipeline.apply(
                to: [extremeB, extremeA], filter: .all, search: "", sort: .speed
            )
            try TestRunner.assertEqual(sortedExtreme.map(\.id), ["ext-a", "ext-b"])

            let nanTorrent = Torrent.test(id: "nan", name: "NaN", progress: .nan, ratio: .infinity)
            try TestRunner.assertEqual(nanTorrent.progress, 0)
            try TestRunner.assertEqual(nanTorrent.displayProgress, 0)
            try TestRunner.assertEqual(nanTorrent.ratio, 0)

            let nanFile = TorrentFile(index: 0, path: "f.bin", size: 10, progress: .nan, priority: 4)
            try TestRunner.assertEqual(nanFile.progress, 0)

            let infPeer = TorrentPeer(
                endpoint: "1.2.3.4:1", client: "c", progress: .infinity,
                downloadRate: -1, uploadRate: -1, flags: "", source: ""
            )
            try TestRunner.assertEqual(infPeer.progress, 0)

            let tier0 = TorrentTracker(
                url: "udp://tracker.example:6969/announce", verified: true, fails: 0,
                message: "", peers: 1, seeds: 1, tier: 0
            )
            let tier1 = TorrentTracker(
                url: "udp://tracker.example:6969/announce", verified: false, fails: 1,
                message: "", peers: 0, seeds: 0, tier: 1
            )
            try TestRunner.assertFalse(tier0.id == tier1.id, "Tracker su tier diversi devono avere id distinti")

            let dupTrackersJSON = """
                {
                    "files": [],
                    "trackers": [
                        {"url": "udp://dup.example:6969/announce", "verified": true, "fails": 0, "peers": 1, "seeds": 1},
                        {"url": "udp://dup.example:6969/announce", "verified": false, "fails": 2, "peers": 0, "seeds": 0}
                    ],
                    "metadata": true
                }
                """
            let dupDetail = try JSONDecoder().decode(TorrentDetail.self, from: Data(dupTrackersJSON.utf8))
            try TestRunner.assertEqual(Set(dupDetail.trackers.map(\.id)).count, 2)

            // A tier at Int.max must neither overflow nor loop forever when
            // disambiguating: the bump wraps to 0 and ids stay distinct.
            let maxTierJSON = """
                {
                    "files": [],
                    "trackers": [
                        {"url": "udp://max.example:6969/announce", "verified": true, "fails": 0, "peers": 1, "seeds": 1, "tier": 9223372036854775807},
                        {"url": "udp://max.example:6969/announce", "verified": false, "fails": 0, "peers": 1, "seeds": 1, "tier": 9223372036854775807},
                        {"url": "udp://max.example:6969/announce", "verified": false, "fails": 0, "peers": 1, "seeds": 1, "tier": 9223372036854775807}
                    ],
                    "metadata": true
                }
                """
            let maxTierDetail = try JSONDecoder().decode(TorrentDetail.self, from: Data(maxTierJSON.utf8))
            try TestRunner.assertEqual(Set(maxTierDetail.trackers.map(\.id)).count, 3)
        }

        TestRunner.run("Formatters, TorrentInput e EXDEV: soglie arrotondamento e validazione URL tracker") {
            let nearMegabyte = Fmt.bytes(999_950)
            try TestRunner.assertTrue(
                nearMegabyte == "1.0 MB" || nearMegabyte == "1,0 MB",
                "999_950 byte deve arrotondare a 1.0 MB, ottenuto: \(nearMegabyte)"
            )
            try TestRunner.assertEqual(Fmt.bytes(99_960), "100 KB")

            let p996 = Fmt.percent(0.996)
            try TestRunner.assertTrue(
                p996 == "99.6%" || p996 == "99,6%",
                "0.996 deve formattare a 99.6%, ottenuto: \(p996)"
            )
            let p9999 = Fmt.percent(0.9999)
            try TestRunner.assertTrue(
                p9999 == "99.9%" || p9999 == "99,9%",
                "Valori < 1.0 non devono mostrare 100%, ottenuto: \(p9999)"
            )
            try TestRunner.assertEqual(Fmt.percent(1.0), "100%")
            try TestRunner.assertEqual(Fmt.percent(.nan), "0%")
            let nanRatio = Fmt.ratio(.nan)
            try TestRunner.assertTrue(nanRatio == "0.00" || nanRatio == "0,00")

            try TestRunner.assertFalse(TorrentInput.isValidTrackerURL(""))
            try TestRunner.assertFalse(TorrentInput.isValidTrackerURL("://foo"))
            try TestRunner.assertFalse(TorrentInput.isValidTrackerURL("1http://tracker.example/announce"))
            try TestRunner.assertFalse(TorrentInput.isValidTrackerURL("http://"))
            try TestRunner.assertFalse(TorrentInput.isValidTrackerURL("http:///announce"))
            try TestRunner.assertFalse(TorrentInput.isValidTrackerURL("http://:8080/announce"))
            try TestRunner.assertFalse(TorrentInput.isValidTrackerURL("http://[]/announce"))
            try TestRunner.assertFalse(TorrentInput.isValidTrackerURL("http://tracker example/announce"))
            try TestRunner.assertTrue(TorrentInput.isValidTrackerURL("udp://tracker.example:6969/announce"))
            try TestRunner.assertTrue(TorrentInput.isValidTrackerURL("https://[::1]:8443/announce"))
            try TestRunner.assertFalse(TrackerInput.canAdd("://foo", existing: []))
            try TestRunner.assertFalse(TrackerInput.canAdd("http://", existing: []))
            try TestRunner.assertTrue(TrackerInput.canAdd("udp://tracker.example:6969/announce", existing: []))

            try TestRunner.assertEqual(
                RuntimeErrorLocalizer.torrent("Invalid cross-device link"),
                L("Errore di lettura o scrittura sul disco.")
            )
        }

        TestRunner.run("Modelli v1.17.15: proxy fail-closed attivo, peer I2P duplicati, clamp init e selezione") {
            // #14: fail-closed proxy clears hostname/port while keeping enabled == true.
            let failClosedStats = SessionStats(
                proxy: ProxyInfo(
                    enabled: true,
                    type: "SOCKS5",
                    hostname: "",
                    port: 0,
                    error: "Host proxy non valido"
                )
            )
            try TestRunner.assertTrue(
                failClosedStats.isProxyActive,
                "isProxyActive deve restare true quando il proxy è in guardia fail-closed"
            )
            try TestRunner.assertFalse(SessionStats().isProxyActive)

            // P3 #6: direct Torrent.init clamps progress to [0, 1] and non-negative finite ratio.
            let overTorrent = Torrent.test(id: "over", name: "Over", progress: 1.75, ratio: -3.5)
            try TestRunner.assertEqual(overTorrent.progress, 1.0)
            try TestRunner.assertEqual(overTorrent.ratio, 0.0)
            let underTorrent = Torrent.test(id: "under", name: "Under", progress: -0.25, ratio: .infinity)
            try TestRunner.assertEqual(underTorrent.progress, 0.0)
            try TestRunner.assertEqual(underTorrent.ratio, 0.0)

            // #15: duplicate peer endpoints (e.g. multiple "i2p" peers) receive distinct IDs,
            // while unique endpoints keep id == endpoint.
            let peersJSON = """
                {
                    "files": [],
                    "trackers": [],
                    "peers": [
                        {"endpoint": "i2p", "client": "I2PSnark", "progress": 0.5},
                        {"endpoint": "i2p", "client": "BiglyBT", "progress": 0.8},
                        {"endpoint": "198.51.100.4:6881", "client": "Transmission", "progress": 1.0}
                    ],
                    "metadata": true
                }
                """
            let peerDetail = try JSONDecoder().decode(TorrentDetail.self, from: Data(peersJSON.utf8))
            try TestRunner.assertEqual(peerDetail.peers.count, 3)
            try TestRunner.assertEqual(peerDetail.peers[0].id, "i2p")
            try TestRunner.assertEqual(peerDetail.peers[1].id, "i2p#2")
            try TestRunner.assertEqual(peerDetail.peers[1].endpoint, "i2p")
            try TestRunner.assertEqual(peerDetail.peers[2].id, "198.51.100.4:6881")
            try TestRunner.assertEqual(Set(peerDetail.peers.map(\.id)).count, 3)

            // P3 #3: ⌘-deselecting the anchor selects the first remaining visible ID deterministically.
            let visible = (0..<12).map { "row-\($0)" }
            let selectedSet = Set(["row-9", "row-3", "row-7", "row-5"])
            let afterCmdDeselect = TorrentListSelection.handleClick(
                on: "row-5",
                in: visible,
                current: selectedSet,
                anchor: "row-5",
                command: true,
                shift: false
            )
            try TestRunner.assertEqual(afterCmdDeselect.selectedIDs, ["row-3", "row-7", "row-9"])
            try TestRunner.assertEqual(
                afterCmdDeselect.anchorID,
                "row-3",
                "L'anchor sostitutivo deve seguire l'ordine visibile e non Set.first"
            )

            // #9: pruning selection against filtered/searched visible IDs removes hidden rows.
            let prunedHiddenAnchor = TorrentListSelection.pruned(
                current: ["a", "b", "c"],
                anchor: "a",
                visibleIDs: ["b", "c", "d"]
            )
            try TestRunner.assertEqual(prunedHiddenAnchor.selectedIDs, ["b", "c"])
            try TestRunner.assertEqual(prunedHiddenAnchor.anchorID, "b")

            let prunedKeptAnchor = TorrentListSelection.pruned(
                current: ["a", "b", "c"],
                anchor: "c",
                visibleIDs: ["b", "c"]
            )
            try TestRunner.assertEqual(prunedKeptAnchor.selectedIDs, ["b", "c"])
            try TestRunner.assertEqual(prunedKeptAnchor.anchorID, "c")

            let prunedAllHidden = TorrentListSelection.pruned(
                current: ["a", "b"],
                anchor: "a",
                visibleIDs: ["x", "y"]
            )
            try TestRunner.assertTrue(prunedAllHidden.selectedIDs.isEmpty)
            try TestRunner.assertNil(prunedAllHidden.anchorID)
        }
    }
}
