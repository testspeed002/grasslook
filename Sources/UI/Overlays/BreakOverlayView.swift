// Full-screen break overlay view with countdown ring, strict mode, and dusk cue.

import SwiftUI

/// Full-screen break overlay with timer and guidance.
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
    @ScaledMetric(relativeTo: .largeTitle) private var timerFontSize: CGFloat = 38
    @State private var viewOpacity: Double = 0.0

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
        ZStack {
            VisualEffectBackgroundView(material: .fullScreenUI, blendingMode: .behindWindow)
                .ignoresSafeArea()

            if isDuskCueActive {
                ForestTheme.duskScrim
                    .opacity(reduceTransparency ? 0.45 : 0.28)
                    .ignoresSafeArea()
            }

            VStack(spacing: 32) {
                if isDuskCueActive {
                    TimelineView(.periodic(from: .now, by: 15)) { context in
                        HStack(spacing: 6) {
                            Image(systemName: "moon.stars.fill")
                                .font(.caption)
                                .accessibilityHidden(true)
                            Text(context.date, style: .time)
                                .font(.caption.monospacedDigit())
                        }
                        .foregroundStyle(secondaryTextColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(ForestTheme.adaptiveDuskButtonFill)
                        .clipShape(Capsule())
                    }
                }

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: type.sfSymbol)
                            .foregroundStyle(accentColor)
                            .font(.title2)
                            .accessibilityHidden(true)
                        Text(type.title)
                            .font(.title.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    Text(type == .micro ? "20-20-20 Rule" : "Break")
                        .font(.subheadline)
                        .foregroundStyle(secondaryTextColor)
                }

                ZStack {
                    Circle()
                        .stroke((isDuskCueActive ? accentColor : ForestTheme.forest).opacity(0.2), lineWidth: 8)
                        .frame(width: 180, height: 180)

                    Circle()
                        .trim(from: 0, to: CGFloat(progress))
                        .stroke(
                            ringGradient,
                            style: StrokeStyle(lineWidth: 8, lineCap: .round)
                        )
                        .frame(width: 180, height: 180)
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : .linear(duration: 1.0), value: progress)

                    VStack(spacing: 4) {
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

                if !strictMode {
                    HStack(spacing: 16) {
                        Button(action: onSkip) {
                            Text("Skip")
                                .frame(width: 120)
                                .padding(.vertical, 10)
                                .background(Color.primary.opacity(0.08))
                                .foregroundStyle(.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.escape, modifiers: [])
                        .accessibilityLabel("Skip break")
                        .accessibilityInputLabels(["Skip", "Skip break"])

                        Button(action: onPostpone) {
                            HStack(spacing: 6) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .accessibilityHidden(true)
                                Text("Postpone 5m")
                            }
                            .frame(width: 150)
                            .padding(.vertical, 10)
                            .background(postponeBackground)
                            .foregroundStyle(postponeForeground)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Postpone break by 5 minutes")
                        .accessibilityInputLabels(["Postpone 5m", "Postpone", "Postpone break"])
                    }
                }
            }
            .padding(40)
            .background {
                if reduceTransparency {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .shadow(color: .black.opacity(0.25), radius: 40, y: 20)
                } else {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(.regularMaterial)
                        .shadow(color: .black.opacity(0.25), radius: 40, y: 20)
                }
            }
            .frame(maxWidth: 520)
        }
        .opacity(viewOpacity)
        .onAppear {
            if reduceMotion {
                viewOpacity = 1.0
            } else {
                withAnimation(.easeInOut(duration: 0.6)) {
                    viewOpacity = 1.0
                }
            }
        }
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
