import AppKit
import SwiftUI

/// Counts shown as badges on the inspector tabs. The detail may not be loaded
/// yet, so a missing detail is zero rather than a spinner.
enum InspectorBadge {
    static func count(for tab: DetailTab, detail: TorrentDetail?) -> Int {
        guard let detail else { return 0 }
        switch tab {
        case .files: return detail.files.count
        case .peers: return detail.peers.count
        case .trackers: return detail.trackers.count
        case .stats: return 0
        }
    }
}

package enum InspectorTrackerMutation {
    package static func reconcile(
        added: [String],
        removed: Set<String>,
        with detailTrackers: [TorrentTracker]
    ) -> (added: [String], removed: Set<String>) {
        let presentLower = Set(detailTrackers.map { $0.url.lowercased() })
        let remainingAdded = added.filter { !presentLower.contains($0.lowercased()) }
        let remainingRemoved = removed.intersection(presentLower)
        return (remainingAdded, remainingRemoved)
    }
}

enum DetailTab: String, CaseIterable, Identifiable {
    case files = "files"
    case peers = "peers"
    case trackers = "trackers"
    case stats = "stats"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .files: return L("File")
        case .peers: return L("Peer")
        case .trackers: return L("Tracker")
        case .stats: return L("Statistiche")
        }
    }
}

struct PeerTooltipState: Equatable {
    enum Kind: Equatable {
        case location
        case flags
        case source
    }

    let peerID: String
    let kind: Kind
    var globalFrame: CGRect
}

struct InspectorView: View {
    @ObservedObject var engine: TorrentEngine
    let torrent: Torrent
    let onClose: () -> Void
    let onDeleteWithFiles: (Torrent) -> Void
    /// Opens the per-torrent speed limit sheet. Defaulted so the rendering tests
    /// and any other caller that only inspects a torrent keep compiling.
    let onEditLimits: () -> Void

    @Environment(\.colorScheme) var scheme
    @AppStorage(PrefKey.uiFileSort) var fileSortRaw = FileSort.name.rawValue
    @AppStorage(PrefKey.uiFileSortAscending) var fileSortAscending = FileSort.name.defaultAscending
    @StateObject var fileOrder = FileOrderCache()
    @StateObject var tab = UIState<DetailTab>(.files)
    @StateObject var newTracker = UIState("")
    @StateObject var pendingAddedTrackers = UIState<[String]>([])
    @StateObject var pendingRemovedTrackers = UIState<Set<String>>([])
    @StateObject var pendingTrackerMutations = UIState(0)
    @StateObject var trackerSessionID = UIState(0)
    @StateObject var isUpdatingTrackers = UIState(false)
    @StateObject var trackerUnlockTask = UIState<Task<Void, Never>?>(nil)
    @StateObject var hoveredPeerTooltip = UIState<PeerTooltipState?>(nil)

    /// Detail matching `self.torrent`, or `nil` while the async load is in flight.
    var currentDetail: TorrentDetail? {
        if let selectedID = engine.selectedID, selectedID != torrent.id {
            return nil
        }
        return engine.detail
    }

    init(
        engine: TorrentEngine,
        torrent: Torrent,
        initialTab: DetailTab = .files,
        initialPeerTooltip: PeerTooltipState? = nil,
        onClose: @escaping () -> Void,
        onDeleteWithFiles: @escaping (Torrent) -> Void,
        onEditLimits: @escaping () -> Void = {}
    ) {
        _engine = ObservedObject(wrappedValue: engine)
        self.torrent = torrent
        _tab = StateObject(wrappedValue: UIState(initialTab))
        _hoveredPeerTooltip = StateObject(wrappedValue: UIState(initialPeerTooltip))
        self.onClose = onClose
        self.onDeleteWithFiles = onDeleteWithFiles
        self.onEditLimits = onEditLimits
    }

    var body: some View {
        let palette = Palette(scheme: scheme)
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "sidebar.right")
                        .font(Typography.captionMediumText)
                        .foregroundStyle(palette.tertiary)
                    Text(L("Dettagli"))
                        .font(Typography.bodySemiboldText)
                        .foregroundStyle(palette.secondary)
                }

                Spacer()

                IconButton(icon: "xmark", help: "Chiudi", size: 24, action: onClose)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 44)

            Hairline(palette: palette)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    overview(palette)
                    saveLocation(palette)
                    actions(palette)
                    if torrent.hasError {
                        errorBanner(palette)
                    }
                    statsGrid(palette)
                    tabs(palette)
                    tabContent(palette)
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxHeight: .infinity)
        .background(palette.panel)
        .overlay {
            peerTooltipOverlay(palette)
                .zIndex(10)
        }
        .onChange(of: torrent.id) { _, _ in
            resetTrackerEditState()
            hoveredPeerTooltip.value = nil
        }
        .onChange(of: tab.value) { _, _ in
            hoveredPeerTooltip.value = nil
        }
        .onChange(of: engine.detail) { _, _ in
            reconcilePendingTrackerMutation()
        }
        .onDisappear {
            trackerUnlockTask.value?.cancel()
            trackerUnlockTask.value = nil
            hoveredPeerTooltip.value = nil
        }
    }

    func overview(_ palette: Palette) -> some View {
        HStack(alignment: .top, spacing: 13) {
            ProgressRing(progress: torrent.displayProgress, phase: torrent.phase, size: 66)

            VStack(alignment: .leading, spacing: 5) {
                Text(torrent.name)
                    .font(Typography.titleText)
                    .foregroundStyle(palette.text)
                    .lineLimit(2)
                    .truncationMode(.middle)

                HStack(spacing: 6) {
                    phasePill(palette)

                    Text(shortHash)
                        .font(Typography.captionTinyMonoText)
                        .foregroundStyle(palette.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
    }

    func phasePill(_ palette: Palette) -> some View {
        let held = torrent.phase.isHeld(networkBlocked: engine.stats.isNetworkBlocked)
        let color = held ? palette.coralText : palette.phaseText(torrent.phase)

        return Group {
            if torrent.phase == .completedPaused {
                HStack(spacing: 3) {
                    Text(L("Completato"))
                        .foregroundStyle(color)
                    Text(L("· In pausa"))
                        .foregroundStyle(palette.mutedText)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(torrent.phase.label))
            } else {
                Text(torrent.phase.statusLabel(networkBlocked: engine.stats.isNetworkBlocked))
                    .foregroundStyle(color)
            }
        }
        .font(Typography.microRoundedSemiboldText)
        .padding(.horizontal, 5)
        .padding(.vertical, 1.5)
        .background(Capsule().fill(torrent.phase == .paused ? palette.input : color.opacity(0.12)))
    }

    func actions(_ palette: Palette) -> some View {
        HStack(spacing: 7) {
            if torrent.paused && !torrent.isQueued {
                Button {
                    engine.resume(torrent)
                } label: {
                    Label(L("Riprendi"), systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .frame(maxWidth: .infinity)
            } else if torrent.isQueued {
                Button {
                    engine.forceStart(torrent)
                } label: {
                    Label(L("Avvia ora"), systemImage: "bolt.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .frame(maxWidth: .infinity)
                .help(L("Avvia subito ignorando i limiti della coda"))

                Button {
                    engine.togglePause(torrent)
                } label: {
                    Label(L("Escludi"), systemImage: "pause.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
                .frame(maxWidth: .infinity)
                .help(L("Escludi dalla coda"))
            } else {
                Button {
                    engine.pause(torrent)
                } label: {
                    Label(L("Pausa"), systemImage: "pause.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
                .frame(maxWidth: .infinity)
            }

            // Four identical circles were ~157 pt of chrome with no hierarchy
            // and gave the torrent name almost no room. The destructive and
            // rare actions move into a menu; pause/resume stays primary.
            Menu {
                Button {
                    engine.reveal(torrent)
                } label: {
                    Label(L("Mostra nel Finder"), systemImage: "folder")
                }

                Button {
                    engine.chooseAndMoveStorage(for: torrent)
                } label: {
                    Label(L("Sposta file…"), systemImage: "folder.badge.gearshape")
                }

                Button {
                    engine.recheck(torrent)
                } label: {
                    Label(L("Verifica file"), systemImage: "checkmark.shield")
                }
                .disabled(!torrent.hasMetadata)

                Button {
                    onEditLimits()
                } label: {
                    Label(L("Limiti di velocità…"), systemImage: "speedometer")
                }

                Button {
                    engine.copyMagnet(for: torrent)
                } label: {
                    Label(L("Copia link magnet"), systemImage: "link")
                }

                Divider()

                Button(role: .destructive) {
                    onDeleteWithFiles(torrent)
                } label: {
                    Label(L("Rimuovi"), systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(Typography.bodyLargeMediumText)
                    .foregroundStyle(palette.secondary)
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .background(Circle().fill(palette.input))
            .overlay(Circle().stroke(palette.stroke, lineWidth: 1).allowsHitTesting(false))
            .help(L("Altre azioni"))
            .accessibilityLabel(Text(L("Altre azioni")))
        }
    }

    /// A healthy torrent never showed where its files live: the save path only
    /// appeared inside the error banner.
    func saveLocation(_ palette: Palette) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "folder")
                .font(Typography.captionMediumText)
                .foregroundStyle(palette.tertiary)

            Text(torrent.savePath)
                .font(Typography.captionMonoText)
                .foregroundStyle(palette.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .help(torrent.savePath)

            Spacer(minLength: 4)

            IconButton(icon: "arrow.up.forward.square", help: "Mostra nel Finder", size: 22) {
                engine.reveal(torrent)
            }
        }
    }

    func errorBanner(_ palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(Typography.captionText)
                Text(L("Errore del torrent"))
                    .font(Typography.smallSemiboldText)
            }
            .foregroundStyle(palette.coralText)

            Text(torrent.localizedError)
                .font(Typography.captionText)
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            Text(torrent.savePath)
                .font(Typography.captionTinyMonoText)
                .foregroundStyle(palette.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(torrent.savePath)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.coral.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Theme.coral.opacity(0.3), lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    func statsGrid(_ palette: Palette) -> some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
            spacing: 8
        ) {
            statCell("Dimensione", Fmt.bytes(torrent.size), palette)
            statCell("Scaricati", Fmt.bytes(torrent.downloaded), palette)
            statCell("Caricati", Fmt.bytes(torrent.uploaded), palette)
            statCell("Rapporto", Fmt.ratio(torrent.ratio), palette)
            statCell(
                "Download", Fmt.rate(torrent.downloadRate), palette,
                accent: torrent.downloadRate > 0 ? palette.mintText : nil)
            statCell(
                "Upload", Fmt.rate(torrent.uploadRate), palette,
                accent: torrent.uploadRate > 0 ? palette.violetText : nil)
            statCell("Peer / Seed", "\(torrent.peers) / \(torrent.seeds)", palette)
            statCell("Tempo rimasto", etaText, palette)
        }
    }

    /// ETA only makes sense for an active download: a finished/seeding torrent
    /// would otherwise show "Completato" under "Tempo rimasto".
    var etaText: String {
        torrent.finished ? "—" : Fmt.eta(torrent.eta)
    }

    func statCell(
        _ label: String,
        _ value: String,
        _ palette: Palette,
        accent: Color? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            SectionLabel(text: label)
            Text(value)
                .font(Typography.smallRoundedSemiboldText)
                .monospacedDigit()
                .foregroundStyle(accent ?? palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .vertexCard(palette, radius: 9)
    }

    func tabs(_ palette: Palette) -> some View {
        SegmentedPicker(
            selection: $tab.value,
            palette: palette,
            height: 25,
            corner: 7,
            horizontalPadding: 2,
            verticalPadding: 2,
            font: Typography.smallMediumText
        ) { option, _ in
            Text(option.label)
            let count = badgeCount(for: option)
            if count > 0 {
                Text(verbatim: "\(count)")
                    .font(Typography.microRoundedSemiboldText)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
            }
        }
    }

    func badgeCount(for tab: DetailTab) -> Int {
        guard let detail = currentDetail else { return 0 }
        if tab == .trackers {
            return effectiveTrackerURLs(from: detail).count
        }
        return InspectorBadge.count(for: tab, detail: detail)
    }

    @ViewBuilder
    func tabContent(_ palette: Palette) -> some View {
        switch tab.value {
        case .files:
            filesContent(palette)
        case .peers:
            peersContent(palette)
        case .trackers:
            trackersContent(palette)
        case .stats:
            statisticsContent(palette)
        }
    }

    func waiting(_ palette: Palette, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "hourglass")
                .font(Typography.captionMediumText)
            Text(L(text))
                .font(Typography.smallText)
        }
        .foregroundStyle(palette.tertiary)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 18)
    }

    func loadingDetail(_ palette: Palette) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(L("In attesa"))
                .font(Typography.smallText)
        }
        .foregroundStyle(palette.tertiary)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 18)
    }

    var shortHash: String {
        guard torrent.id.count > 16 else { return torrent.id }
        return "\(torrent.id.prefix(8))…\(torrent.id.suffix(8))"
    }
}
