import AppKit
import SwiftUI

// Peers tab: peer rows and the hover tooltip (AppKit tracking area + bubble).
extension InspectorView {
    @ViewBuilder
    func peersContent(_ palette: Palette) -> some View {
        if let detail = currentDetail {
            let peers = detail.peers
            if !peers.isEmpty {
                LazyVStack(spacing: 0) {
                    ForEach(peers) { peer in
                        peerRow(peer, palette)
                        if peer.id != peers.last?.id {
                            Hairline(palette: palette)
                        }
                    }
                }
            } else {
                waiting(palette, text: "Nessun peer connesso")
            }
        } else {
            loadingDetail(palette)
        }
    }

    func peerRow(_ peer: TorrentPeer, _ palette: Palette) -> some View {
        let hovered = hoveredPeerTooltip.value
        let isFlagsHovered = hovered?.peerID == peer.id && hovered?.kind == .flags
        let isSourceHovered = hovered?.peerID == peer.id && hovered?.kind == .source

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let code = GeoIP.countryCode(forEndpoint: peer.endpoint) {
                    let countryName = GeoIP.countryName(for: code)
                    PeerTooltipTargetView(
                        peerID: peer.id,
                        kind: .location,
                        accessibilityLabel: countryName,
                        activeTooltip: hoveredPeerTooltip
                    ) {
                        Text(verbatim: GeoIP.flag(for: code) ?? "")
                            .font(Typography.smallText)
                    }
                } else if GeoIP.isLocalEndpoint(peer.endpoint) {
                    PeerTooltipTargetView(
                        peerID: peer.id,
                        kind: .location,
                        accessibilityLabel: L("Rete locale"),
                        activeTooltip: hoveredPeerTooltip
                    ) {
                        Image(systemName: "house.fill")
                            .font(Typography.captionSmallText)
                            .foregroundStyle(palette.tertiary)
                    }
                }

                Text(peer.client.isEmpty ? L("Handshake…") : peer.client)
                    .font(Typography.smallMediumText)
                    .foregroundStyle(peer.client.isEmpty ? palette.tertiary : palette.text)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if !peer.flags.isEmpty {
                    let flagsHelp = PeerFlagPresentation.description(for: peer.flags)
                    PeerTooltipTargetView(
                        peerID: peer.id,
                        kind: .flags,
                        accessibilityLabel: flagsHelp.isEmpty ? peer.flags : flagsHelp,
                        activeTooltip: hoveredPeerTooltip
                    ) {
                        Text(verbatim: peer.flags)
                            .font(Typography.captionTinyMonoText)
                            .foregroundStyle(palette.mintText)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Theme.mint.opacity(isFlagsHovered ? 0.20 : 0.11)))
                            .overlay(
                                Capsule()
                                    .stroke(Theme.mint.opacity(isFlagsHovered ? 0.45 : 0), lineWidth: 0.8)
                                    .allowsHitTesting(false)
                            )
                    }
                }

                if !peer.source.isEmpty {
                    let sourceHelp = PeerSourcePresentation.description(for: peer.source)
                    PeerTooltipTargetView(
                        peerID: peer.id,
                        kind: .source,
                        accessibilityLabel: sourceHelp.isEmpty ? peer.source : sourceHelp,
                        activeTooltip: hoveredPeerTooltip
                    ) {
                        Text(verbatim: peer.source)
                            .font(Typography.captionMicroSemiboldText)
                            .foregroundStyle(isSourceHovered ? palette.secondary : palette.tertiary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(isSourceHovered ? 0.12 : 0.06)))
                            .overlay(
                                Capsule()
                                    .stroke(palette.strokeStrong.opacity(isSourceHovered ? 0.6 : 0), lineWidth: 0.8)
                                    .allowsHitTesting(false)
                            )
                    }
                }

                Spacer(minLength: 4)

                Text(Fmt.percent(peer.progress))
                    .font(Typography.microRoundedMediumText)
                    .monospacedDigit()
                    .foregroundStyle(palette.secondary)
            }

            HStack(spacing: 8) {
                Text(verbatim: peer.endpoint)
                    .font(Typography.captionTinyMonoText)
                    .foregroundStyle(palette.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)

                Spacer(minLength: 4)

                if peer.downloadRate > 0 {
                    SpeedText(value: peer.downloadRate, upload: false, compact: true)
                }
                if peer.uploadRate > 0 {
                    SpeedText(value: peer.uploadRate, upload: true, compact: true)
                }
            }
        }
        .padding(.vertical, 7)
    }

    func resolvedPeerTooltipText(for tip: PeerTooltipState) -> String? {
        guard let peer = currentDetail?.peers.first(where: { $0.id == tip.peerID }) else {
            return nil
        }
        switch tip.kind {
        case .location:
            if let code = GeoIP.countryCode(forEndpoint: peer.endpoint) {
                let name = GeoIP.countryName(for: code)
                return name.isEmpty ? nil : name
            }
            return GeoIP.isLocalEndpoint(peer.endpoint) ? L("Rete locale") : nil
        case .flags:
            let description = PeerFlagPresentation.description(for: peer.flags)
            return description.isEmpty ? nil : description
        case .source:
            let description = PeerSourcePresentation.description(for: peer.source)
            return description.isEmpty ? nil : description
        }
    }

    @ViewBuilder
    func peerTooltipOverlay(_ palette: Palette) -> some View {
        if let tip = hoveredPeerTooltip.value,
            let text = resolvedPeerTooltipText(for: tip)
        {
            GeometryReader { geo in
                let containerGlobal = geo.frame(in: .global)
                let localRect = CGRect(
                    x: tip.globalFrame.minX - containerGlobal.minX,
                    y: tip.globalFrame.minY - containerGlobal.minY,
                    width: tip.globalFrame.width,
                    height: tip.globalFrame.height
                )
                if let placement = PeerBadgeTooltipLayout.placement(
                    badgeRect: localRect,
                    containerSize: geo.size
                ) {
                    let leadingPad = placement.alignTrailing ? 12 : placement.horizontalInset
                    let trailingPad = placement.alignTrailing ? placement.horizontalInset : 12
                    if placement.showBelow {
                        VStack(spacing: 0) {
                            HStack(spacing: 0) {
                                if placement.alignTrailing { Spacer(minLength: 0) }
                                PeerTooltipBubble(text: text, palette: palette)
                                if !placement.alignTrailing { Spacer(minLength: 0) }
                            }
                            .padding(.leading, leadingPad)
                            .padding(.trailing, trailingPad)
                            .padding(.top, placement.verticalAnchorY)
                            Spacer(minLength: 0)
                        }
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    } else {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            HStack(spacing: 0) {
                                if placement.alignTrailing { Spacer(minLength: 0) }
                                PeerTooltipBubble(text: text, palette: palette)
                                if !placement.alignTrailing { Spacer(minLength: 0) }
                            }
                            .padding(.leading, leadingPad)
                            .padding(.trailing, trailingPad)
                        }
                        .frame(width: geo.size.width, height: placement.verticalAnchorY, alignment: .bottomLeading)
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

@MainActor
private final class PeerTooltipFrameBox: ObservableObject {
    var rect = CGRect.zero
}

private final class PeerTooltipTrackingNSView: NSView {
    var onHoverChange: ((Bool, CGRect) -> Void)?
    private var trackingArea: NSTrackingArea?
    private var isHovered = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil, isHovered {
            isHovered = false
            onHoverChange?(false, .zero)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        onHoverChange?(true, swiftUIGlobalFrame())
    }

    override func mouseExited(with event: NSEvent) {
        guard isHovered else { return }
        isHovered = false
        onHoverChange?(false, .zero)
    }

    private func swiftUIGlobalFrame() -> CGRect {
        guard let window else { return .zero }
        let winRect = convert(bounds, to: nil)
        let contentHeight = window.contentView?.bounds.height ?? window.frame.height
        return CGRect(
            x: winRect.minX,
            y: contentHeight - winRect.maxY,
            width: winRect.width,
            height: winRect.height
        )
    }
}

private struct PeerTooltipTrackingOverlay: NSViewRepresentable {
    let onHoverChange: (Bool, CGRect) -> Void

    func makeNSView(context: Context) -> PeerTooltipTrackingNSView {
        let view = PeerTooltipTrackingNSView()
        view.onHoverChange = onHoverChange
        return view
    }

    func updateNSView(_ nsView: PeerTooltipTrackingNSView, context: Context) {
        nsView.onHoverChange = onHoverChange
    }
}

private struct PeerTooltipTargetView<Content: View>: View {
    let peerID: String
    let kind: PeerTooltipState.Kind
    let accessibilityLabel: String
    @ObservedObject var activeTooltip: UIState<PeerTooltipState?>
    @ViewBuilder let content: () -> Content

    @StateObject private var frameBox = PeerTooltipFrameBox()

    var body: some View {
        content()
            .contentShape(Rectangle())
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { newFrame in
                frameBox.rect = newFrame
                if let current = activeTooltip.value,
                    current.peerID == peerID,
                    current.kind == kind,
                    current.globalFrame != newFrame
                {
                    activeTooltip.value = PeerTooltipState(
                        peerID: peerID,
                        kind: kind,
                        globalFrame: newFrame
                    )
                }
            }
            .overlay {
                PeerTooltipTrackingOverlay { inside, appKitGlobalFrame in
                    if inside {
                        let resolvedFrame =
                            appKitGlobalFrame.width > 0 && appKitGlobalFrame.height > 0
                            ? appKitGlobalFrame
                            : frameBox.rect
                        activeTooltip.value = PeerTooltipState(
                            peerID: peerID,
                            kind: kind,
                            globalFrame: resolvedFrame
                        )
                    } else if activeTooltip.value?.peerID == peerID,
                        activeTooltip.value?.kind == kind
                    {
                        activeTooltip.value = nil
                    }
                }
            }
            .onDisappear {
                if activeTooltip.value?.peerID == peerID,
                    activeTooltip.value?.kind == kind
                {
                    activeTooltip.value = nil
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(accessibilityLabel))
    }
}

private struct PeerTooltipBubble: View {
    let text: String
    let palette: Palette

    var body: some View {
        Text(text)
            .font(Typography.captionMediumText)
            .foregroundStyle(palette.text)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(palette.isDark ? Color(hex: 0x181C26).opacity(0.96) : Color.white.opacity(0.97))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.strokeStrong, lineWidth: 1)
                    .allowsHitTesting(false)
            )
            .shadow(color: palette.shadow, radius: 10, x: 0, y: 4)
            .allowsHitTesting(false)
    }
}
