import SwiftUI

/// Speed and seed limits of one torrent, or of a multi-selection.
/// The engine persists the value and reapplies it after a session restart,
/// because libtorrent does not keep per-torrent limits in the resume data.
struct TorrentLimitsSheet: View {
    let engine: TorrentEngine
    let torrents: [Torrent]
    let onClose: () -> Void

    @Environment(\.colorScheme) private var scheme
    @StateObject private var downloadKB: UIState<Int>
    @StateObject private var uploadKB: UIState<Int>
    @StateObject private var ratioChoice: UIState<LimitChoice>
    @StateObject private var ratioValue: UIState<Double>
    @StateObject private var hoursChoice: UIState<LimitChoice>
    @StateObject private var hoursValue: UIState<Int>

    /// What a seed limit of one torrent says about the general setting.
    enum LimitChoice: CaseIterable {
        case general
        case unlimited
        case custom

        var label: String {
            switch self {
            case .general: return L("Predefinito")
            case .unlimited: return L("Nessun limite")
            case .custom: return L("Valore")
            }
        }

        init<Value: Numeric>(_ stored: Value?) {
            guard let stored else {
                self = .general
                return
            }
            self = stored == 0 ? .unlimited : .custom
        }

        func stored<Value: Numeric>(_ custom: Value) -> Value? {
            switch self {
            case .general: return nil
            case .unlimited: return 0
            case .custom: return custom
            }
        }
    }

    init(engine: TorrentEngine, torrents: [Torrent], onClose: @escaping () -> Void) {
        self.engine = engine
        self.torrents = torrents
        self.onClose = onClose
        // Seed from the first torrent so a multi-selection with different caps
        // starts from a real value instead of an empty field. Zero means
        // unlimited and is shown as such.
        let reference = torrents.first
        _downloadKB = StateObject(
            wrappedValue: UIState(Self.kilobytes(fromBytes: reference?.downloadLimitBytes ?? -1))
        )
        _uploadKB = StateObject(
            wrappedValue: UIState(Self.kilobytes(fromBytes: reference?.uploadLimitBytes ?? -1))
        )
        let saved = reference.flatMap { Preferences.torrentLimits()[$0.id] }
        _ratioChoice = StateObject(wrappedValue: UIState(LimitChoice(saved?.ratio)))
        _ratioValue = StateObject(wrappedValue: UIState(saved?.ratio.flatMap { $0 > 0 ? $0 : nil } ?? 2))
        _hoursChoice = StateObject(wrappedValue: UIState(LimitChoice(saved?.seedHours)))
        _hoursValue = StateObject(wrappedValue: UIState(saved?.seedHours.flatMap { $0 > 0 ? $0 : nil } ?? 24))
    }

    private static func kilobytes(fromBytes bytes: Int) -> Int {
        guard bytes > 0 else { return 0 }
        return max(bytes / 1024, 1)
    }

    private var maxKB: Int { Preferences.maximumLimitKB }

    private var speedsAreValid: Bool {
        (0...maxKB).contains(downloadKB.value) && (0...maxKB).contains(uploadKB.value)
    }

    private var seedLimitsAreValid: Bool {
        (ratioChoice.value != .custom
            || (ratioValue.value > 0 && Preferences.isValidSeedRatio(ratioValue.value)))
            && (hoursChoice.value != .custom
                || (hoursValue.value > 0 && Preferences.isValidSeedHours(hoursValue.value)))
    }

    private var isValid: Bool { speedsAreValid && seedLimitsAreValid }

    private var subtitle: String {
        if torrents.count == 1 {
            return torrents.first?.name ?? ""
        }
        return LF("%ld torrent selezionati", torrents.count)
    }

    var body: some View {
        let palette = Palette(scheme: scheme)

        VStack(spacing: 0) {
            ModalHeader(
                icon: "speedometer",
                title: "Limiti",
                subtitle: subtitle,
                iconSize: 38,
                onClose: onClose
            )

            VStack(spacing: 4) {
                limitRow(
                    icon: "arrow.down",
                    title: "Limite download",
                    value: $downloadKB.value,
                    palette: palette
                )
                Hairline(palette: palette)
                limitRow(
                    icon: "arrow.up",
                    title: "Limite upload",
                    value: $uploadKB.value,
                    palette: palette
                )

                Hairline(palette: palette)
                seedRow(
                    icon: "arrow.left.arrow.right", title: "Ferma seed al rapporto",
                    choice: $ratioChoice.value, palette: palette
                ) {
                    TextField("", value: $ratioValue.value, format: .number.grouping(.never))
                }
                Hairline(palette: palette)
                seedRow(
                    icon: "clock", title: "Ferma seed dopo (ore)",
                    choice: $hoursChoice.value, palette: palette
                ) {
                    TextField("", value: $hoursValue.value, format: .number.grouping(.never))
                }

                if !speedsAreValid {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(Typography.captionText)
                        Text(LF("Inserisci un valore tra 0 e %ld.", maxKB))
                            .font(Typography.smallText)
                    }
                    .foregroundStyle(palette.coralText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                }
                if !seedLimitsAreValid {
                    Text(
                        LF(
                            "Il rapporto va da 0 a 100 e le ore da 1 a %ld.",
                            Preferences.maximumSeedHours)
                    )
                    .font(Typography.smallText)
                    .foregroundStyle(palette.coralText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 16)

            ModalFooterBar(palette: palette) {
                Button(L("Rimuovi limiti")) {
                    apply(nil)
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(torrents.isEmpty)
            } trailing: {
                Button(L("Annulla")) {
                    onClose()
                }
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)

                Button(L("Applica")) {
                    let limit = Preferences.TorrentLimit(
                        downloadKB: downloadKB.value,
                        uploadKB: uploadKB.value,
                        ratio: ratioChoice.value.stored(ratioValue.value),
                        seedHours: hoursChoice.value.stored(hoursValue.value)
                    )
                    apply(limit)
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid || torrents.isEmpty)
            }
        }
        .frame(width: 460)
        .background(palette.panel)
    }

    private func limitRow(
        icon: String,
        title: String,
        value: Binding<Int>,
        palette: Palette
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(Typography.bodyMediumText)
                .foregroundStyle(palette.secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 1) {
                Text(L(title))
                    .font(Typography.bodyLargeMediumText)
                    .foregroundStyle(palette.text)
                Text(L("0 significa illimitato"))
                    .font(Typography.microText)
                    .foregroundStyle(palette.tertiary)
            }
            .layoutPriority(1)

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                TextField("", value: value, format: .number.grouping(.never))
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .font(Typography.smallRoundedMediumText)
                    .monospacedDigit()
                    .foregroundStyle(palette.text)
                    .frame(minWidth: 72, maxWidth: 96)
                    .accessibilityLabel(Text(L(title)))

                Text(verbatim: "KB/s")
                    .font(Typography.microMediumText)
                    .foregroundStyle(palette.tertiary)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(minHeight: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(palette.input)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(
                        speedsAreValid ? palette.stroke : Theme.coral.opacity(0.65),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
            )
        }
        .padding(.vertical, 8)
    }

    private func seedRow<Field: View>(
        icon: String,
        title: String,
        choice: Binding<LimitChoice>,
        palette: Palette,
        @ViewBuilder field: () -> Field
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(Typography.bodyMediumText)
                .foregroundStyle(palette.secondary)
                .frame(width: 18)

            Text(L(title))
                .font(Typography.bodyLargeMediumText)
                .foregroundStyle(palette.text)

            Spacer(minLength: 8)

            if choice.wrappedValue == .custom {
                field()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 72)
                    .accessibilityLabel(Text(L(title)))
            }

            Picker(L(title), selection: choice) {
                ForEach(LimitChoice.allCases, id: \.self) { option in
                    Text(option.label).tag(option)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
        .padding(.vertical, 8)
    }

    private func apply(_ limit: Preferences.TorrentLimit?) {
        for torrent in torrents {
            engine.setTorrentLimits(limit, torrentID: torrent.id)
        }
        onClose()
    }
}
