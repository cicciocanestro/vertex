import SwiftUI

/// Proposal to follow a bound interface to its new address. Shown in Settings
/// and in Network diagnostics; nothing changes until the button is pressed.
struct BindCandidateBanner: View {
    @ObservedObject var engine: TorrentEngine
    let palette: Palette

    var body: some View {
        if let candidate = engine.bindCandidate {
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(Typography.bodyMediumText)
                    .foregroundStyle(palette.mintText)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("L'interfaccia associata ha un nuovo indirizzo"))
                        .font(Typography.smallMediumText)
                        .foregroundStyle(palette.text)
                    Text(verbatim: candidate.label)
                        .font(Typography.smallMonoText)
                        .foregroundStyle(palette.secondary)
                }
                Spacer(minLength: 8)
                Button(L("Usa questo indirizzo")) {
                    engine.rebind(to: candidate)
                }
                .buttonStyle(SmallButtonStyle())
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .vertexCard(palette, radius: 11)
        }
    }
}
