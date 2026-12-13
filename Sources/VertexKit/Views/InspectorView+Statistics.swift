import SwiftUI

// Statistics tab: per-torrent cap and session counters sampled by the bridge.
extension InspectorView {
    // MARK: - Statistics tab

    /// Only what the grid above the tabs does not already show: the per-torrent
    /// speed cap and the session counters sampled by the bridge every ~1.5 s.
    /// Size, downloaded, uploaded, ratio and rates live in `statsGrid`, so
    /// repeating them here would just duplicate the same eight cells.
    /// The session block shows "—" until the first sample: a fresh launch must
    /// not claim "0 connected peers".
    @ViewBuilder
    func statisticsContent(_ palette: Palette) -> some View {
        let counters = engine.stats.counters
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Limiti di velocità")
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
            ) {
                statCell("Limite download", limitText(torrent.downloadLimitBytes), palette)
                statCell("Limite upload", limitText(torrent.uploadLimitBytes), palette)
            }

            SectionLabel(text: "Sessione")
            if counters.hasSample {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                    spacing: 8
                ) {
                    statCell("Peer connessi", counterText(counters.peersConnected), palette)
                    statCell("Peer TCP", counterText(counters.peersTCP), palette)
                    statCell("Peer uTP", counterText(counters.peersUTP), palette)
                    statCell("Nodi DHT", "\(engine.stats.dhtNodes)", palette)
                    statCell("Payload ricevuto", counterBytes(counters.payloadDown), palette)
                    statCell("Payload inviato", counterBytes(counters.payloadUp), palette)
                    statCell("Overhead IP ↓", counterBytes(counters.ipOverheadDown), palette)
                    statCell("Overhead IP ↑", counterBytes(counters.ipOverheadUp), palette)
                    statCell("Coda disco", counterText(counters.diskQueue), palette)
                    statCell("Blocchi in cache", counterText(counters.diskCached), palette)
                    statCell("Perdite uTP", counterText(counters.utpLoss), palette)
                    statCell("Timeout uTP", counterText(counters.utpTimeout), palette)
                    statCell("Annunci in coda", counterText(counters.trackerQueued), palette)
                }
            } else {
                Text(L("In attesa del primo campione delle statistiche di sessione…"))
                    .font(Typography.captionText)
                    .foregroundStyle(palette.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func limitText(_ bytes: Int) -> String {
        guard bytes > 0 else { return L("Illimitato") }
        return Fmt.rate(Int64(bytes))
    }

    func counterText(_ value: Int64?) -> String {
        guard let value else { return "—" }
        return "\(value)"
    }

    func counterBytes(_ value: Int64?) -> String {
        guard let value else { return "—" }
        return Fmt.bytes(max(value, 0))
    }
}
