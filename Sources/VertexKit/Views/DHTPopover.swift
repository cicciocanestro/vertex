import SwiftUI

/// Compact DHT panel opened from the status bar. It shows the live counters the
/// bridge samples from `session_stats_alert` and offers the three actions that
/// otherwise live buried in Settings or require a restart: toggle the DHT,
/// re-announce every active torrent and re-bootstrap the node.
struct DHTPopover: View {
    @ObservedObject var engine: TorrentEngine
    let palette: Palette
    let onOpenDiagnostics: () -> Void

    @AppStorage(PrefKey.dhtEnabled) private var dhtEnabled = PrefDefault.dhtEnabled
    @AppStorage(PrefKey.proxyAllowDHT) private var proxyAllowDHT = PrefDefault.proxyAllowDHT

    private var counters: SessionCounters { engine.stats.counters }

    /// DHT can be on but still unusable: a proxy without the opt-in, or a
    /// fail-closed state, both keep the node stopped.
    private var isBlocked: Bool {
        guard dhtEnabled else { return false }
        if engine.stats.proxy.isFailClosed { return true }
        return engine.stats.isProxyActive && !proxyAllowDHT
    }

    private var isRunning: Bool {
        dhtEnabled && !isBlocked && !engine.stats.isNetworkBlocked
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if isBlocked {
                blockedNotice
            }
            countersGrid
            Divider().opacity(0.4)
            actions
        }
        .padding(16)
        .frame(width: 320)
    }

    private var header: some View {
        HStack(spacing: 8) {
            PulsingDot(
                color: isRunning ? Theme.green : palette.tertiary,
                active: isRunning && engine.stats.dhtNodes > 0
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(L("DHT"))
                    .font(Typography.bodyLargeSemiboldText)
                    .foregroundStyle(palette.text)
                Text(statusText)
                    .font(Typography.captionText)
                    .foregroundStyle(palette.tertiary)
            }
            Spacer(minLength: 8)
            Toggle(
                "",
                isOn: Binding(
                    get: { dhtEnabled },
                    set: { engine.setDHTEnabled($0) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .tint(Theme.teal)
            .accessibilityLabel(Text(L("DHT")))
        }
    }

    private var statusText: String {
        if engine.stats.isNetworkBlocked { return L("Rete bloccata") }
        if !dhtEnabled { return L("DHT disattivato") }
        if isBlocked { return L("Bloccato dal proxy SOCKS5") }
        if engine.stats.dhtNodes == 0 { return L("Connessione ai nodi…") }
        return engine.stats.dhtNodes == 1
            ? LF("%ld nodo connesso", engine.stats.dhtNodes)
            : LF("%ld nodi connessi", engine.stats.dhtNodes)
    }

    private var blockedNotice: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(Typography.captionText)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Il proxy SOCKS5 blocca il DHT per evitare leak DNS."))
                Text(L("Attiva «Consenti DHT con proxy SOCKS5» se il proxy supporta UDP ASSOCIATE."))
                    .foregroundStyle(palette.tertiary)
            }
            .font(Typography.captionText)
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(palette.amberText)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var countersGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
            spacing: 8
        ) {
            counterCell("Nodi", value: engine.stats.dhtNodes > 0 ? "\(engine.stats.dhtNodes)" : nil)
            counterCell("Cache nodi", value: optionalText(counters.dhtNodeCache))
            counterCell("Torrent", value: optionalText(counters.dhtTorrents))
            counterCell("Peer annunciati", value: optionalText(counters.dhtPeers))
            counterCell("Messaggi ↓", value: optionalText(counters.dhtMessagesIn))
            counterCell("Messaggi ↑", value: optionalText(counters.dhtMessagesOut))
            counterCell("Byte ↓", value: optionalBytes(counters.dhtBytesIn))
            counterCell("Byte ↑", value: optionalBytes(counters.dhtBytesOut))
            counterCell("Annunci non validi", value: optionalText(counters.dhtInvalidAnnounce))
        }
    }

    private func counterCell(_ label: String, value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L(label))
                .font(Typography.microText)
                .foregroundStyle(palette.tertiary)
            Text(value ?? "—")
                .font(Typography.captionMediumRoundedText)
                .monospacedDigit()
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func optionalText(_ value: Int64?) -> String? {
        guard let value else { return nil }
        return "\(value)"
    }

    private func optionalBytes(_ value: Int64?) -> String? {
        guard let value else { return nil }
        return Fmt.bytes(max(value, 0))
    }

    private var actions: some View {
        VStack(spacing: 7) {
            Button {
                engine.dhtAnnounceNow()
            } label: {
                Label(L("Annuncia al DHT ora"), systemImage: "dot.radiowaves.left.and.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(!isRunning)
            .help(L("Re-annuncia i torrent attivi ai nodi DHT"))

            Button {
                engine.dhtRebootstrap()
            } label: {
                Label(L("Ricollega ai nodi di bootstrap"), systemImage: "arrow.triangle.2.circlepath")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(!isRunning)
            .help(L("Riavvia il nodo DHT con i nodi di bootstrap predefiniti"))

            Button(action: onOpenDiagnostics) {
                Label(L("Diagnostica rete"), systemImage: "stethoscope")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .font(Typography.smallMediumText)
            .foregroundStyle(palette.secondary)
            .padding(.top, 2)
        }
    }
}
