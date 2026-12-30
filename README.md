# Vertex

[Italiano](README.it.md) · **English** · [Website](https://cicciocanestro.github.io/vertex/)

**A native macOS BitTorrent client that never leaks around your VPN.**
SwiftUI on top of libtorrent 2.1. No Electron, no ads, no telemetry. MIT licensed.

[![Release](https://img.shields.io/github/v/release/cicciocanestro/vertex?display_name=tag&sort=semver)](https://github.com/cicciocanestro/vertex/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-macOS%2015%2B%20arm64-lightgrey)](#requirements)
[![CI](https://github.com/cicciocanestro/vertex/actions/workflows/ci.yml/badge.svg)](https://github.com/cicciocanestro/vertex/actions/workflows/ci.yml)

![Vertex interface](docs/screenshot.jpg)

## Why Vertex

If you just want a light, native client, Transmission is excellent. Vertex is for people who
route torrent traffic through a WireGuard tunnel or a SOCKS5 proxy and need a guarantee, not a
setting:

- **Fail-closed by design.** Bind the engine to one interface or put it behind SOCKS5, and if
  the tunnel or proxy goes away, traffic stops. It never falls back to your physical
  connection, and DHT, UPnP and NAT-PMP are switched off where they could leak.
- **Works behind CGNAT.** Interface binding plus a WireGuard tunnel to a VPS with port
  forwarding gives you an open port even when your ISP doesn't.
- **Really native.** SwiftUI and AppKit, a menu bar item, Keychain for secrets, Finder and
  browser integration, Italian and English UI.
- **Private by default.** Peer country flags come from tables shipped inside the app, so no
  peer address is ever looked up online. The only non-BitTorrent traffic is the port test
  you start yourself.

## Download

### Homebrew (recommended)

```bash
brew install --cask cicciocanestro/tap/vertex
brew upgrade --cask cicciocanestro/tap/vertex   # later, to update
```

*(On Homebrew 7+, if prompted the first time, run `brew trust cicciocanestro/tap`.)*

### Direct DMG

[**Download the latest DMG**](https://github.com/cicciocanestro/vertex/releases/latest), open
it and drag **Vertex** into **Applications**.

### Verify the download

Vertex is not notarized by Apple, so the trust has to come from somewhere else: every
release DMG is built by this repository's public CI, and GitHub signs a
[build-provenance attestation](https://docs.github.com/en/actions/security-for-github-actions/using-artifact-attestations)
for it. With the [GitHub CLI](https://cli.github.com) (logged in with `gh auth login`) you can
check that the file you downloaded is exactly what the CI workflow built from a tag of this
repository, and was not altered or rebuilt elsewhere:

```bash
gh attestation verify Vertex-*.dmg --repo cicciocanestro/vertex \
  --signer-workflow cicciocanestro/vertex/.github/workflows/ci.yml
```

The output names the commit and tag the DMG came from. Add
`--source-ref refs/tags/v<version>` to also pin the exact release. For a cask install, the
downloaded DMG is at `$(brew --cache --cask cicciocanestro/tap/vertex)`.

The published checksum is a quicker integrity check, but it comes from the same release page
as the DMG, so it proves the download is intact, not where it came from:

```bash
shasum -a 256 -c Vertex-*.dmg.sha256
```

### Requirements

- **macOS 15.0 (Sequoia)** or later.
- **Apple Silicon (arm64)**. Intel Macs are not supported, and support is not planned for now.

### Signing and notarization

Releases are signed with a stable self-signed identity but are **not notarized** yet, so on
first launch macOS may block the app. Right-click **Vertex** in Finder and choose **Open**, or
use **System Settings → Privacy & Security → Open Anyway**. The Homebrew cask clears the
quarantine attribute during installation, so it skips this prompt. To check that a release
really comes from this repository, see [Verify the download](#verify-the-download).

## Support Vertex

Removing that warning takes an Apple Developer Program membership (99 USD a year, or the
local price). [Sponsor Vertex](https://github.com/sponsors/cicciocanestro), once or monthly,
to help pay for it: with it, releases will be signed with a Developer ID and notarized by
Apple. Vertex stays free and MIT licensed either way.

## Features

### Privacy and network

- **Interface binding**: pin the engine to one local address so traffic leaves only through
  it; if the address disappears the engine stops instead of falling back. Selecting an interface
  switches local peer discovery (LSD) off, because LSD opens a UDP socket on every interface;
  you can turn it back on in Settings.
- **SOCKS5 proxy, fail-closed** (e.g. Tor on `127.0.0.1:9050` or a VPN's proxy), with optional
  authentication stored in the Keychain. Enables strict `anonymous_mode`, disables
  UPnP/NAT-PMP and local peer discovery (LSD) and keeps DHT off unless you opt in for proxies with `UDP ASSOCIATE`. On a valid
  network or proxy change it drops stale connections and reannounces active torrents.
- **Network diagnostics** (`⌘⇧D`): status checklist, effective port, local IP, proxy and
  mapping state, TCP reachability test.
- **DHT panel** in the status bar: live counters, on/off toggle, "announce now" and re-bootstrap.
- **Offline peer flags**: country flag or LAN badge per peer, with state flags (`D`, `U`, `S`,
  `I`, `P`, `E`, …) and discovery source. Data from DB-IP Lite (CC BY 4.0), bundled.
- **No telemetry**. Only BitTorrent traffic plus, when you run the port test, api.ipify.org
  and check-host.net.

### Torrents

- **libtorrent 2.1** engine: DHT, PEX, LSD, UPnP/NAT-PMP, HTTP/UDP trackers, magnet links,
  v1 and v2 torrents.
- Add from magnet links (several at once, one per line), `.torrent` files, drag and drop,
  clipboard, Finder or browser.
- **Seed limits** by ratio or time, general or per torrent; a torrent you resume afterwards is
  left running.
- Reorder the download **queue** (right-click → Queue) and sort the list by it.
- Optionally **move completed downloads** to another folder or drive.
- **Watch folder**: new `.torrent` files start automatically and the sources go to the Trash.
- Pause/resume, sequential download, file priorities (Do not download/Normal/High), move files,
  verify files against their hashes, resume data and visible error details.
- **Rename** a torrent's folder, or its only file, while downloading or seeding.
- Choose what to download while adding a `.torrent`, with the selected size and free space.
- File lists sorted by name, folder by folder, or by size.
- **Speed limits** global or per torrent (persisted across restarts), plus one-click
  *Turtle* mode for temporary limits.
- Configurable peer-connection ceiling (400 by default), active-torrent queue, hot-swappable
  uTP; the app raises its own file-descriptor limit so the ceiling is reachable.

### Interface

- Light, dark and system appearance; resizable inspector with Statistics, Files, Peers and
  Trackers tabs.
- Search, filters, sorting, per-row state pills and multi-selection (`⌘`-click, `⇧`-click,
  `⌘A`) with batch actions.
- **Menu bar item** with live speeds, pause/resume all and Turtle mode.
- First-run onboarding, actionable toasts, keyboard navigation.
- Optional macOS notifications when a download completes.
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
- With a `.torrent` chosen in the add window you can untick the files you do not want; the
  window shows the selected size and the free space in the destination.
- Options in the add window (files, folder, start paused, sequential) apply only to that torrent.

### Managing torrents

- Pause/resume, remove, **Show in Finder**, **Move files…** to another folder or drive,
  **Verify files**, copy magnet link and sequential download.
- **Remove and move files to Trash** never deletes permanently: your own files in the torrent's
  folder stay, symlinks are not followed and on a volume without a Trash everything stays.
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
  when you start the test. UDP/uTP is not tested. The test is disabled while the SOCKS5 proxy
  is active: with traffic going through the proxy, an external check of this port does not
  apply.
- If the port is closed, enable UPnP/NAT-PMP or forward TCP/UDP to the local IP; check
  whether you are behind CGNAT.
- When an interface is bound, the panel shows that address instead of the LAN one and names
  the transport that failed. A binding whose address is no longer available is reported
  explicitly: the engine does not fall back to the physical interface.
- If the VPN comes back with another address, Vertex proposes it (here, in Settings and in a
  notice). Traffic stays blocked until you accept.

### Settings

- **Folders**: download folder and the **Watch folder** for automatic `.torrent` imports (regular files up to 10 MiB only, ignoring symlinks and hidden files, moving imported files to Trash).
- **Performance**: global download/upload limits, listening port, active torrent queue, maximum peer connections, and temporary alternate limits (**Reduced speed mode**, toggleable from the menu bar or the bottom status bar turtle button).
- **Network**: DHT, PEX, LSD, UPnP/NAT-PMP, hot-swappable **uTP protocol** toggle (with `prefer_tcp` mixed-mode prioritization for VPN/WireGuard tunnels), interface binding and network diagnostics.
- **SOCKS5 proxy**: toggle and configure an anonymous proxy (host, port, and optional RFC 1929
  user/password). Credentials are sent when the **Username** field is filled in: the bridge
  switches libtorrent to the `socks5_pw` type; without a username it stays `socks5`.
  The password lives in the Keychain by default; an optional switch stores it in a local
  `0600` file instead, for users who do not want Keychain prompts after updates.
  Enabling or changing the proxy closes the connections opened before the change and
  immediately reannounces active torrents on valid transitions.
  Traffic to peers and trackers is routed through the proxy, while local
  router port-mapping (UPnP/NAT-PMP) and local peer discovery (LSD) are disabled and DHT stays disabled unless explicitly
  opted in for `UDP ASSOCIATE` proxies. A dedicated status bar badge (`SOCKS5`)
  monitors reachability in real time: mint green when active, coral red `[!]` when the proxy
  is unreachable or down.
- **Network interface**: binding the client to one local IPv4 address (for example the
  address of a WireGuard tunnel) sets both the listening socket (`listen_interfaces`) and the
  outgoing source (`outgoing_interfaces`), and libtorrent rejects traffic arriving on the
  other interfaces. Removing the binding restores the default of listening on every
  interface. Only literal IPv4 addresses are accepted; if the address disappears while the
  client runs, listening fails and the diagnostics panel reports why (with SOCKS5 active the
  whole session is also paused; see below).
- **Behavior**: start-paused and sequential defaults for new torrents (per-torrent choices
  stay local to the add window), **Stop seeding at ratio** (pauses a torrent once its upload
  ratio reaches the limit; `0` = never), completion notifications, **Prevent sleep while
  downloading** (off by default; closing the lid still puts the Mac to sleep) and the menu bar
  item (**Show in menu bar**).
- **Appearance**: dark, light or system theme; Comfortable or Compact list rows.
- **About**: version and open source licenses.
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
- **The session guard**, with or without a proxy: when the bound address disappears, even
  between two polls with no settings change, Vertex pauses the whole session, closes every
  peer connection and switches the DHT off (it would otherwise keep resolving bootstrap and
  tracker names through the system resolver). When the same address comes back, the session,
  the torrents and the DHT resume on their own.
- **A new address** (a VPN that reconnects differently) is only proposed, never applied by
  itself.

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

#### Developer ID and notarization

Official releases will use Developer ID signing and Apple notarization once
[sponsorships](#support-vertex) cover the membership. The build already supports them for anyone building with a Developer ID: `VERTEX_SIGN_IDENTITY` selects the signing identity
(Developer ID builds get the hardened runtime and timestamp) and `Scripts/notarize.sh`
submits the DMG to `notarytool` and staples the ticket.

#### Stable signing identity without a Developer account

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
> Settings → General → Immutable releases (the CLI cannot toggle this).

### Architecture

- `Sources/CTorrent` — C++/C bridge to libtorrent: session, adding torrents, JSON snapshot,
  file/tracker details, resume data, priorities, path validation and commands.
- `Sources/VertexKit` — core application library:
  - `Engine/Preferences.swift` — preference keys, defaults, validation, session configuration and proxy-password Keychain migration;
  - `Engine/SessionController.swift` — actor that owns the libtorrent pointer: creation, polling, details and commands never leave it;
  - `Engine/TorrentEngine.swift`, `TorrentEngine+Polling.swift`, `TorrentEngine+Actions.swift`, `TorrentEngine+Adding.swift`, `TorrentEngine+TorrentOptions.swift`, `TorrentEngine+Selection.swift`, `TorrentEngine+Settings.swift` — UI state, adaptive polling, bulk controls, reduced-speed mode, adding torrents, per-torrent options, selection and user actions routed through the actor;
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
every non-tag build. A non-blocking compatibility job on `main` runs the suite on the macOS 26 and
macOS 27 runner images and launches there the DMG built on macOS 15. The suite (239 tests) covers formatters, snapshot JSON decoding,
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

## FAQ: what am I seeing in a network monitor?

- **"Allow Vertex to find devices on local networks?"** macOS 15+ shows this prompt when an app
  uses multicast or reaches LAN addresses. Vertex needs it only for local peer discovery (LSD)
  and for listening sockets. LSD is always off with a SOCKS5 proxy and is switched off when you pick a network
  interface (you can re-enable it, with a warning in Settings). You can deny it; the only
  loss is peers on your own LAN.
- **Many listeners on `lo0`, `en0`, `utun*` with "Automatic".** With no interface selected,
  Vertex listens on every local address (one TCP and one UDP socket each, including loopback and
  idle link-local ones). Pick your tunnel in Settings → Network → Network interface and only that
  address is used.
- **Lots of `SynSent` rows.** Outgoing connection attempts to peers that have not answered yet.
  Normal for BitTorrent.
- **`Listen` rows on `lo0`, `en0`, `utun*`.** Listening sockets with 0 bytes transferred.
  Torrent traffic goes only through the interface you bound the engine to (e.g. your WireGuard
  `utun`). If you see non-zero traffic on `en0` while the tunnel is up, please open an issue
  with the steps to reproduce.

## Updates

**Vertex → Check for updates…** opens the releases page in your browser. Vertex itself makes no
request, and the browser is outside the proxy and interface chosen in the app.

## Limitations

- macOS 15.0+ on Apple Silicon (arm64) only; Intel is out of scope for now (it would need a
  universal build with dependencies for both architectures).
- Self-signed, not notarized signature: expect a Gatekeeper confirmation on another Mac.
  Notarization waits for an Apple Developer membership (see [Support Vertex](#support-vertex)).
- Italian or English interface based on the system language; no other translations.
- Deliberately minimal: no RSS, built-in torrent search or scheduler.
- The DMG is specific to the build Mac's architecture (arm64 on Apple Silicon).

## Contributing

Issues and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) lists the rules a change
must respect and the checks to run before opening a PR.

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
