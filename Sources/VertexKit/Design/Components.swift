import SwiftUI

struct ProgressRing: View {
    let progress: Double
    let phase: TorrentPhase
    var size: CGFloat = 46

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var spin = UIState(false)

    private var lineWidth: CGFloat { max(3, size * 0.085) }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(scheme == .dark ? 0.09 : 0.07), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: max(0.012, min(progress, 1)))
                .stroke(
                    ringGradient,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: progress)

            icon
        }
        .frame(width: size, height: size)
        .onChange(of: phase) { _, newPhase in
            if newPhase != .checking && spin.value {
                spin.value = false
            }
        }
    }

    private var ringGradient: LinearGradient {
        switch phase {
        case .downloading:
            return LinearGradient(colors: [Theme.mint, Theme.blue], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .metadata:
            return LinearGradient(
                colors: [Theme.amber, Theme.coral], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .checking:
            return LinearGradient(
                colors: [Theme.blue, Theme.violet], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .seeding:
            return LinearGradient(
                colors: [Theme.violet, Theme.mint], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .completed, .completedPaused:
            return LinearGradient(
                colors: [Theme.green, Theme.mint], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .paused:
            return LinearGradient(
                colors: [Color.primary.opacity(0.28), Color.primary.opacity(0.16)], startPoint: .topLeading,
                endPoint: .bottomTrailing)
        case .queued:
            return LinearGradient(
                colors: [Color.primary.opacity(0.22), Color.primary.opacity(0.12)], startPoint: .topLeading,
                endPoint: .bottomTrailing)
        }
    }

    private var iconColor: Color {
        let palette = Palette(scheme: scheme)
        switch phase {
        case .paused, .completedPaused: return Color.primary.opacity(0.45)
        case .metadata: return palette.amberText
        case .checking: return palette.blueText
        case .seeding: return palette.violetText
        case .completed: return palette.greenText
        case .downloading: return Color.primary.opacity(0.82)
        case .queued: return Color.primary.opacity(0.55)
        }
    }

    @ViewBuilder
    private var icon: some View {
        switch phase {
        case .paused, .queued, .completedPaused:
            // Paused / queued / completed in pause show the respective pause or clock icon.
            Image(systemName: phase == .queued ? "clock" : "pause.fill")
                .font(Typography.proportional(size: size * 0.25, weight: .bold))
                .foregroundStyle(iconColor)
        case .seeding:
            Image(systemName: "arrow.up")
                .font(Typography.proportional(size: size * 0.27, weight: .bold))
                .foregroundStyle(iconColor)
        case .completed:
            Image(systemName: "checkmark")
                .font(Typography.proportional(size: size * 0.27, weight: .bold))
                .foregroundStyle(iconColor)
        case .metadata:
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(Typography.proportional(size: size * 0.24, weight: .semibold))
                .foregroundStyle(iconColor)
        case .checking:
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(Typography.proportional(size: size * 0.25, weight: .semibold))
                .foregroundStyle(iconColor)
                .rotationEffect(.degrees(reduceMotion ? 0 : (spin.value ? 360 : 0)))
                .animation(
                    reduceMotion ? nil : .linear(duration: 1.8).repeatForever(autoreverses: false),
                    value: spin.value
                )
                .onAppear {
                    if !reduceMotion { spin.value = true }
                }
                .onDisappear {
                    spin.value = false
                }
        case .downloading:
            Text(Fmt.percent(progress))
                .font(Typography.proportional(size: size * 0.215, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(iconColor)
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Typography.bodyLargeSemiboldText)
            .foregroundStyle(Color(hex: 0x071016).opacity(isEnabled ? 0.92 : 0.45))
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(minHeight: 34)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.accentGradient)
                    .opacity(isEnabled ? 1 : 0.45)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.white.opacity(0.25), lineWidth: 0.8)
                    .allowsHitTesting(false)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: Theme.violet.opacity(configuration.isPressed ? 0.08 : 0.26), radius: 12, x: 0, y: 5)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.14), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let palette = Palette(scheme: scheme)
        configuration.label
            .font(Typography.bodyLargeMediumText)
            .foregroundStyle(palette.text.opacity(configuration.isPressed ? 0.6 : 0.84))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 34)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(palette.input)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(palette.stroke, lineWidth: 1)
                    .allowsHitTesting(false)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.14), value: configuration.isPressed)
    }
}

struct IconButton: View {
    let icon: String
    var help: String = ""
    var tint: Color?
    var size: CGFloat = 27
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @StateObject private var hover = UIState(false)

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(Typography.proportional(size: size * 0.4, weight: .semibold))
                .foregroundStyle(tint ?? Color.primary.opacity(hover.value ? 0.88 : 0.5))
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(hover.value ? Color.primary.opacity(scheme == .dark ? 0.09 : 0.06) : .clear)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover.value = $0 }
        .help(help.isEmpty ? "" : L(help))
        .accessibilityLabel(Text(help.isEmpty ? icon : L(help)))
    }
}

struct FilterChip: View {
    let title: String
    let count: Int
    let selected: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @StateObject private var hover = UIState(false)

    var body: some View {
        let palette = Palette(scheme: scheme)
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                // Always render the badge, including zero: a chip that grows or
                // shrinks whenever a torrent changes category makes the whole
                // filter bar jitter, and a missing number is ambiguous.
                Text(verbatim: "\(count)")
                    .font(Typography.microRoundedSemiboldText)
                    .monospacedDigit()
                    .foregroundStyle(
                        count == 0
                            ? palette.tertiary
                            : (selected ? palette.text : palette.secondary)
                    )
                    .frame(minWidth: 18)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule()
                            .fill(
                                selected
                                    ? Theme.mint.opacity(0.2)
                                    : Color.primary.opacity(count > 0 ? 0.07 : 0.035))
                    )
            }
            .font(Typography.chipLabelText(selected: selected))
            .foregroundStyle(selected ? palette.text : palette.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .frame(minHeight: 27)
            .background(
                Capsule()
                    .fill(
                        selected
                            ? Theme.mint.opacity(scheme == .dark ? 0.13 : 0.18)
                            : (hover.value ? palette.input : (scheme == .dark ? .clear : palette.card.opacity(0.6))))
            )
            .overlay(
                Capsule()
                    .stroke(
                        selected
                            ? Theme.mint.opacity(0.38)
                            : (hover.value ? palette.stroke : (scheme == .dark ? .clear : palette.stroke.opacity(0.5))),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover.value = $0 }
        // VoiceOver otherwise reads "Tutti, 12, button" without saying which
        // filter is active, which is the main navigation mode of the app.
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Thin progress track drawn under a torrent row. The ring already carries the
/// percentage, but on a list of downloads a horizontal bar is what makes the
/// progress comparable at a glance. Decorative: the accessible value stays on
/// the row, so it is hidden from VoiceOver.
struct ProgressTrack: View {
    let progress: Double
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.07))
                Capsule()
                    .fill(color.opacity(0.75))
                    .frame(width: geometry.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: 2.5)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            // A series of zeros would draw a flat line that reads like a
            // separator: render nothing until there is actual traffic.
            let peak = values.max() ?? 0
            guard peak > 0 else { return }
            var path = Path()

            for (index, value) in values.enumerated() {
                let x = size.width * CGFloat(index) / CGFloat(values.count - 1)
                let normalized = CGFloat(max(0, value) / peak)
                let y = size.height - 1 - normalized * (size.height - 3)
                if index == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }

            var area = path
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()

            context.fill(
                area,
                with: .linearGradient(
                    Gradient(colors: [color.opacity(0.24), color.opacity(0.01)]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            context.stroke(
                path,
                with: .color(color.opacity(0.85)),
                style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round)
            )
        }
        .allowsHitTesting(false)
    }
}

struct PulsingDot: View {
    let color: Color
    var active = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var pulse = UIState(false)

    private var shouldAnimate: Bool { active && !reduceMotion }

    var body: some View {
        ZStack {
            if shouldAnimate {
                Circle()
                    .fill(color.opacity(0.3))
                    .frame(width: 10, height: 10)
                    .scaleEffect(pulse.value ? 1.7 : 0.6)
                    .opacity(pulse.value ? 0 : 1)
            }

            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
        }
        .frame(width: 12, height: 12)
        .onAppear {
            updateAnimation()
        }
        .onChange(of: shouldAnimate) { _, _ in
            updateAnimation()
        }
    }

    private func updateAnimation() {
        if shouldAnimate {
            pulse.value = false
            withAnimation(.easeOut(duration: 1.9).repeatForever(autoreverses: false)) {
                pulse.value = true
            }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                pulse.value = false
            }
        }
    }
}

struct ToastView: View {
    let toast: ToastMessage
    let onDismiss: () -> Void
    let onAction: (ToastMessage.Action) -> Void

    @Environment(\.colorScheme) private var scheme

    private var accent: Color {
        switch toast.kind {
        case .success: return Theme.green
        case .error: return Theme.coral
        case .info: return Theme.blue
        }
    }

    private var icon: String {
        switch toast.kind {
        case .success: return "checkmark"
        case .error: return "exclamationmark"
        case .info: return "info"
        }
    }

    private func iconTint(_ palette: Palette) -> Color {
        switch toast.kind {
        case .success: return palette.greenText
        case .error: return palette.coralText
        case .info: return palette.blueText
        }
    }

    var body: some View {
        let palette = Palette(scheme: scheme)
        HStack(spacing: 11) {
            ZStack {
                Circle().fill(accent.opacity(0.16)).frame(width: 28, height: 28)
                Image(systemName: icon)
                    .font(Typography.bodySemiboldText)
                    .foregroundStyle(iconTint(palette))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(toast.text)
                    .font(Typography.bodyLargeSemiboldText)
                    .foregroundStyle(palette.text)
                if let detail = toast.detail, !detail.isEmpty {
                    Text(detail)
                        .font(Typography.bodyText)
                        .foregroundStyle(palette.secondary)
                        // A truncated file name was the least useful outcome of
                        // an error toast: two lines, then ellipsis.
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 10)

            if let action = toast.action, let title = toast.actionTitle {
                Button(title) {
                    onAction(action)
                }
                .buttonStyle(SmallButtonStyle())
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(Typography.iconInline)
                    .foregroundStyle(palette.tertiary)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.primary.opacity(0.05)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L("Chiudi"))
            .accessibilityLabel(Text(L("Chiudi")))
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .frame(maxWidth: toast.action == nil ? 400 : 460)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .leading) {
            // The icon alone is a small target for the eye; a 3 pt accent bar
            // makes the toast's kind readable at the edge of vision.
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(accent)
                .frame(width: 3)
                .padding(.vertical, 10)
                .padding(.leading, 3)
                .allowsHitTesting(false)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.strokeStrong, lineWidth: 1)
                .allowsHitTesting(false)
        )
        .shadow(color: palette.shadow, radius: 20, x: 0, y: 8)
    }
}

struct SectionLabel: View {
    let text: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(L(text).uppercased())
            .font(Typography.microSemiboldText)
            .tracking(0.9)
            .foregroundStyle(Palette(scheme: scheme).tertiary)
    }
}

struct SpeedText: View {
    let value: Int64
    let upload: Bool
    var compact = false

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Palette(scheme: scheme)
        let color = value > 0 ? (upload ? palette.violetText : palette.mintText) : palette.tertiary
        HStack(spacing: 3) {
            Image(systemName: upload ? "arrow.up" : "arrow.down")
                .font(Typography.speedIcon(compact: compact))
            Text(Fmt.rate(value))
                .font(Typography.speedValue(compact: compact))
                .monospacedDigit()
                .lineLimit(1)
        }
        .foregroundStyle(color)
    }
}

/// State of a torrent, in the list rows and in the inspector.
struct PhasePill: View {
    let torrent: Torrent
    let networkBlocked: Bool
    let palette: Palette

    var body: some View {
        let held = torrent.phase.isHeld(networkBlocked: networkBlocked)
        let color = held ? palette.coralText : palette.phaseText(torrent.phase)

        Group {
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
                Text(torrent.phase.statusLabel(networkBlocked: networkBlocked))
                    .foregroundStyle(color)
            }
        }
        .font(Typography.microRoundedSemiboldText)
        .padding(.horizontal, 5)
        .padding(.vertical, 1.5)
        // A 12% tint of the muted paused grey disappeared on the light card:
        // paused rows use the neutral input fill instead.
        .background(Capsule().fill(torrent.phase == .paused ? palette.input : color.opacity(0.12)))
    }
}

extension View {
    /// The small capsule of the toolbar buttons and menus.
    func smallCapsule(_ palette: Palette) -> some View {
        font(Typography.captionMediumText)
            .foregroundStyle(palette.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .frame(minHeight: 22)
            .background(Capsule().fill(palette.cardHover))
            .overlay(Capsule().stroke(palette.stroke, lineWidth: 1).allowsHitTesting(false))
            .contentShape(Capsule())
    }
}
