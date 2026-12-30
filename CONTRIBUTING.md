# Contributing to Vertex

Thanks for helping. Vertex is small and opinionated: a native macOS client whose network
layer must fail closed. This page lists the rules a change has to respect; the reasoning and
the full list live in [`HANDOFF.txt`](HANDOFF.txt) (Italian), the
[architecture decisions](docs/adr/) and the [threat model](docs/threat-model.md).

## Before you start

- Requirements: Xcode Command Line Tools with Swift 6.0+, CMake 3.20+, macOS 15 on Apple
  Silicon. A full Xcode install is not needed.
- `./build.sh debug` builds; the first run compiles the pinned dependencies (a few minutes).

## Rules that are easy to break

**SwiftUI**

- Do not use `@State`: the Command Line Tools ship without the `StateMacro` plugin, so it
  does not compile. Use `UIState<T>` (`Sources/VertexKit/Design/UIState.swift`) with
  `@StateObject` / `@ObservedObject`.
- Apply the theme through `AppAppearance.apply()`, never `.preferredColorScheme`.
- Use the typography tokens in `Typography.swift` (no fixed `.system(size:)`) and the
  `Palette` colors.

**Engine and bridge**

- `SessionController` is the only owner of the libtorrent session
  ([ADR 0001](docs/adr/0001-session-actor.md)). No bridge call, disk I/O or Keychain read on
  the `@MainActor`.
- No C++ exception may cross `extern "C"`; `vt_*` functions must not call each other (the
  session mutex is not recursive); every returned `char*` is freed with `vt_free_string`.
- Read `vt_last_error_code` before `vt_last_error`, which clears both.

**Network safety**

- SOCKS5 and interface binding never degrade to a direct connection. Under SOCKS5,
  UPnP/NAT-PMP and LSD stay off and DHT stays off unless the user opts in. A change that touches
  `applySettings`, proxy or bind handling must keep the leak tests in
  `Tests/VertexTests/NetworkLeakTests.swift` green.
- Sensitive files (`.resume`, the proxy password, watch-folder imports) are opened without
  following symlinks (`O_NOFOLLOW` / `lstat`), with `0700` folders and `0600` files.

**Tests**

- Never touch the real `~/Library/Application Support/Vertex`, `~/Downloads` or the user's
  Keychain. The scripts already isolate data, defaults and Keychain through `VERTEX_*`
  environment variables; if you run the test runner by hand, set them too (see
  `Scripts/run-tests.sh`).
- No `Thread.sleep` or fixed ports as proof: use ephemeral ports and
  `TestsSupport.waitUntilStable`.

**Text**

- Every UI string and every bridge error message needs an entry in both
  `Resources/en.lproj/Localizable.strings` and `Resources/it.lproj/Localizable.strings`.
- `README.md` and `README.it.md` stay in sync.

## Before opening a pull request

```bash
./Scripts/check-format.sh        # 4 spaces, 120 columns
./Scripts/check-localization.sh  # both tables complete, no orphans
./Scripts/check-docs.sh          # facts in the docs match the repository
./build.sh test                  # warnings are errors; coverage floor enforced
```

For changes to the bridge, threading or networking, also run
`./Scripts/run-sanitizers.sh thread` and `./Scripts/run-sanitizers.sh address`.

If you add tests, update the test count cited in both READMEs: `check-docs.sh` will tell you
which sentence to fix.

## Maintenance

Vertex is stable. A change is in scope when it fixes a security problem, fixes a bug users can
see, keeps Vertex working on a new macOS version, updates a pinned dependency or adds a small
feature that fits a native, minimal, fail-closed client. RSS, built-in search, a scheduler
and Intel Macs are out of scope for now; Apple notarization is planned once sponsorships pay
for the developer membership. Security and user-visible bug
fixes ship as patch releases (x.y.Z); everything else waits for the next minor release.

## Releases

Releases are built and published by CI from a version tag; the procedure is in section 5
of `HANDOFF.txt`.
