# Vertex

[Italiano](README.it.md) · **English**

**Native macOS BitTorrent client**, written in SwiftUI and powered by libtorrent 2.1.
No Electron, no ads, no telemetry. Open source under the MIT license.

[![Release](https://img.shields.io/github/v/release/cicciocanestro/vertex?display_name=tag&sort=semver)](https://github.com/cicciocanestro/vertex/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-macOS%2015%2B%20arm64-lightgrey)](#requirements)
[![CI](https://github.com/cicciocanestro/vertex/actions/workflows/ci.yml/badge.svg)](https://github.com/cicciocanestro/vertex/actions/workflows/ci.yml)

![Vertex interface](docs/screenshot.jpg)

## Download

> **Note:** the published build is signed with a stable self-signed identity and is not
> notarized. The first launch on another Mac may still ask for confirmation; see
> [Signing and notarization](#signing-and-notarization).

### Homebrew (recommended)

```bash
brew install --cask cicciocanestro/tap/vertex
```

*(On Homebrew 7+, if prompted when using the tap for the first time, run `brew trust cicciocanestro/tap` first).*
The Cask automatically clears the quarantine attribute on installation, so Vertex launches immediately without the Gatekeeper confirmation dialog.

To upgrade to a newer release:

```bash
brew upgrade --cask cicciocanestro/tap/vertex
```

### Direct DMG

[**Download the latest DMG**](https://github.com/cicciocanestro/vertex/releases/latest)

1. Open the DMG.
2. Drag **Vertex** into **Applications**.
3. On first launch, macOS may ask for confirmation (see below).

### Signing and notarization

The current release is **signed with a stable self-signed identity and is not notarized**.
On another Mac, Gatekeeper may block the first launch:

- right-click **Vertex** in Finder and choose **Open**, or
- go to **System Settings → Privacy & Security** and choose **Open Anyway**.

Developer ID signing, hardened runtime and Apple notarization are the next distribution
step. The build already supports them: `VERTEX_SIGN_IDENTITY` selects the signing identity
(Developer ID builds get the hardened runtime and timestamp) and `Scripts/notarize.sh`
submits the DMG to `notarytool` and staples the ticket. Until a Developer ID certificate is
available, the release keeps the self-signed identity above, so expect this one-time
confirmation.

#### Stable identity without a Developer account

A signature that changes on every build makes macOS see each update as a different
application and ask again for Keychain access (the SOCKS5 password lives there). The release
therefore uses a self-signed code-signing certificate, which gives the bundle a stable
identity across builds with no Apple account required:

```bash
VERTEX_SIGN_P12_PASSWORD='choose-a-password' ./Scripts/make-signing-cert.sh
# Add as repository secrets:
#   VERTEX_SIGN_P12           the base64 printed by the script
#   VERTEX_SIGN_P12_PASSWORD  the password above
#   VERTEX_SIGN_IDENTITY      Vertex Self-Signed
```

The workflow imports the certificate in a temporary keychain and removes it at the end.
Gatekeeper still warns because Apple does not trust the certificate: removing that warning
requires a Developer ID and notarization.

> **Release provenance:** tagged builds attach a GitHub build-provenance
> attestation to the DMG, the release job verifies it before publishing, and
> the Homebrew tap promotes a release only after a 24-hour cooldown. Releases
> are intended to be immutable once published; enable them under repository
> Settings \u2192 General \u2192 Immutable releases (the CLI cannot toggle this).

### Requirements

- **macOS 15.0 (Sequoia)** or later.
- **Apple Silicon (arm64)**. The current build is not universal; Intel is not supported yet.

Verify the download with the published checksum:

```bash
shasum -a 256 -c Vertex-*.dmg.sha256
```

## Features

- Native **SwiftUI** interface with light, dark and system appearance.
- **libtorrent 2.1** engine: DHT, PEX, LSD, UPnP/NAT-PMP, HTTP/UDP trackers, magnet links,
  v1 and v2 torrents.
- Add from magnet links, `.torrent` files, drag and drop, clipboard, Finder or browser.
- Search, filters, sorting and an inspector with statistics, files (Do not download/Normal/High priorities), live peers and trackers.
- **Peer country flags, offline**: each connected peer shows its country flag (IPv4 or IPv6)
  or a local-network badge, with instant hover tooltips explaining country/local network,
  connection state flags (`D`, `U`, `S`, `I`, `P`, `E`, …) and discovery source (`Tracker`,
  `PEX`, `DHT`, `LSD`). The tables ship inside the app (DB-IP Lite, CC BY 4.0), so there
  is no lookup request and no peer address ever leaves the machine.
- Multi-selection (`⌘`-click, `⇧`-click, `⌘A`) with batch pause/resume and removal, plus optional macOS completion notifications (when signed with a Developer ID).
- Pause/resume, sequential download, resume data and visible error details.
- **Per-torrent speed limits**: cap download and upload for a single torrent (or a whole selection) from the row menu or the inspector; the value is persisted and reapplied after a restart, and a speedometer badge marks capped rows.
- **Statistics tab**: per-torrent transfer figures plus session counters sampled from libtorrent (connected/TCP/uTP peers, payload, IP overhead, DHT nodes, disk queue and cache, uTP losses and timeouts, queued tracker announces).
- **Watch folder**: monitor a folder for incoming `.torrent` files, start them automatically and move imported files safely to the macOS Trash.
- **Menu bar item & Reduced speed mode**: native AppKit status-bar indicator with live speeds, pause/resume all, one-click temporary speed limits (*Turtle* mode, also in the bottom status bar) and window reopen after closing.
- Global speed limits, a configurable ceiling on simultaneous peer connections (400 by default, applied at runtime), active torrent queue, listening port, DHT, PEX, LSD, UPnP/NAT-PMP and hot-swappable uTP controls. The app raises its own file-descriptor limit at launch so the connection ceiling is actually reachable.
- **Refreshed UI**: settings sidebar, resizable inspector, per-row state pills (including queued and completed states), wide-window
  columns, actionable toasts and keyboard navigation (`↑`/`↓`).
- **Interface binding**: pin the engine to one local address, so traffic only leaves through
  it. It is what makes the client usable behind CGNAT together with a WireGuard tunnel and
  port forwarding on a VPS.
- **SOCKS5 proxy with fail-closed leak prevention**: route trackers and peers through an
  anonymous proxy (such as Tor on `127.0.0.1:9050` or a VPN SOCKS5 proxy) with optional
  authentication (password stored in the macOS Keychain). Automatically enables strict
  `anonymous_mode`, disables UPnP/NAT-PMP and disables DHT by default (with an explicit
  opt-in for proxies supporting `UDP ASSOCIATE`) to prevent local IP and bootstrap DNS
  leaks, halts traffic immediately if the proxy or a bound tunnel interface is unreachable,
  and drops stale connections then immediately reannounces active torrents on valid network
  or proxy switches.
- **Network diagnostics**: a status checklist plus effective port, local IP, proxy status, mapping state and TCP reachability.
- **DHT panel in the status bar**: click the DHT label for live node/cache/torrent/peer/message/byte counters, a DHT on/off toggle, "announce now" and a re-bootstrap that restarts the node against the default bootstrap nodes.
- **First-run onboarding**: the empty library shows three steps (add, folder, proxy) and a settings shortcut.
- Italian or English interface based on the system language.
- **No telemetry**. The only network traffic is BitTorrent and, when you start the port
  test, api.ipify.org and check-host.net.
- Self-contained bundle: libtorrent and OpenSSL are included in the app.

## Build from source

```bash
git clone https://github.com/cicciocanestro/vertex.git
cd vertex
./build.sh
open dist/Vertex.app
```

Source builds require Xcode Command Line Tools with Swift 6.0+ (CI pins Xcode 16.4 /
Swift 6.1; local builds tested with Swift 6.4) and CMake 3.20+. The first build compiles
the pinned engine dependencies from `Scripts/deps.env`; later builds reuse
`.build/vertex-deps`. No Homebrew libraries are needed at runtime.

```bash
./build.sh          # release build
./build.sh debug    # debug build
./build.sh test     # automated test suite
```

## Usage

### Adding a torrent

- **Add** in the header, or `⌘N` / `⌘O`.
- Paste a magnet link or choose/drop a `.torrent` file; drag and drop also works on the main
  window.
- Magnet links opened from a browser or Finder are handled by Vertex.
- Optional **Watch folder** (**Settings → Folders**): drop `.torrent` files in a watched folder to import them automatically and move processed files to the Trash.
- The destination is validated: a file path uses its containing folder; an unwritable
  folder produces an error and the torrent is not added.
- Options in the add window (folder, start paused, sequential) apply only to that torrent.

### Managing torrents

- Pause/resume, remove with or without deleting files, **Show in Finder**, **Move files…**
  to another folder or drive, copy magnet link and sequential download.
- Selecting a torrent opens the inspector with statistics, file priorities and trackers.
- On error, the actual message is shown in the row; the message and path are shown in the
  inspector.

### Network diagnostics

- Open from the port in the status bar, **Settings → Network → Network diagnostics**, or
  `⌘⇧D`.
- A compact checklist at the top summarizes listening, mapping, proxy and DHT with one status per row.
- Shows the effective port, local IP, SOCKS5 proxy status, UPnP/NAT-PMP state and DHT nodes.
  Mapping errors are reported separately for TCP and UDP, with the transport that produced them.
- When SOCKS5 proxy is active, a dedicated card displays the proxy host and port, highlighting
  connectivity errors if the proxy server becomes unreachable.
- **Test port** checks TCP reachability through check-host.net; the public IP is sent only
  when you start the test. UDP/uTP is not tested.
- If the port is closed, enable UPnP/NAT-PMP or forward TCP/UDP to the local IP; check
  whether you are behind CGNAT.
- When an interface is bound, the panel shows that address instead of the LAN one and names
  the transport that failed. A binding whose address is no longer available is reported
  explicitly: the engine does not fall back to the physical interface.

### Settings

- **Folders & Watch folder**: download folder and automatic `.torrent` folder monitoring (regular files up to 10 MiB only, ignoring symlinks and hidden files, moving imported files to Trash).
- **Performance & Reduced speed mode**: global download/upload limits, active torrent queue, listening port, and temporary alternate limits (**Reduced speed mode**, toggleable from the menu bar or the bottom status bar turtle button).
- **Network**: DHT, PEX, LSD, UPnP/NAT-PMP, hot-swappable **uTP protocol** toggle (with `prefer_tcp` mixed-mode prioritization for VPN/WireGuard tunnels), and interface binding.
- **List density & Menu bar**: Comfortable or Compact rows (persisted across launches) and toggleable macOS menu bar status item (`Show in menu bar`).
- **SOCKS5 proxy**: toggle and configure an anonymous proxy (host, port, and optional RFC 1929
  user/password). Credentials are sent when the **Username** field is filled in: the bridge
  switches libtorrent to the `socks5_pw` type; without a username it stays `socks5`.
  The password lives in the Keychain by default; an optional switch stores it in a local
  `0600` file instead, for users who do not want Keychain prompts after updates.
  Enabling or changing the proxy closes the connections opened before the change and
  immediately reannounces active torrents on valid transitions.
  Traffic to peers and trackers is routed through the proxy, while local
  router port-mapping (UPnP/NAT-PMP) is disabled and DHT stays disabled unless explicitly
  opted in for `UDP ASSOCIATE` proxies. A dedicated status bar badge (`SOCKS5`)
  monitors reachability in real time: mint green when active, coral red `[!]` when the proxy
  is unreachable or down.
- **Network interface**: binding the client to one local IPv4 address (for example the
  address of a WireGuard tunnel) sets both the listening socket (`listen_interfaces`) and the
  outgoing source (`outgoing_interfaces`), and libtorrent rejects traffic arriving on the
  other interfaces. Removing the binding restores the default of listening on every
  interface. Only literal IPv4 addresses are accepted; if the address disappears while the
  client runs, listening fails and the diagnostics panel reports why.
- Start-paused and sequential defaults for new torrents; per-torrent choices stay local to
  the add window.
- Dark, light or system appearance.
- DHT and LSD apply immediately. Changing PEX recreates the libtorrent session in the
  background and restores active torrents from resume data. Port and speed limits are
  validated and invalid values are reported.
- Leave DHT, PEX, LSD and UPnP enabled for normal home use. Disable DHT/PEX/LSD for less
  peer discovery and UPnP on untrusted routers. BitTorrent is not anonymous.

### Interface binding: behavior when a WireGuard interface disappears

**Requirements:** macOS 15.0 (Sequoia) or later · Apple Silicon (`arm64`)

When an address is selected in **Settings → Network → Network interface** (e.g. `10.8.0.2`),
Vertex passes `listen_interfaces = "<bound_ipv4>:<port>"` and
`outgoing_interfaces = "<bound_ipv4>"` to `libtorrent`:

- **Does it switch interfaces?** **No.** When the bound tunnel interface disappears, Vertex
  does not rewrite `listen_interfaces` or `outgoing_interfaces` back to `0.0.0.0` / `[::]` or
  to your physical LAN interface (`en0`).
- **What happens to active transfers?** Active transfers **stop**. Existing sockets bound to
  the removed tunnel address are invalidated by macOS, new outgoing peer/tracker connections
  fail to bind to the missing source IP, and incoming connections on other local interfaces
  are rejected by `libtorrent` (`invalid_local_interface`).
- **UI diagnostics:** `listen_failed_alert` is captured by the engine, the status-bar port
  indicator turns red, and **Network Diagnostics (`⌘⇧D`)** displays *"Not listening"* /
  *"Listening unavailable"* with the underlying socket error until the address becomes
  available again or the user changes the setting.

> *Note: This describes Vertex's socket-binding behavior (`listen_interfaces` /
> `outgoing_interfaces` in libtorrent 2.1.3) and how to verify it; as stated in the MIT
> license, the software is provided "as is" without warranty.*

#### Reproducible disconnect test (manual, with WireGuard)

1. On **macOS 15.0+ (Apple Silicon `arm64`)**, connect a WireGuard tunnel (e.g. `utun4` with
   IPv4 `10.8.0.2`).
2. In Vertex, open **Settings (`⌘,`) → Network → Network interface** and select
   `utun4 · 10.8.0.2`.
3. Start an active transfer and inspect open IPv4 sockets:
   ```bash
   lsof -nP -c Vertex -i4
   ```
   Every TCP/UDP socket owned by `Vertex` is bound to `10.8.0.2`.
4. Disconnect the WireGuard tunnel while the transfer is running.
5. **Observed result:**
   - Transfer payload rate drops to `0 B/s` and transfers do **not** switch to `en0`;
   - `lsof -nP -c Vertex -i4` shows no peer sockets established on the physical LAN IP;
   - **Network Diagnostics (`⌘⇧D`)** reports *"Listening unavailable"*.

#### Reproducible disconnect test (automated, no VPN required)

`Tests/VertexTests/TorrentIntegrationTests.swift` (`networkSwitchDuringDownload`) runs a
deterministic loopback swarm, captures a baseline after connecting, switches `bind_address` to an unassigned RFC 5737 TEST-NET-3
address (`203.0.113.9`) to simulate a dropped tunnel interface, verifies
`listening == false`, `listenError != ""`, and zero additional downloaded bytes (`currentDownloaded == baselineDownloaded`), then restores the
valid bind address and verifies download completion:

```bash
./build.sh test
```

### Shortcuts

| Action | Shortcut |
| --- | --- |
| Add `.torrent` file | `⌘O` |
| Add magnet link | `⌘N` |
| Paste magnet from clipboard | `⌘⇧V` |
| Find | `⌘F` |
| Pause / resume | `⌘P` |
| Remove torrent | `⌘⌫` |
| Show in Finder | `⌘⇧R` |
| Copy magnet link | `⌘⇧C` |
| Show / hide details | `⌘I` |
| Network diagnostics | `⌘⇧D` |
| Filters | `⌘1` … `⌘5` |
| Navigate the list (when the list has focus) | `↑` / `↓` (`⇧↑` / `⇧↓` extends selection) |
| Select all visible torrents (when the list has focus) | `⌘A` |
| Settings | `⌘,` |

Pause/Resume and Remove act on all selected torrents; without a selection they show a
notice.

### Where data is stored

- Default downloads: `~/Downloads/Vertex`
- State and resume data: `~/Library/Application Support/Vertex/resume`
- Preferences: `UserDefaults` (`app.vertex.torrent`)
- SOCKS5 proxy password: macOS Keychain (item `app.vertex.torrent`), not in plain text.
  If you enable **Settings → Proxy SOCKS5 → Store the password in a local file**, it lives in
  `~/Library/Application Support/Vertex/proxy-password` with `0600` permissions (not encrypted).
- Peer country tables (IPv4 and IPv6): bundled with the app (`Contents/Resources/GeoIP`),
  never looked up online

There is no telemetry. The app is not sandboxed and accesses the chosen folders and the
download folder.

## Technical details

### Reproducibility and provenance

- Every dependency URL and SHA-256 is pinned in `Scripts/deps.env`.
- The full dependency closure is copied into the app and checked by
  `Scripts/verify-bundle.sh`.
- The canonical toolchain is recorded in `Scripts/toolchain.env` and checked by CI;
  release tags use `Scripts/check-toolchain.sh --strict`.
- The published DMG is the artifact built and checksummed by CI. Local app/DMG files are
  not expected to be bit-for-bit identical: Xcode/SDK, CMake, runner image, checkout path
  and HFS+/UDIF timestamps can change the bytes.
- Use the published `.dmg.sha256` to verify the canonical artifact. Do not compare a local
  DMG hash with the CI asset.

### DMG and release

```bash
./Scripts/make-dmg.sh            # rebuild and create the DMG
./Scripts/make-dmg.sh --no-build # use the existing dist/Vertex.app
```

The DMG contains the app, an **Applications** link, a bilingual `Leggimi.txt` readme and
the volume icon. It produces:

- `Vertex-<version>-macOS<minimum>-<arch>.dmg`
- `Vertex-...dmg.sha256`

The script verifies signature, dependencies, `minos` and architecture before creating the
DMG and after mounting it.

Publishing is handled by CI: pushes to `main` produce a build artifact, while only `v*`
tags create a GitHub Release. The tag must match `Info.plist`; re-running the release workflow
updates the tag's assets idempotently (`--clobber`). The current DMG is arm64-only; a universal
release requires dependencies for both architectures.

### Architecture

- `Sources/CTorrent` — C++/C bridge to libtorrent: session, adding torrents, JSON snapshot,
  file/tracker details, resume data, priorities, path validation and commands.
- `Sources/VertexKit` — core application library:
  - `Engine/Preferences.swift` — preference keys, defaults, validation, session configuration and proxy-password Keychain migration;
  - `Engine/SessionController.swift` — actor that owns the libtorrent pointer: creation, polling, details and commands never leave it;
  - `Engine/TorrentEngine.swift`, `TorrentEngine+Polling.swift`, `TorrentEngine+Actions.swift`, `TorrentEngine+Settings.swift` — UI state, adaptive polling, bulk controls, reduced-speed mode and user actions routed through the actor;
  - `Engine/WatchFolderMonitor.swift` — `DispatchSourceFileSystemObject` directory watcher with symlink checks, debounce and Trash isolation;
  - `Engine/PortReachabilityTester.swift` — external TCP test;
  - `Views/` — list (state pills, wide columns, keyboard navigation), resizable inspector (with poll-proof peer hover tooltips), AppKit `MenuBarController`, settings sidebar, add sheet, diagnostics, status bar;
  - `Utilities/` — input validation, drop handling, localization, network info, Keychain, proxy-password storage, offline GeoIP lookup (IPv4 and IPv6);
  - `Diagnostics/Log.swift` — structured `os.Logger` categories, dynamic values private by default;
  - `Design/` — palette, shared components, modal chrome;
  - `Models/` — snapshot models, filters, sorting, keyboard navigation, file priority levels;
  - `DebugSupport.swift` — demo data and screenshot capture, DEBUG builds only.
- `Sources/Vertex` — SwiftUI entry point (`@main`, AppDelegate, URL handling, window).
- `Tests/VertexTests` — automated suite, including loopback libtorrent integration tests.
- `Tests/Fixtures` — deterministic v1/v2 torrent fixtures.
- `Scripts/` — pinned dependency build, bundle verification, DMG, localization check,
  toolchain check, GeoIP table generation and test runner.
- `Resources/` — `Info.plist`, localizations, third-party licenses and the bundled GeoIP tables.
- `docs/` — architecture decision records, the threat model and the [queue design](docs/queue-and-limits.md).
- `.github/workflows/ci.yml` — build/test on push and PR; release on tags.

### Development and tests

```bash
./Scripts/check-toolchain.sh --warn  # local, non-canonical toolchains are allowed
./Scripts/check-format.sh            # swift-format baseline
./Scripts/check-docs.sh              # facts stated in the docs vs the repository
./build.sh debug
./build.sh test
./Scripts/run-sanitizers.sh thread   # suite under ThreadSanitizer
./Scripts/run-sanitizers.sh address  # suite under AddressSanitizer
./Scripts/stress-tests.sh 20         # repeated runs, logs in .build/stress
./Scripts/run-fuzz.sh 60             # fuzz JSON escaping, UTF-8 and path handling
./Scripts/generate-sbom.sh           # CycloneDX SBOM of the pinned dependencies
./Scripts/check-deps.sh              # OSV advisories for the pinned versions
./Scripts/build-deps.sh --force      # rebuild pinned dependencies
```

`./build.sh test` writes `dist/test-results.xml` (JUnit) and `dist/coverage/` (text plus
LCOV), and compiles with `-warnings-as-errors` exactly like CI, so a warning fails locally
before it can block a release (`VERTEX_WARNINGS_AS_ERRORS=0` opts out on a local toolchain).
CI uploads both, treats every compiler warning as an error, enforces a coverage floor (70%
of regions, raised as the suite grows), runs the suite under ThreadSanitizer and
AddressSanitizer, and fuzzes the JSON escaping and UTF-8 validation used by the snapshot on
every non-tag build. The suite (198 tests) covers formatters, snapshot JSON decoding,
models, preferences, the SOCKS5 password storage (both the Keychain and the `0600` file
backend, against a fake keychain), watch-folder Trash isolation, menu-bar controller state,
reduced-speed limits, per-torrent speed limits and session statistics counters, the offline
GeoIP tables (IPv4 and IPv6), the C++ bridge lifecycle, malformed magnet input, the engine
(add, detail, priorities, pause/resume, PEX restart, startup failure and retry, shutdown),
the bulk selection commands, the proxy health probe against a real loopback listener,
keyboard navigation, drag-and-drop, the adaptive polling policy, network reachability with a
fake HTTP loader and command routing. A 300-torrent benchmark guards the snapshot cache
(local p95 ≈ 1.2 ms). A loopback leak test starts a direct tracker stub and a SOCKS5 stub
and asserts that with the proxy enabled the tracker receives exactly zero connections, while
the proxy is contacted (and the inverse without a proxy, so the assertion cannot be
vacuous). Loopback integration tests exercise v1/v2 transfers, resume reload, file
priorities, removal and failure paths without external trackers. SwiftUI views and modal
variants are rendered off-screen with `ImageRenderer`; the UPnP/NAT-PMP smoke test runs only
with `VERTEX_TEST_UPNP=1` in CI.

DEBUG builds provide demo data, window capture and a sample actionable toast
(`VERTEX_DEMO=1`, `VERTEX_SNAPSHOT=/path/image.png`, `VERTEX_DEMO_TOAST=1`).

## Limitations

- macOS 15.0+ on Apple Silicon (arm64); Intel requires a universal build with dependencies
  for both architectures.
- Self-signed, not notarized signature: expect a Gatekeeper confirmation on another Mac.
  Developer ID signing and notarization are already supported (see above).
- Italian or English interface based on the system language; no other translations.
- Deliberately minimal: no RSS, built-in torrent search or scheduler.
- The DMG is specific to the build Mac's architecture (arm64 on Apple Silicon).

## Contributing

Issues and pull requests are welcome. Before opening a PR, run `./build.sh test` and keep
the English and Italian README/localization tables in sync.

## Changelog

Changes between versions are documented in [`CHANGELOG.md`](CHANGELOG.md).

## License

Vertex is distributed under the **MIT License**: see [`LICENSE`](LICENSE).

Bundled libraries and datasets keep their own licenses:

- **libtorrent-rasterbar** — BSD 3-Clause
- **OpenSSL** — Apache License 2.0
- **Boost** (headers only at build time) — Boost Software License 1.0
- **DB-IP "IP to Country Lite"** — Creative Commons Attribution 4.0 (CC BY 4.0)

Full texts are in [`Resources/Licenses/`](Resources/Licenses) and
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md). They are also included in the bundle
under **Vertex → Open source licenses**.
