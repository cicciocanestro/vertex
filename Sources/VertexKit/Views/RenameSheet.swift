import SwiftUI

/// New name for the top folder of a torrent, or for its only file. It closes
/// once the engine accepts the request; a refusal stays on screen.
struct RenameSheet: View {
    let engine: TorrentEngine
    let torrent: Torrent?
    let onClose: () -> Void

    @Environment(\.colorScheme) private var scheme
    @StateObject private var name: UIState<String>
    @StateObject private var failure = UIState<String?>(nil)
    @StateObject private var isSending = UIState(false)
    @StateObject private var isSingleFile = UIState(false)
    @FocusState private var fieldFocused: Bool

    init(engine: TorrentEngine, torrent: Torrent?, onClose: @escaping () -> Void) {
        self.engine = engine
        self.torrent = torrent
        self.onClose = onClose
        _name = StateObject(wrappedValue: UIState(torrent?.name ?? ""))
    }

    private var newName: String {
        name.value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canApply: Bool {
        guard let torrent else { return false }
        return !newName.isEmpty && newName != torrent.name && !isSending.value
    }

    /// A file that loses its extension no longer opens with its application.
    static func changesExtension(from old: String, to new: String) -> Bool {
        (old as NSString).pathExtension.lowercased() != (new as NSString).pathExtension.lowercased()
    }

    var body: some View {
        let palette = Palette(scheme: scheme)

        VStack(spacing: 0) {
            ModalHeader(
                icon: "pencil",
                title: "Rinomina",
                subtitle: torrent?.name ?? "",
                iconSize: 38,
                onClose: onClose
            )

            VStack(alignment: .leading, spacing: 8) {
                TextField("", text: $name.value)
                    .textFieldStyle(.roundedBorder)
                    .font(Typography.bodyMediumText)
                    .focused($fieldFocused)
                    .accessibilityLabel(Text(L("Nuovo nome")))
                    .onSubmit(apply)

                if let message = failure.value {
                    note(message, color: palette.coralText)
                } else if isSingleFile.value, let torrent,
                    Self.changesExtension(from: torrent.name, to: newName)
                {
                    note(L("L'estensione del file cambia."), color: palette.secondary)
                }
                note(L("Il nome cambia anche su disco."), color: palette.tertiary)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 16)

            ModalFooterBar(palette: palette) {
                EmptyView()
            } trailing: {
                Button(L("Annulla")) {
                    onClose()
                }
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)

                Button(L("Rinomina"), action: apply)
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canApply)
            }
        }
        .frame(width: 460)
        .background(palette.panel)
        .onAppear {
            fieldFocused = true
            guard let torrent else { return }
            engine.fetchIsSingleFile(torrentID: torrent.id) { [isSingleFile] value in
                isSingleFile.value = value
            }
        }
    }

    private func note(_ text: String, color: Color) -> some View {
        Text(text)
            .font(Typography.smallText)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func apply() {
        guard canApply, let torrent else { return }
        isSending.value = true
        failure.value = nil
        engine.renameContent(torrent, to: newName) { [isSending, failure] message in
            isSending.value = false
            if let message {
                failure.value = message
            } else {
                onClose()
            }
        }
    }
}
