import SwiftUI

/// Files of the `.torrent` about to be added, with the size of the choice
/// against the free space in the destination.
struct TorrentFileList: View {
    let preview: TorrentPreview
    @Binding var excluded: Set<Int>
    let freeSpace: Int64?
    let palette: Palette

    @AppStorage(PrefKey.uiFileSort) private var sortRaw = FileSort.name.rawValue
    @AppStorage(PrefKey.uiFileSortAscending) private var sortAscending = FileSort.name.defaultAscending
    @StateObject private var order = FileOrderCache()
    /// Measured: names wrap, so the rows have no fixed height.
    @StateObject private var contentHeight: UIState<CGFloat>

    private static let maxListHeight: CGFloat = 220

    init(preview: TorrentPreview, excluded: Binding<Set<Int>>, freeSpace: Int64?, palette: Palette) {
        self.preview = preview
        _excluded = excluded
        self.freeSpace = freeSpace
        self.palette = palette
        // One line per file, until the real height is measured.
        _contentHeight = StateObject(wrappedValue: UIState(CGFloat(preview.files.count) * 22 + 4))
    }

    var body: some View {
        let sort = FileSort(rawValue: sortRaw) ?? .name
        let files = order.sorted(preview.files, by: sort, ascending: sortAscending)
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
                if preview.files.count > 1 {
                    FileSortMenu(sortRaw: $sortRaw, ascending: $sortAscending, palette: palette)
                }
                Button(L("Tutti")) { excluded = [] }
                    .buttonStyle(SmallButtonStyle())
                Button(L("Nessuno")) { excluded = Set(preview.files.map(\.index)) }
                    .buttonStyle(SmallButtonStyle())
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(files) { file in
                        row(file)
                    }
                }
                .padding(.vertical, 2)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    contentHeight.value = height
                }
            }
            .frame(height: min(contentHeight.value, Self.maxListHeight))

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
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text(verbatim: Fmt.bytes(file.size))
                    .font(Typography.microRoundedText)
                    .foregroundStyle(palette.tertiary)
            }
        }
        .toggleStyle(.checkbox)
        .frame(minHeight: 18)
    }
}

/// Sort order of a file list, shared by the inspector and the add window.
/// Picking the active criterion again reverses it, like the torrent list.
struct FileSortMenu: View {
    @Binding var sortRaw: String
    @Binding var ascending: Bool
    let palette: Palette
    /// Off where the toolbar is too narrow for the criterion's name.
    var showsLabel = true

    var body: some View {
        let sort = FileSort(rawValue: sortRaw) ?? .name
        Menu {
            ForEach(FileSort.allCases) { option in
                Button {
                    if sort == option {
                        ascending.toggle()
                    } else {
                        sortRaw = option.rawValue
                        ascending = option.defaultAscending
                    }
                } label: {
                    Label(option.label, systemImage: sort == option ? "checkmark" : option.icon)
                }
            }
        } label: {
            HStack(spacing: 4) {
                // The borderless menu draws one image only: without the name it has to
                // say "sort", with it the direction.
                Image(systemName: showsLabel ? (ascending ? "arrow.up" : "arrow.down") : "arrow.up.arrow.down")
                if showsLabel {
                    Text(sort.label)
                }
            }
            .smallCapsule(palette)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L("Ordina file"))
        .accessibilityLabel(Text(L("Ordina file")))
        .accessibilityValue(Text(sort.label))
    }
}

/// Remembers the last order: the detail is replaced at every poll, and a torrent
/// with thousands of files must not be sorted again each time.
@MainActor
final class FileOrderCache: ObservableObject {
    private struct Key: Equatable {
        let paths: [String]
        let sizes: [Int64]
        let sort: FileSort
        let ascending: Bool
    }

    private var key: Key?
    private var positions: [Int] = []

    /// The current `files`, so progress and priority are never stale.
    func sorted<File: SortableFile>(_ files: [File], by sort: FileSort, ascending: Bool) -> [File] {
        let next = Key(paths: files.map(\.path), sizes: files.map(\.size), sort: sort, ascending: ascending)
        if next != key {
            key = next
            positions = FileListOrder.positions(of: files, sort: sort, ascending: ascending)
        }
        return positions.map { files[$0] }
    }
}
