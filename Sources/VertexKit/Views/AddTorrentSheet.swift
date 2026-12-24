import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum AddTorrentMode: String, CaseIterable, Identifiable {
    case magnet = "magnet"
    case file = "file"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .magnet: return L("Magnet")
        case .file: return L("File")
        }
    }

    var icon: String {
        switch self {
        case .magnet: return "link"
        case .file: return "doc"
        }
    }
}

struct AddTorrentSheet: View {
    let engine: TorrentEngine

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // Per-torrent choices: initialised from the saved defaults, never written back to them.
    @StateObject private var downloadPath = UIState(Preferences.rawDownloadPath)
    @StateObject private var startPaused = UIState(Preferences.startPaused)
    @StateObject private var sequential = UIState(Preferences.sequentialDefault)

    @StateObject private var mode = UIState<AddTorrentMode>(.magnet)
    @StateObject private var magnet = UIState("")
    @StateObject private var fileURL = UIState<URL?>(nil)
    @StateObject private var selectedFileSize = UIState<Int64?>(nil)
    @StateObject private var preview = UIState<TorrentPreview?>(nil)
    @StateObject private var isReadingFile = UIState(false)
    @StateObject private var excludedFiles = UIState<Set<Int>>([])
    @StateObject private var freeSpace = UIState<Int64?>(nil)
    @StateObject private var isSubmitting = UIState(false)
    @StateObject private var errorMessage = UIState<String?>(nil)
    @StateObject private var dropTargeted = UIState(false)

    @FocusState private var magnetFocused: Bool

    let onClose: () -> Void

    init(engine: TorrentEngine, initialMode: AddTorrentMode, onClose: @escaping () -> Void) {
        self.engine = engine
        _mode = StateObject(wrappedValue: UIState(initialMode))
        self.onClose = onClose
    }

    var body: some View {
        let palette = Palette(scheme: scheme)
        VStack(spacing: 0) {
            // Same chrome as the settings and diagnostics overlays: one header,
            // one footer bar, no third layout for the add flow.
            ModalHeader(
                icon: "plus",
                title: "Aggiungi torrent",
                subtitle: "Un link magnet o un file .torrent",
                iconSize: 38,
                onClose: { requestClose() }
            )

            VStack(spacing: 15) {
                modePicker(palette)
                inputContent(palette)
                if mode.value == .file, let preview = preview.value {
                    TorrentFileList(
                        preview: preview, excluded: $excludedFiles.value, freeSpace: freeSpace.value,
                        palette: palette)
                }
                destinationRow(palette)
                toggles(palette)

                if let message = errorMessage.value ?? invalidLineMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(Typography.captionText)
                        Text(message)
                            .font(Typography.smallText)
                            .lineLimit(2)
                    }
                    .foregroundStyle(palette.coralText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 16)

            ModalFooterBar(palette: palette) {
                EmptyView()
            } trailing: {
                Button(L("Annulla")) {
                    requestClose()
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(isSubmitting.value)
                .keyboardShortcut(.cancelAction)

                Button(addTitle) {
                    add()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canAdd)
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 540)
        .background(AmbientBackground(ignoresSafeArea: false))
        // The RootView presentation binding cannot know a submission is in
        // flight; without this, a system dismissal (Esc) would bypass
        // requestClose() and strand the outcome in a dismissed sheet.
        .interactiveDismissDisabled(isSubmitting.value)
        .overlay {
            if dropTargeted.value {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Theme.mint.opacity(0.06))
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            Theme.mint.opacity(0.55),
                            style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])
                        )
                    VStack(spacing: 8) {
                        Image(systemName: "arrow.down.doc.fill")
                            .font(Typography.iconLarge)
                            .foregroundStyle(palette.mintText)
                        Text(L("Rilascia per aggiungere"))
                            .font(Typography.bodyLargeSemiboldText)
                            .foregroundStyle(palette.text)
                    }
                }
                .padding(6)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .onDrop(of: [.fileURL, .text], isTargeted: $dropTargeted.value) { providers in
            handleDrop(providers)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: dropTargeted.value)
        .onChange(of: downloadPath.value) { refreshFreeSpace() }
        .onAppear {
            if mode.value == .magnet {
                DispatchQueue.main.async {
                    magnetFocused = true
                }
            }
        }
    }

    private func modePicker(_ palette: Palette) -> some View {
        SegmentedPicker(
            selection: $mode.value,
            palette: palette,
            height: 28,
            corner: 8,
            horizontalPadding: 3,
            verticalPadding: 3,
            font: Typography.bodyMediumText,
            onSelect: { _ in errorMessage.value = nil }
        ) { option, _ in
            HStack(spacing: 5) {
                Image(systemName: option.icon)
                    .font(Typography.microSemiboldText)
                Text(option.label)
            }
        }
    }

    @ViewBuilder
    private func inputContent(_ palette: Palette) -> some View {
        switch mode.value {
        case .magnet:
            VStack(spacing: 8) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $magnet.value)
                        .focused($magnetFocused)
                        .accessibilityLabel(Text(L("Magnet")))
                        .font(Typography.smallMonoText)
                        .foregroundStyle(palette.text)
                        .scrollContentBackground(.hidden)
                        .padding(.leading, 8)
                        .padding(.vertical, 8)
                        .padding(.trailing, 26)
                        .frame(minHeight: 88)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(palette.input)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(
                                    magnet.value.isEmpty ? palette.stroke : Theme.mint.opacity(0.3),
                                    lineWidth: 1
                                )
                                .allowsHitTesting(false)
                        )

                    if magnet.value.isEmpty {
                        Text(verbatim: "magnet:?xt=urn:btih:…")
                            .font(Typography.smallMonoText)
                            .foregroundStyle(palette.tertiary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 12)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }

                    if !magnet.value.isEmpty {
                        Button {
                            magnet.value = ""
                            errorMessage.value = nil
                            magnetFocused = true
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(Typography.bodyLargeRegularText)
                                .foregroundStyle(palette.tertiary)
                                .frame(width: 18, height: 18)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(L("Svuota il campo"))
                        .accessibilityLabel(Text(L("Svuota il campo")))
                        .padding(9)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        if let clipboard = NSPasteboard.general.string(forType: .string) {
                            magnet.value = clipboard.trimmingCharacters(in: .whitespacesAndNewlines)
                            errorMessage.value = nil
                        }
                    } label: {
                        Label(L("Incolla"), systemImage: "doc.on.clipboard")
                            .font(Typography.microMediumText)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .frame(minHeight: 22)
                            .background(Capsule().fill(palette.input))
                            .overlay(Capsule().stroke(palette.stroke, lineWidth: 1).allowsHitTesting(false))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.secondary)

                    Text(L("Oppure trascina qui un file .torrent"))
                        .font(Typography.microText)
                        .foregroundStyle(palette.tertiary)

                    Spacer()
                }
            }
            .frame(minHeight: 118, alignment: .top)

        case .file:
            fileDropZone(palette)
                .frame(minHeight: 118)
        }
    }

    private func fileDropZone(_ palette: Palette) -> some View {
        VStack(spacing: 8) {
            if let fileURL = fileURL.value {
                Image(systemName: "doc.fill")
                    .font(Typography.iconDoc)
                    .foregroundStyle(palette.mintText)

                Text(fileURL.lastPathComponent)
                    .font(Typography.bodyLargeSemiboldText)
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 24)

                HStack(spacing: 10) {
                    Button(L("Cambia file…")) {
                        chooseFile()
                    }
                    .buttonStyle(SmallButtonStyle())

                    if let size = selectedFileSize.value {
                        Text(Fmt.bytes(size))
                            .font(Typography.microRoundedText)
                            .foregroundStyle(palette.tertiary)
                    }
                }
            } else {
                Image(systemName: dropTargeted.value ? "arrow.down.doc.fill" : "arrow.down.doc")
                    .font(Typography.iconSmall)
                    .foregroundStyle(dropTargeted.value ? palette.mintText : palette.secondary)

                Text(L("Trascina qui un file .torrent"))
                    .font(Typography.bodyLargeMediumText)
                    .foregroundStyle(palette.secondary)

                Button(L("Scegli file…")) {
                    chooseFile()
                }
                .buttonStyle(SmallButtonStyle())
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(dropTargeted.value ? Theme.mint.opacity(0.07) : palette.input)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    dropTargeted.value ? Theme.mint.opacity(0.6) : palette.strokeStrong,
                    style: StrokeStyle(lineWidth: 1.2, dash: [6, 4])
                )
                .allowsHitTesting(false)
        )
    }

    private func destinationRow(_ palette: Palette) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "folder")
                .font(Typography.bodyLargeMediumText)
                .foregroundStyle(palette.mintText)

            VStack(alignment: .leading, spacing: 2) {
                SectionLabel(text: "Cartella per questo torrent")
                Text(downloadPath.value)
                    .font(Typography.smallMediumText)
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(downloadPath.value)
            }
            .layoutPriority(1)

            Spacer(minLength: 8)

            Button(L("Cartella…")) {
                chooseDestination()
            }
            .buttonStyle(SmallButtonStyle())
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .vertexCard(palette, radius: 11)
    }

    private func toggles(_ palette: Palette) -> some View {
        HStack(spacing: 22) {
            Toggle(L("Avvia in pausa"), isOn: $startPaused.value)
            Toggle(L("Download sequenziale"), isOn: $sequential.value)
            Spacer()
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .font(Typography.smallMediumText)
        .foregroundStyle(palette.secondary)
        .tint(Theme.teal)
    }

    /// Names the bad line only next to good ones: while the first link is being
    /// typed there is nothing to complain about.
    private var invalidLineMessage: String? {
        guard mode.value == .magnet else { return nil }
        let parsed = TorrentInput.magnets(in: magnet.value)
        guard !parsed.magnets.isEmpty, let line = parsed.invalid else { return nil }
        return LF("Riga non valida: %@", line)
    }

    private var addTitle: String {
        let count = mode.value == .magnet ? TorrentInput.magnets(in: magnet.value).magnets.count : 0
        return count > 1 ? LF("Aggiungi %ld magnet", count) : L("Aggiungi")
    }

    private var canAdd: Bool {
        guard !isSubmitting.value else { return false }
        switch mode.value {
        case .magnet:
            let parsed = TorrentInput.magnets(in: magnet.value)
            return !parsed.magnets.isEmpty && parsed.invalid == nil
        case .file:
            guard fileURL.value != nil, !isReadingFile.value else { return false }
            guard let preview = preview.value else { return true }
            return excludedFiles.value.count < preview.files.count
        }
    }

    private func add() {
        guard !isSubmitting.value else { return }
        errorMessage.value = nil
        switch mode.value {
        case .magnet:
            isSubmitting.value = true
            engine.addMagnets(
                magnet.value,
                destination: downloadPath.value,
                startPaused: startPaused.value,
                sequential: sequential.value
            ) { failure, failed in
                // Only what was not added stays in the field.
                if !failed.isEmpty { magnet.value = failed.joined(separator: "\n") }
                finishAdd(failure)
            }
        case .file:
            guard let url = fileURL.value else { return }
            isSubmitting.value = true
            guard let preview = preview.value else {
                // Unreadable as a torrent: let the engine say why.
                engine.addTorrentFile(
                    url,
                    destination: downloadPath.value,
                    startPaused: startPaused.value,
                    sequential: sequential.value,
                    completion: finishAdd
                )
                return
            }
            engine.addTorrent(
                preview,
                excluding: excludedFiles.value,
                destination: downloadPath.value,
                startPaused: startPaused.value,
                sequential: sequential.value,
                completion: finishAdd
            )
        }
    }

    /// Cancel is inert while a submission is in flight: the engine
    /// operation cannot be aborted, so closing early would hide its
    /// outcome (a failure would be written into an already-dismissed
    /// sheet). `finishAdd` re-enables closing on failure and closes on
    /// success.
    private func requestClose() {
        guard !isSubmitting.value else { return }
        onClose()
    }

    /// Closes the sheet only when the engine actually accepted the torrent.
    /// The bridge call is asynchronous (it must not block the UI), so closing on
    /// the return value of `add()` would hide a failure such as a duplicate.
    private func finishAdd(_ failure: String?) {
        isSubmitting.value = false
        if let failure {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                errorMessage.value = failure
            }
        } else {
            onClose()
        }
    }

    private func selectFile(_ url: URL) {
        fileURL.value = url
        selectedFileSize.value = nil
        errorMessage.value = nil
        preview.value = nil
        excludedFiles.value = []
        isReadingFile.value = true
        let previewState = preview
        let readingState = isReadingFile
        let pickedState = fileURL
        Task.detached(priority: .userInitiated) {
            let loaded = TorrentPreview.load(url)
            await MainActor.run {
                guard pickedState.value == url else { return }
                previewState.value = loaded
                readingState.value = false
            }
        }
        refreshFreeSpace()
        let targetState = selectedFileSize
        let selectedURL = url
        let fileURLState = fileURL
        Task.detached(priority: .utility) {
            let size = Self.readFileSize(selectedURL)
            await MainActor.run {
                if fileURLState.value == selectedURL {
                    targetState.value = size
                }
            }
        }
    }

    private func refreshFreeSpace() {
        let path = downloadPath.value
        let pathState = downloadPath
        let spaceState = freeSpace
        Task.detached(priority: .utility) {
            let space = availableCapacity(at: Preferences.resolvedDownloadPath(path))
            await MainActor.run {
                if pathState.value == path {
                    spaceState.value = space
                }
            }
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        TorrentDropHandler.handle(providers) { item in
            switch item {
            case .torrent(let url):
                mode.value = .file
                selectFile(url)
            case .magnet(let text):
                magnet.value = text
                mode.value = .magnet
                errorMessage.value = nil
            }
        } onRejected: { _ in
            errorMessage.value = L("Link o file non valido.")
        }
    }

    private func chooseFile() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = OpenPanelFactory.torrent(
            allowMultiple: false,
            prompt: L("Scegli"),
            modal: true
        )
        if panel.runModal() == .OK, let url = panel.url {
            selectFile(url)
        }
    }

    private func chooseDestination() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = OpenPanelFactory.directory(
            startingAt: downloadPath.value,
            modal: true
        )
        if panel.runModal() == .OK, let url = panel.url {
            downloadPath.value = url.path
        }
    }

    nonisolated private static func readFileSize(_ url: URL) -> Int64? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
            let size = values.fileSize
        else { return nil }
        return Int64(size)
    }
}

struct SmallButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let palette = Palette(scheme: scheme)
        configuration.label
            .font(Typography.captionMediumText)
            .foregroundStyle(palette.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .frame(minHeight: 22)
            .background(Capsule().fill(palette.cardHover))
            .overlay(Capsule().stroke(palette.stroke, lineWidth: 1).allowsHitTesting(false))
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
