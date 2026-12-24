import AppKit
import SwiftUI

struct NetworkDiagnosticsView: View {
    @ObservedObject var engine: TorrentEngine
    let onClose: () -> Void
    let onOpenSettings: () -> Void

    @Environment(\.colorScheme) private var scheme
    @StateObject private var tester = PortReachabilityTester()
    /// Resolved once per presentation (in `onAppear`) instead of as a
    /// `@StateObject` default, which would re-run `getifaddrs` on every
    /// struct construction while this view is alive.
    @StateObject private var localIP = UIState("—")
    @AppStorage(PrefKey.dhtEnabled) private var dhtEnabled = PrefDefault.dhtEnabled
    @AppStorage(PrefKey.proxyAllowDHT) private var proxyAllowDHT = PrefDefault.proxyAllowDHT
    @AppStorage(PrefKey.upnpEnabled) private var upnpEnabled = PrefDefault.upnpEnabled

    private var upnpDisabledReason: String? {
        DiagnosticsPresentation.upnpDisabledReason(
            isProxyActive: engine.stats.isProxyActive,
            upnpEnabled: upnpEnabled
        )
    }

    private var testPort: Int {
        DiagnosticsPresentation.reachabilityPort(
            tcp: engine.stats.portmap.tcp,
            effectivePort: engine.stats.effectivePort
        )
    }

    private var checks: [DiagnosticCheck] {
        DiagnosticsChecklist.checks(
            stats: engine.stats,
            upnpEnabled: upnpEnabled,
            dhtEnabled: dhtEnabled,
            proxyAllowDHT: proxyAllowDHT
        )
    }

    var body: some View {
        let palette = Palette(scheme: scheme)

        VStack(spacing: 0) {
            ModalHeader(
                icon: "network",
                title: "Diagnostica rete",
                subtitle: "Porta, mapping UPnP/NAT-PMP e raggiungibilità esterna",
                iconSize: 38,
                onClose: onClose
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    checklistCard(palette)
                    BindCandidateBanner(engine: engine, palette: palette)
                    statusGrid(palette)
                    proxyCard(palette)
                    listenErrorCard(palette)
                    mappingCard(palette)
                    reachabilityCard(palette)
                    if !engine.stats.isProxyActive {
                        instructions(palette)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)

            ModalFooterBar(palette: palette) {
                Button(L("Impostazioni rete")) {
                    onOpenSettings()
                }
                .buttonStyle(SecondaryButtonStyle())
            } trailing: {
                Button(L("Chiudi")) {
                    onClose()
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.cancelAction)
            }
        }
        .frame(
            minWidth: 560,
            idealWidth: 620,
            maxWidth: 620,
            minHeight: 480,
            idealHeight: 650,
            maxHeight: 650
        )
        .background(AmbientBackground(ignoresSafeArea: false))
        .onAppear { localIP.value = LocalNetwork.primaryIPv4Address() ?? "—" }
        .onDisappear { tester.cancel() }
        .onChange(of: testPort) { _, _ in
            // A poll delivering/changing the UPnP mapping must not cancel
            // a test already in flight (its result refers to the port it
            // started with); only discard a completed result if the port
            // it referred to has since changed.
            if tester.state != .running {
                tester.reset()
            }
        }
        .onChange(of: engine.stats.isProxyActive) { _, active in
            if active { tester.reset() }
        }
    }

    private func checklistCard(_ palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionLabel(text: "Stato")
            ForEach(checks) { check in
                HStack(spacing: 8) {
                    Image(systemName: checklistSymbol(check.status))
                        .font(Typography.smallSemiboldText)
                        .foregroundStyle(checklistColor(check.status, palette))
                        .frame(width: 16)
                    Text(check.title)
                        .font(Typography.smallMediumText)
                        .foregroundStyle(palette.text)
                    Text(check.detail)
                        .font(Typography.smallText)
                        .foregroundStyle(palette.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(palette.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.stroke, lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    private func checklistSymbol(_ status: DiagnosticCheckStatus) -> String {
        switch status {
        case .ok: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        case .info: return "info.circle"
        }
    }

    private func checklistColor(_ status: DiagnosticCheckStatus, _ palette: Palette) -> Color {
        switch status {
        case .ok: return palette.greenText
        case .warning: return palette.amberText
        case .error: return palette.coralText
        case .info: return palette.tertiary
        }
    }

    private func statusGrid(_ palette: Palette) -> some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
            spacing: 10
        ) {
            statusCard(
                title: "Stato",
                value: L(engine.stats.isListening ? "In ascolto" : "Non in ascolto"),
                detail: L(engine.stats.isListening ? "socket TCP/UDP attivo" : "in attesa del socket"),
                color: engine.stats.isListening ? Theme.green : Theme.coral,
                palette: palette
            )

            statusCard(
                title: "Porta",
                value: engine.stats.effectivePort > 0 ? "\(engine.stats.effectivePort)" : "—",
                detail: engine.stats.actualPort > 0 && engine.stats.actualPort != engine.stats.port
                    ? LF("configurata %ld", engine.stats.port)
                    : L("TCP e UDP"),
                palette: palette
            )

            statusCard(
                title: engine.stats.isBoundToAddress ? "Indirizzo associato" : "IP locale",
                value: engine.stats.isBoundToAddress ? engine.stats.bindAddress : localIP.value,
                detail: engine.stats.isBoundToAddress
                    ? L("solo questa interfaccia")
                    : L("interfaccia di rete principale"),
                palette: palette
            )

            let dhtDisabled = DiagnosticsPresentation.dhtDisabledReason(
                isProxyActive: engine.stats.isProxyActive,
                dhtEnabled: dhtEnabled,
                proxyAllowDHT: proxyAllowDHT,
                isProxyFailClosed: engine.stats.proxy.isFailClosed
            )
            statusCard(
                title: "Nodi DHT",
                value: dhtDisabled == nil ? "\(engine.stats.dhtNodes)" : "—",
                detail: dhtDisabled
                    ?? L(engine.stats.dhtNodes > 0 ? "rete DHT attiva" : "in connessione"),
                color: dhtDisabled == nil
                    ? (engine.stats.dhtNodes > 0 ? Theme.blue : Theme.amber)
                    : palette.tertiary,
                palette: palette
            )
        }
    }

    private func statusCard(
        title: String,
        value: String,
        detail: String,
        color: Color? = nil,
        palette: Palette
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionLabel(text: title)
            HStack(spacing: 6) {
                if let color {
                    Circle()
                        .fill(color)
                        .frame(width: 6, height: 6)
                }
                Text(value)
                    .font(Typography.rowTitleText)
                    .monospacedDigit()
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Text(detail)
                .font(Typography.microText)
                .foregroundStyle(palette.tertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .vertexCard(palette, radius: 11)
    }

    @ViewBuilder
    private func proxyCard(_ palette: Palette) -> some View {
        if engine.stats.isProxyActive {
            let hasError = engine.stats.proxy.hasError
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Proxy SOCKS5")

                HStack(spacing: 9) {
                    Image(systemName: hasError ? "exclamationmark.shield.fill" : "shield.lefthalf.filled")
                        .font(Typography.bodyLargeMediumText)
                        .foregroundStyle(hasError ? palette.coralText : palette.mintText)
                        .frame(width: 20)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(L(hasError ? "Proxy non raggiungibile" : "Proxy attivo"))
                                .font(Typography.bodyLargeMediumText)
                                .foregroundStyle(palette.text)
                            if !engine.stats.proxy.hostname.isEmpty, engine.stats.proxy.port > 0 {
                                Text(verbatim: "\(engine.stats.proxy.hostname):\(engine.stats.proxy.port)")
                                    .font(Typography.captionMonoText)
                                    .foregroundStyle(hasError ? palette.coralText : palette.mintText)
                            }
                            if engine.stats.proxy.auth {
                                Text(verbatim: "RFC 1929")
                                    .font(Typography.captionMicroSemiboldText)
                                    .foregroundStyle(hasError ? palette.coralText : palette.mintText)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(
                                        Capsule().fill((hasError ? Theme.coral : Theme.mint).opacity(0.12))
                                    )
                            }
                        }
                        if hasError {
                            Text(
                                LF(
                                    "Errore di connessione: %@. Il traffico è bloccato per prevenire leak.",
                                    engine.stats.proxy.localizedError)
                            )
                            .font(Typography.microText)
                            .foregroundStyle(palette.coralText)
                        } else {
                            Text(L("Tutto il traffico verso tracker e peer è instradato via SOCKS5"))
                                .font(Typography.microText)
                                .foregroundStyle(palette.secondary)
                        }
                    }

                    Spacer()
                }
                .padding(12)
                .vertexCard(palette, radius: 12)
            }
        }
    }

    /// Shown only when the pinned address cannot be used: that is what happens
    /// when the VPN tunnel is down and the engine refuses to fall back to the
    /// physical interface.
    @ViewBuilder
    private func listenErrorCard(_ palette: Palette) -> some View {
        if !engine.stats.listenError.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Ascolto non disponibile")

                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(Typography.captionText)
                            .foregroundStyle(palette.coralText)
                        Text(RuntimeErrorLocalizer.torrent(engine.stats.listenError))
                            .font(Typography.captionMonoText)
                            .foregroundStyle(palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Text(
                        L(
                            "L'indirizzo associato non è utilizzabile: il tunnel è spento o l'interfaccia è cambiata. Vertex non ripiega sulle altre interfacce."
                        )
                    )
                    .font(Typography.microText)
                    .foregroundStyle(palette.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .vertexCard(palette, radius: 12)
            }
        }
    }

    private func mappingCard(_ palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Mapping UPnP / NAT-PMP")

            if let reason = upnpDisabledReason {
                HStack(spacing: 9) {
                    Image(systemName: "wifi.router")
                        .font(Typography.bodyMediumText)
                        .foregroundStyle(palette.tertiary)
                        .frame(width: 20)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("UPnP / NAT-PMP disattivato"))
                            .font(Typography.bodyLargeMediumText)
                            .foregroundStyle(palette.text)
                        Text(reason)
                            .font(Typography.microText)
                            .foregroundStyle(palette.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 4)
                }
                .padding(12)
                .vertexCard(palette, radius: 12)
            } else {
                mappingRows(palette)
            }
        }
    }

    @ViewBuilder
    private func mappingRows(_ palette: Palette) -> some View {
        VStack(spacing: 0) {
            mappingRow("TCP", info: engine.stats.portmap.tcp, palette: palette)
            Hairline(palette: palette)
            mappingRow("UDP", info: engine.stats.portmap.udp, palette: palette)

            if !engine.stats.portmap.error.isEmpty {
                Hairline(palette: palette)
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(Typography.captionTinyText)
                        .foregroundStyle(palette.coralText)
                    Text(engine.stats.portmap.localizedError)
                        .font(Typography.captionSmallText)
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 8)
            }
        }
        .padding(.horizontal, 12)
        .vertexCard(palette, radius: 12)

        if !engine.stats.portmap.tcp.mapped && !engine.stats.portmap.udp.mapped
            && !engine.stats.portmap.hasError
        {
            Text(L("Nessuna mappatura rilevata. Il router potrebbe avere UPnP/NAT-PMP disabilitato."))
                .font(Typography.captionSmallText)
                .foregroundStyle(palette.tertiary)
        }
    }

    private func mappingRow(_ label: String, info: PortMapInfo, palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Circle()
                    .fill(info.mapped ? Theme.green : (info.hasError ? Theme.coral : Theme.amber))
                    .frame(width: 6, height: 6)

                Text(label)
                    .font(Typography.bodySemiboldText)
                    .foregroundStyle(palette.text)

                Spacer()

                if info.mapped {
                    Text(LF("porta esterna %ld", info.externalPort))
                        .font(Typography.captionMediumRoundedText)
                        .monospacedDigit()
                        .foregroundStyle(palette.secondary)
                    if !info.transport.isEmpty {
                        Text(info.transport)
                            .font(Typography.captionMicroSemiboldText)
                            .foregroundStyle(palette.greenText)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Theme.green.opacity(0.12)))
                    }
                } else {
                    Text(L("non mappata"))
                        .font(Typography.captionMediumText)
                        .foregroundStyle(palette.tertiary)
                }
            }

            if info.hasError {
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(Typography.captionTinyText)
                        .foregroundStyle(palette.coralText)
                    Text(info.localizedError)
                        .font(Typography.captionSmallText)
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 14)
            }
        }
        .padding(.vertical, 8)
    }

    private func reachabilityCard(_ palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionLabel(text: "Raggiungibilità esterna")

            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top, spacing: 8) {
                    testStateIcon
                        .font(Typography.bodyLargeSemiboldText)
                        .padding(.top, 1)

                    Text(testStateText)
                        .font(Typography.smallText)
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 4)

                    if isTesting {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                if let publicIP = tester.publicIP {
                    // Render against the port the test actually probed: the
                    // effective port may have changed while it was running.
                    let endpointPort = tester.testedPort ?? testPort
                    let endpoint =
                        publicIP.contains(":")
                        ? "[\(publicIP)]:\(endpointPort)"
                        : "\(publicIP):\(endpointPort)"
                    HStack(spacing: 8) {
                        Text(verbatim: endpoint)
                            .font(Typography.captionMonoText)
                            .foregroundStyle(palette.text)
                            .textSelection(.enabled)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Spacer()

                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(endpoint, forType: .string)
                            engine.showToast(L("Indirizzo copiato"), kind: .info)
                        } label: {
                            Label(L("Copia"), systemImage: "doc.on.doc")
                        }
                        .buttonStyle(SmallButtonStyle())
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(palette.input)
                    )
                }

                HStack(spacing: 8) {
                    Button(testButtonTitle) {
                        tester.start(port: testPort)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(testPort <= 0 || isTesting || engine.stats.isProxyActive)

                    if engine.stats.isProxyActive {
                        Text(L("Test non disponibile con proxy SOCKS5 attivo"))
                            .font(Typography.captionTinyNarrowText)
                            .foregroundStyle(palette.tertiary)
                    } else if case .idle = tester.state {
                        Text(L("Test TCP tramite check-host.net"))
                            .font(Typography.captionTinyNarrowText)
                            .foregroundStyle(palette.tertiary)
                    }
                }
            }
            .padding(12)
            .vertexCard(palette, radius: 12)
        }
    }

    private var isTesting: Bool {
        if case .running = tester.state { return true }
        return false
    }

    private var testButtonTitle: String {
        switch tester.state {
        case .idle, .running:
            return L("Testa porta")
        default:
            return L("Riprova")
        }
    }

    private var testStateText: String {
        if engine.stats.isProxyActive {
            return L(
                "Il test esterno di raggiungibilità non è applicabile quando il traffico passa attraverso il proxy SOCKS5."
            )
        }
        switch tester.state {
        case .idle:
            return L(
                "Verifica se la porta TCP è raggiungibile da Internet. L'IP pubblico viene inviato a check-host.net solo quando avvii il test."
            )
        case .running:
            return L("Test in corso: attendo la risposta dei nodi esterni…")
        case .open(let open, let total):
            if total == 1 {
                return LF(
                    "Porta raggiungibile dal nodo esterno verificato (%ld su %ld). Il NAT/router inoltra correttamente il traffico.",
                    open, total)
            }
            if open == 1 {
                return LF(
                    "Porta raggiungibile da %ld nodo esterno su %ld. Il NAT/router inoltra correttamente il traffico.",
                    open, total)
            }
            return LF(
                "Porta raggiungibile da %ld nodi esterni su %ld. Il NAT/router inoltra correttamente il traffico.",
                open, total)
        case .closed(let total):
            return total == 1
                ? LF(
                    "Nessun nodo esterno ha raggiunto la porta (%ld verificato). Controlla port forwarding, UPnP e firewall del router.",
                    total)
                : LF(
                    "Nessuno dei %ld nodi esterni ha raggiunto la porta. Controlla port forwarding, UPnP e firewall del router.",
                    total)
        case .failed(let message):
            return message
        }
    }

    private var testStateIcon: some View {
        let palette = Palette(scheme: scheme)
        return Group {
            switch tester.state {
            case .idle:
                Image(systemName: "questionmark.circle")
                    .foregroundStyle(palette.amberText)
            case .running:
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(palette.blueText)
            case .open:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(palette.greenText)
            case .closed:
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(palette.coralText)
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(palette.coralText)
            }
        }
    }

    private func instructions(_ palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionLabel(text: "Se la porta risulta chiusa")

            if engine.stats.isBoundToAddress {
                instruction(
                    LF(
                        "Vertex è associato a %@: sul server pubblico inoltra TCP e UDP %ld verso questo indirizzo.",
                        engine.stats.bindAddress, engine.stats.effectivePort), palette)
                instruction(
                    L(
                        "Se l'indirizzo non compare più tra le interfacce, il tunnel è spento e Vertex non apre la porta."
                    ), palette)
                instruction(
                    L(
                        "In configurazioni split-tunneling, verifica che il test porta rifletta l'IP del gateway del tunnel."
                    ), palette)
            } else {
                instruction(
                    LF(
                        "Abilita UPnP/NAT-PMP nel router, oppure inoltra TCP e UDP %ld verso %@.",
                        engine.stats.effectivePort, localIP.value), palette)
                instruction(
                    L(
                        "Verifica che l'IP WAN del router coincida con l'IP pubblico: se è diverso potresti essere dietro CGNAT."
                    ), palette)
            }
            instruction(L("Il test copre solo il TCP; il traffico UDP/uTP non è verificato."), palette)
        }
    }

    private func instruction(_ text: String, _ palette: Palette) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Circle()
                .fill(palette.tertiary)
                .frame(width: 3.5, height: 3.5)
                .padding(.top, 5)
            Text(text)
                .font(Typography.captionSmallText)
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

}
