import SwiftUI

struct StatusBarView: View {
    @ObservedObject var engine: TorrentEngine
    var onOpenDiagnostics: () -> Void = {}

    @AppStorage(PrefKey.dhtEnabled) private var dhtEnabled = PrefDefault.dhtEnabled
    @AppStorage(PrefKey.proxyAllowDHT) private var proxyAllowDHT = PrefDefault.proxyAllowDHT
    @AppStorage(PrefKey.downloadLimitKB) private var downloadLimitKB = PrefDefault.downloadLimitKB
    @AppStorage(PrefKey.uploadLimitKB) private var uploadLimitKB = PrefDefault.uploadLimitKB
    @AppStorage(PrefKey.altSpeedEnabled) private var altSpeedEnabled = PrefDefault.altSpeedEnabled
    @AppStorage(PrefKey.altDownloadLimitKB) private var altDownloadLimitKB = PrefDefault.altDownloadLimitKB
    @AppStorage(PrefKey.altUploadLimitKB) private var altUploadLimitKB = PrefDefault.altUploadLimitKB

    @Environment(\.colorScheme) private var scheme
    @StateObject private var showDHTPopover = UIState(false)

    /// Below this width the status bar drops the least essential groups
    /// (limits and torrent counters) instead of compressing the speed labels
    /// until they wrap onto a second line.
    nonisolated private static let compactWidthThreshold: CGFloat = 1120
    @StateObject private var compactLayout = UIState(false)

    var body: some View {
        let palette = Palette(scheme: scheme)

        HStack(spacing: 13) {
            // A real Button (not onTapGesture): focusable and operable via
            // Full Keyboard Access, with the button trait for free.
            Button {
                showDHTPopover.value.toggle()
            } label: {
                HStack(spacing: 7) {
                    PulsingDot(
                        color: engine.stats.isNetworkBlocked
                            ? palette.coralText : isDHTActive ? Theme.green : palette.tertiary,
                        active: isDHTActive && !engine.stats.isNetworkBlocked)
                    Text(dhtLabel)
                        .font(Typography.smallMediumText)
                        .foregroundStyle(palette.secondary)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .popover(isPresented: $showDHTPopover.value, arrowEdge: .bottom) {
                DHTPopover(
                    engine: engine,
                    palette: palette,
                    onOpenDiagnostics: {
                        showDHTPopover.value = false
                        onOpenDiagnostics()
                    }
                )
            }
            .help(
                engine.stats.isProxyActive && dhtEnabled
                    ? (proxyAllowDHT && !engine.stats.proxy.isFailClosed
                        ? L("DHT consentito su proxy SOCKS5 (possibile leak DNS di bootstrap).")
                        : L("Disattivato dal proxy SOCKS5 per prevenire leak."))
                    : L("Gestisci DHT")
            )

            Hairline(palette: palette, axis: .vertical).frame(height: 14)

            HStack(spacing: 7) {
                SpeedText(value: engine.stats.downloadRate, upload: false)
                Sparkline(values: engine.downloadHistory, color: Theme.mint)
                    .frame(width: 88, height: 16)
            }
            .fixedSize(horizontal: true, vertical: false)

            HStack(spacing: 5) {
                SpeedText(value: engine.stats.uploadRate, upload: true)
                Sparkline(values: engine.uploadHistory, color: Theme.violet)
                    .frame(width: 52, height: 16)
                    .opacity(0.8)
            }
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 10)

            let shownDownLimitKB = altSpeedEnabled ? altDownloadLimitKB : downloadLimitKB
            let shownUpLimitKB = altSpeedEnabled ? altUploadLimitKB : uploadLimitKB
            // The explicit AX label must not hide the configured limits:
            // VoiceOver gets the mode name plus any active cap values.
            let turtleAccessibilityLabel: String = {
                var label = L("Modalità velocità ridotta")
                if shownDownLimitKB > 0 {
                    label += " ↓ \(shownDownLimitKB) KB/s"
                }
                if shownUpLimitKB > 0 {
                    label += " ↑ \(shownUpLimitKB) KB/s"
                }
                return label
            }()

            if !compactLayout.value {
                Button {
                    engine.setAltSpeedEnabled(!altSpeedEnabled)
                } label: {
                    HStack(spacing: 4) {
                        // The turtle is the mode, not the limit: it must stay
                        // visible whenever the limits are shown. A gauge here
                        // made the turtle disappear as soon as any global limit
                        // was configured, which is exactly when users look for it.
                        Image(systemName: altSpeedEnabled ? "tortoise.fill" : "tortoise")
                            .font(Typography.microMediumText)
                        if shownDownLimitKB > 0 {
                            Text(verbatim: "↓ \(shownDownLimitKB) KB/s")
                        }
                        if shownUpLimitKB > 0 {
                            Text(verbatim: "↑ \(shownUpLimitKB) KB/s")
                        }
                    }
                    .font(Typography.captionMediumRoundedText)
                    .monospacedDigit()
                    .foregroundStyle(altSpeedEnabled ? palette.amberText : palette.tertiary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                    .lineLimit(1)
                }
                .buttonStyle(.plain)
                .help(
                    altSpeedEnabled
                        ? L("Disattiva modalità velocità ridotta")
                        : L("Attiva modalità velocità ridotta")
                )
                .accessibilityLabel(Text(turtleAccessibilityLabel))
                .accessibilityAddTraits(altSpeedEnabled ? .isSelected : [])

                Text(
                    engine.stats.active == 1
                        ? LF("%ld attivo", engine.stats.active) : LF("%ld attivi", engine.stats.active)
                )
                .font(Typography.smallMediumText)
                .foregroundStyle(palette.secondary)
                .lineLimit(1)

                Text(verbatim: "·")
                    .foregroundStyle(palette.tertiary)

                Text(LF("%ld torrent", engine.torrents.count))
                    .font(Typography.smallMediumText)
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
            } else {
                // Compact layout: the limits group is hidden to keep the speeds
                // readable, but the toggle must stay reachable. Showing it only
                // while the mode was already on made it impossible to turn on.
                Button {
                    engine.setAltSpeedEnabled(!altSpeedEnabled)
                } label: {
                    Image(systemName: altSpeedEnabled ? "tortoise.fill" : "tortoise")
                        .font(Typography.microMediumText)
                        .foregroundStyle(altSpeedEnabled ? palette.amberText : palette.tertiary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .help(
                    altSpeedEnabled
                        ? L("Disattiva modalità velocità ridotta")
                        : L("Attiva modalità velocità ridotta")
                )
                .accessibilityLabel(Text(turtleAccessibilityLabel))
                .accessibilityAddTraits(altSpeedEnabled ? .isSelected : [])
            }

            Hairline(palette: palette, axis: .vertical).frame(height: 14)

            if engine.stats.isProxyActive {
                let hasProxyError = engine.stats.proxy.hasError
                HStack(spacing: 3) {
                    Image(systemName: hasProxyError ? "exclamationmark.shield.fill" : "shield.lefthalf.filled")
                        .font(Typography.captionMicroSemiboldText)
                    Text(verbatim: "SOCKS5")
                        .font(Typography.badgeText)
                }
                .foregroundStyle(hasProxyError ? palette.coralText : palette.mintText)
                .help(Self.proxyHelpText(engine.stats.proxy))
                .fixedSize(horizontal: true, vertical: false)

                Text(verbatim: "·")
                    .foregroundStyle(palette.tertiary)
            }

            Button(action: onOpenDiagnostics) {
                HStack(spacing: 4) {
                    Image(
                        systemName: engine.stats.isBoundToAddress
                            ? "lock.shield.fill"
                            : "network"
                    )
                    .font(Typography.captionMicroSemiboldText)
                    Text(LF("Porta %ld", engine.stats.effectivePort))
                        .font(Typography.captionRegularRoundedText)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .foregroundStyle(engine.stats.isListening ? palette.tertiary : palette.coralText)
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help(
                engine.stats.isBoundToAddress
                    ? LF("Diagnostica rete · associato a %@", engine.stats.bindAddress)
                    : L("Diagnostica rete"))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .frame(minHeight: 40)
        .background(palette.panel)
        .overlay(alignment: .top) {
            Hairline(palette: palette)
        }
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width < Self.compactWidthThreshold
        } action: { compact in
            if compactLayout.value != compact {
                compactLayout.value = compact
            }
        }
    }

    private var isDHTActive: Bool {
        guard dhtEnabled else { return false }
        if engine.stats.isProxyActive {
            return proxyAllowDHT && !engine.stats.proxy.isFailClosed
        }
        return true
    }

    nonisolated static func proxyHelpText(_ proxy: ProxyInfo) -> String {
        let hasEndpoint = !proxy.hostname.isEmpty && proxy.port > 0
        if proxy.hasError {
            if hasEndpoint {
                return LF(
                    "Proxy SOCKS5 non raggiungibile (%@:%ld): %@",
                    proxy.hostname,
                    proxy.port,
                    proxy.localizedError
                )
            }
            return proxy.localizedError
        }
        if hasEndpoint {
            return LF("Proxy SOCKS5 attivo (%@:%ld)", proxy.hostname, proxy.port)
        }
        return L("Proxy attivo")
    }

    private var dhtLabel: String {
        if engine.stats.isNetworkBlocked { return L("Rete bloccata") }
        if !isDHTActive { return L("DHT disattivato") }
        if engine.stats.dhtNodes > 0 {
            return engine.stats.dhtNodes == 1
                ? LF("DHT · %ld nodo", engine.stats.dhtNodes)
                : LF("DHT · %ld nodi", engine.stats.dhtNodes)
        }
        return L("DHT · connessione")
    }

}
