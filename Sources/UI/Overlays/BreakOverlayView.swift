// Full-screen break overlay view with countdown ring, strict mode, and dusk cue.

import AppKit
import SwiftUI

/// Full-screen break overlay with timer, cadence context, and optional strict curfew notice.
public struct BreakOverlayView: View {
    @ObservedObject public var scheduler: BreakScheduler
    public let type: BreakType
    public let duration: TimeInterval
    public let strictMode: Bool
    public let isDuskCueActive: Bool
    public let onSkip: () -> Void
    public let onPostpone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @ScaledMetric(relativeTo: .largeTitle) private var timerFontSize: CGFloat = 38

    private var secondsRemaining: TimeInterval {
        max(0, scheduler.currentBreakSecondsRemaining)
    }

    private var progress: Double {
        guard duration > 0 else { return 1.0 }
        return max(0.0, min(1.0, 1.0 - (secondsRemaining / duration)))
    }

    private var accentColor: Color {
        isDuskCueActive ? ForestTheme.duskAccent : ForestTheme.sage
    }

    private var secondaryTextColor: Color {
        isDuskCueActive ? ForestTheme.adaptiveDuskText : ForestTheme.adaptiveAccentText
    }

    private var ringGradient: LinearGradient {
        isDuskCueActive ? ForestTheme.duskRingGradient : ForestTheme.lushGradient
    }

    private var postponeBackground: Color {
        isDuskCueActive ? ForestTheme.adaptiveDuskButtonFill : ForestTheme.adaptiveForestButtonFill
    }

    private var postponeForeground: Color {
        isDuskCueActive ? ForestTheme.adaptiveDuskButtonText : ForestTheme.adaptiveForestButtonText
    }

    private var cadenceSubtitle: String {
        switch type {
        case .micro:
            return "Eye break · every \(max(1, Int(scheduler.microInterval / 60)))m"
        case .long:
            return "Movement break · every \(max(1, Int(scheduler.longInterval / 60)))m"
        }
    }

    /// Creates a break overlay view.
    public init(
        scheduler: BreakScheduler,
        type: BreakType,
        duration: TimeInterval,
        strictMode: Bool = false,
        isDuskCueActive: Bool = false,
        onSkip: @escaping () -> Void,
        onPostpone: @escaping () -> Void
    ) {
        self.scheduler = scheduler
        self.type = type
        self.duration = duration
        self.strictMode = strictMode
        self.isDuskCueActive = isDuskCueActive
        self.onSkip = onSkip
        self.onPostpone = onPostpone
    }

    public var body: some View {
        let cardShape = RoundedRectangle(cornerRadius: ForestTheme.Radius.l, style: .continuous)
        let cardFill = (isDuskCueActive ? ForestTheme.surfaceScrimDusk : ForestTheme.surfaceScrim)
            .opacity(reduceTransparency ? 0.96 : 0.62)
        let strokeOpacity: Double = colorSchemeContrast == .increased ? 0.40 : 0.14
        let strokeWidth: CGFloat = colorSchemeContrast == .increased ? 1.5 : 1.0

        ZStack {
            if reduceTransparency {
                (isDuskCueActive ? ForestTheme.surfaceScrimDusk : ForestTheme.surfaceScrim)
                    .ignoresSafeArea()
            } else {
                ZStack {
                    BreakBackdropBlurView()
                    (isDuskCueActive ? ForestTheme.surfaceScrimDusk : ForestTheme.surfaceScrim)
                        .opacity(0.45)
                }
                .ignoresSafeArea()
            }

            VStack(spacing: ForestTheme.Spacing.xl) {
                if isDuskCueActive {
                    HStack(spacing: ForestTheme.Spacing.xs) {
                        Image(systemName: "moon.stars.fill")
                            .font(.caption)
                            .accessibilityHidden(true)
                        Text("Evening Wind-Down")
                            .font(.caption.weight(.medium))
                    }
                    .foregroundStyle(secondaryTextColor)
                    .padding(.horizontal, ForestTheme.Spacing.m)
                    .padding(.vertical, ForestTheme.Spacing.xs)
                    .background(ForestTheme.adaptiveDuskButtonFill)
                    .clipShape(Capsule())
                    .accessibilityElement(children: .combine)
                }

                VStack(spacing: ForestTheme.Spacing.s) {
                    HStack(spacing: ForestTheme.Spacing.s) {
                        Image(systemName: type.sfSymbol)
                            .foregroundStyle(accentColor)
                            .font(.title2)
                            .accessibilityHidden(true)
                        Text(type.title)
                            .font(.title.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    Text(cadenceSubtitle)
                        .font(.subheadline)
                        .foregroundStyle(secondaryTextColor)
                }
                .accessibilityElement(children: .combine)

                ZStack {
                    Circle()
                        .stroke((isDuskCueActive ? accentColor : ForestTheme.forest).opacity(0.22), lineWidth: 8)
                        .frame(width: 180, height: 180)

                    Circle()
                        .trim(from: 0, to: CGFloat(progress))
                        .stroke(ringGradient, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .frame(width: 180, height: 180)
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : .linear(duration: 1.0), value: progress)

                    VStack(spacing: ForestTheme.Spacing.xs) {
                        Text(formattedTime(secondsRemaining))
                            .font(.system(size: timerFontSize, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.primary)
                            .contentTransition(reduceMotion ? .identity : .numericText())

                        Text("remaining")
                            .font(.caption2)
                            .foregroundStyle(secondaryTextColor)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Time remaining: \(formattedTime(secondsRemaining))")

                Text(type.guidance)
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 380)

                if strictMode {
                    HStack(spacing: ForestTheme.Spacing.xs) {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .accessibilityHidden(true)
                        Text("Strict curfew active · skip and postpone unlock after curfew")
                            .font(.caption.weight(.medium))
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(ForestTheme.statusWarningText)
                    .padding(.horizontal, ForestTheme.Spacing.m)
                    .padding(.vertical, ForestTheme.Spacing.s)
                    .background(ForestTheme.statusWarningFill)
                    .clipShape(RoundedRectangle(cornerRadius: ForestTheme.Radius.m, style: .continuous))
                    .accessibilityElement(children: .combine)
                } else {
                    HStack(spacing: ForestTheme.Spacing.m) {
                        Button(action: onSkip) {
                            Text("Skip")
                                .frame(width: 120)
                                .padding(.vertical, ForestTheme.Spacing.s)
                                .background(Color.primary.opacity(0.08))
                                .foregroundStyle(.primary)
                                .clipShape(RoundedRectangle(cornerRadius: ForestTheme.Radius.m, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.escape, modifiers: [])
                        .accessibilityLabel("Skip break")
                        .accessibilityInputLabels(["Skip", "Skip break"])

                        Button(action: onPostpone) {
                            HStack(spacing: ForestTheme.Spacing.xs) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .accessibilityHidden(true)
                                Text("Postpone 5m")
                            }
                            .frame(width: 150)
                            .padding(.vertical, ForestTheme.Spacing.s)
                            .background(postponeBackground)
                            .foregroundStyle(postponeForeground)
                            .clipShape(RoundedRectangle(cornerRadius: ForestTheme.Radius.m, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Postpone break by 5 minutes")
                        .accessibilityInputLabels(["Postpone 5m", "Postpone", "Postpone break"])
                    }
                    .accessibilityElement(children: .contain)
                }
            }
            .padding(ForestTheme.Spacing.xl)
            .background(cardFill, in: cardShape)
            .overlay(cardShape.strokeBorder(Color.white.opacity(strokeOpacity), lineWidth: strokeWidth))
            .shadow(color: Color.black.opacity(0.32), radius: 24, y: 12)
            .frame(maxWidth: 520)
            .accessibilityElement(children: .contain)
        }
        .environment(\.colorScheme, .dark)
    }

    private func formattedTime(_ seconds: TimeInterval) -> String {
        let total = Int(ceil(seconds))
        let minutes = total / 60
        let secs = total % 60
        if minutes > 0 {
            return String(format: "%d:%02d", minutes, secs)
        }
        return "\(secs)s"
    }
}

private struct BreakBackdropBlurView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .hudWindow
        nsView.blendingMode = .behindWindow
        nsView.state = .active
    }
}
