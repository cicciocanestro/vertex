import SwiftUI

// Files tab: file list, priorities and per-file presentation helpers.
extension InspectorView {
    @ViewBuilder
    func filesContent(_ palette: Palette) -> some View {
        if !torrent.hasMetadata && !(currentDetail?.metadata ?? false) {
            waiting(palette, text: "In attesa dei metadati…")
        } else if let detail = currentDetail {
            if !detail.metadata {
                waiting(palette, text: "In attesa dei metadati…")
            } else if !detail.files.isEmpty {
                let files = fileOrder.sorted(
                    detail.files, by: FileSort(rawValue: fileSortRaw) ?? .name, ascending: fileSortAscending)
                VStack(alignment: .leading, spacing: 6) {
                    if files.count > 1 {
                        filesToolbar(files: files, palette: palette)
                    }

                    LazyVStack(spacing: 0) {
                        ForEach(files) { file in
                            fileRow(file, palette)
                            if file.id != files.last?.id {
                                Hairline(palette: palette)
                                    .padding(.leading, 22)
                            }
                        }
                    }
                }
            } else {
                waiting(palette, text: "Nessun file disponibile")
            }
        } else {
            loadingDetail(palette)
        }
    }

    func filesToolbar(files: [TorrentFile], palette: Palette) -> some View {
        let wantedCount = files.filter(\.isWanted).count
        let allWanted = wantedCount == files.count
        let noneWanted = wantedCount == 0

        // At the narrowest inspector the sort menu drops its label.
        return ViewThatFits(in: .horizontal) {
            filesToolbarRow(
                files: files, wantedCount: wantedCount, allWanted: allWanted, noneWanted: noneWanted,
                showsSortLabel: true, palette: palette)
            filesToolbarRow(
                files: files, wantedCount: wantedCount, allWanted: allWanted, noneWanted: noneWanted,
                showsSortLabel: false, palette: palette)
        }
        .padding(.bottom, 2)
    }

    private func filesToolbarRow(
        files: [TorrentFile], wantedCount: Int, allWanted: Bool, noneWanted: Bool, showsSortLabel: Bool,
        palette: Palette
    ) -> some View {
        HStack(spacing: 6) {
            Text(
                wantedCount == 1
                    ? LF("%ld di %ld selezionato", wantedCount, files.count)
                    : LF("%ld di %ld selezionati", wantedCount, files.count)
            )
            .font(Typography.captionText)
            .foregroundStyle(palette.tertiary)
            .lineLimit(1)

            Spacer()

            FileSortMenu(
                sortRaw: $fileSortRaw, ascending: $fileSortAscending, palette: palette, showsLabel: showsSortLabel)

            Button(L("Tutti")) {
                engine.setAllFilePriorities(wanted: true, torrentID: torrent.id)
            }
            .buttonStyle(SmallButtonStyle())
            .disabled(allWanted)

            Button(L("Nessuno")) {
                engine.setAllFilePriorities(wanted: false, torrentID: torrent.id)
            }
            .buttonStyle(SmallButtonStyle())
            .disabled(noneWanted)
        }
    }

    func fileRow(_ file: TorrentFile, _ palette: Palette) -> some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(FilePriority.allCases, id: \.rawValue) { level in
                    Button {
                        engine.setFilePriority(file, priority: level, torrentID: torrent.id)
                    } label: {
                        if level == file.priorityLevel {
                            Label(priorityLabel(level), systemImage: "checkmark")
                        } else {
                            Text(priorityLabel(level))
                        }
                    }
                }
            } label: {
                Image(systemName: priorityIcon(file.priorityLevel))
                    .font(Typography.bodyLargeRegularText)
                    .foregroundStyle(priorityColor(file.priorityLevel, palette))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L("Priorità del file"))
            .accessibilityLabel(Text(L("Priorità del file")))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: fileTypeIcon(file.path))
                        .font(Typography.badgeText)
                        .foregroundStyle(palette.tertiary)

                    Text(fileName(file.path))
                        .font(Typography.smallMediumText)
                        .foregroundStyle(file.isWanted ? palette.text : palette.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(file.path)
                }

                // Nested files are only distinguishable by their folder: the
                // row used to show the last path component alone.
                let folder = fileFolder(file.path)
                if !folder.isEmpty {
                    Text(folder)
                        .font(Typography.captionTinyMonoText)
                        .foregroundStyle(palette.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                if file.progress > 0 && file.progress < 1 {
                    HStack(spacing: 6) {
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.primary.opacity(0.06))
                                Capsule()
                                    .fill(Theme.mint.opacity(0.65))
                                    .frame(width: geometry.size.width * file.progress)
                            }
                        }
                        .frame(height: 2.5)

                        Text(Fmt.percent(file.progress))
                            .font(Typography.microRoundedText)
                            .monospacedDigit()
                            .foregroundStyle(palette.tertiary)
                    }
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 6)

            Text(Fmt.bytes(file.size))
                .font(Typography.microRoundedText)
                .monospacedDigit()
                .foregroundStyle(palette.tertiary)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, 6)
    }

    func priorityLabel(_ level: FilePriority) -> String {
        FilePriorityPresentation.label(level)
    }

    func priorityIcon(_ level: FilePriority) -> String {
        FilePriorityPresentation.symbolName(level)
    }

    func priorityColor(_ level: FilePriority, _ palette: Palette) -> Color {
        switch level {
        case .skip: return palette.tertiary
        case .normal: return palette.mintText
        case .high: return palette.violetText
        }
    }

    func fileName(_ path: String) -> String {
        (path as NSString).lastPathComponent
    }

    func fileFolder(_ path: String) -> String {
        (path as NSString).deletingLastPathComponent
    }

    func fileTypeIcon(_ path: String) -> String {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "mkv", "mp4", "avi", "mov", "wmv", "m4v":
            return "film"
        case "mp3", "flac", "aac", "wav", "m4a", "ac3", "ogg":
            return "waveform"
        case "srt", "sub", "vtt", "txt", "nfo":
            return "doc.text"
        case "zip", "tar", "gz", "rar", "7z", "iso", "dmg":
            return "doc.zipper"
        case "jpg", "jpeg", "png", "webp", "gif":
            return "photo"
        default:
            return "doc"
        }
    }
}
