import SwiftUI

/// Files of the `.torrent` about to be added, with the size of the choice
/// against the free space in the destination.
struct TorrentFileList: View {
    let preview: TorrentPreview
    @Binding var excluded: Set<Int>
    let freeSpace: Int64?
    let palette: Palette

    var body: some View {
        let selected = preview.selectedSize(excluding: excluded)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(
                    LF(
                        "%ld di %ld file · %@", preview.files.count - excluded.count, preview.files.count,
                        Fmt.bytes(selected))
                )
                .font(Typography.smallMediumText)
                .foregroundStyle(palette.text)
                Spacer()
                Button(L("Tutti")) { excluded = [] }
                    .buttonStyle(SmallButtonStyle())
                Button(L("Nessuno")) { excluded = Set(preview.files.map(\.index)) }
                    .buttonStyle(SmallButtonStyle())
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(preview.files) { file in
                        row(file)
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(height: min(CGFloat(preview.files.count) * 22 + 4, 150))

            if let freeSpace {
                Text(
                    selected > freeSpace
                        ? LF("Spazio insufficiente: servono %@, liberi %@", Fmt.bytes(selected), Fmt.bytes(freeSpace))
                        : LF("Spazio libero: %@", Fmt.bytes(freeSpace))
                )
                .font(Typography.microText)
                .foregroundStyle(selected > freeSpace ? palette.coralText : palette.tertiary)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .vertexCard(palette, radius: 11)
    }

    private func row(_ file: TorrentPreview.File) -> some View {
        Toggle(
            isOn: Binding(
                get: { !excluded.contains(file.index) },
                set: { wanted in
                    if wanted {
                        excluded.remove(file.index)
                    } else {
                        excluded.insert(file.index)
                    }
                }
            )
        ) {
            HStack(spacing: 8) {
                Text(verbatim: file.path)
                    .font(Typography.smallText)
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Text(verbatim: Fmt.bytes(file.size))
                    .font(Typography.microRoundedText)
                    .foregroundStyle(palette.tertiary)
            }
        }
        .toggleStyle(.checkbox)
        .frame(height: 18)
    }
}
