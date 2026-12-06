// Breathing delay and curfew break-glass card for blocked apps and websites.

import SwiftUI

/// Breathing delay card for blocked apps and websites.
public struct BreathingBubbleView: View {
    public let appName: String
    public let domainName: String?
    public let duration: TimeInterval
    public let cooldownDuration: TimeInterval
    public let focusPhase: FocusPhase
    public let isStrictCurfew: Bool
    public let isDuskCueActive: Bool
    public let isFocusLocked: Bool
    public let canUseBreakGlass: Bool
    public let breakGlassWaitSeconds: TimeInterval
    public let breakGlassMinNoteLength: Int
    public let onProceed: () -> Void
    public let onBreakGlass: ((String) -> Bool)?
    public let onCloseApp: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var breathIconSize: CGFloat = 32
    @State private var session: OverlaySession
    @State private var viewOpacity: Double = 0.0

    private var usesDuskStyling: Bool {
        isDuskCueActive || focusPhase == .windDown || focusPhase == .curfew
    }

    private var accentColor: Color {
        usesDuskStyling ? ForestTheme.duskAccent : ForestTheme.sage
    }

    private var secondaryAccentColor: Color {
        usesDuskStyling ? ForestTheme.duskSecondaryAccent : ForestTheme.leaf
    }

    private var secondaryTextColor: Color {
        usesDuskStyling ? ForestTheme.adaptiveDuskText : ForestTheme.adaptiveAccentText
    }

    private var continueButtonFill: Color {
        usesDuskStyling ? ForestTheme.adaptiveDuskButtonFill : ForestTheme.adaptiveForestButtonFill
    }

    private var continueButtonText: Color {
        usesDuskStyling ? ForestTheme.adaptiveDuskButtonText : ForestTheme.adaptiveForestButtonText
    }

    private var primaryActionGradient: LinearGradient {
        usesDuskStyling ? ForestTheme.duskActionGradient : ForestTheme.primaryActionGradient
    }

    private var bubbleFillGradient: RadialGradient {
        usesDuskStyling ? ForestTheme.duskAtmosphericGradient : ForestTheme.atmosphericGradient
    }

    private var targetDisplayTitle: String {
        if let domainName {
            return "Opening \(domainName)"
        }
        return "Opening \(appName)"
    }

    private var closeActionLabel: String {
        domainName != nil ? "Close Tab" : "Close App"
    }

    private var breathSymbol: String {
        if session.isBreathingComplete {
            return "checkmark.circle.fill"
        }
        switch session.breathPhase {
        case "Hold": return "circle.dotted.and.circle"
        case "Exhale": return "lungs.fill"
        default: return "wind"
        }
    }

    private var continueButtonLabel: String {
        let mins = max(1, Int((cooldownDuration / 60).rounded()))
        return session.isBreathingComplete ? "Continue, pause again in \(mins)m" : "Continue"
    }

    /// Creates a breathing delay overlay view.
    public init(
        appName: String,
        domainName: String? = nil,
        duration: TimeInterval = 12.0,
        cooldownDuration: TimeInterval = 900.0,
        focusPhase: FocusPhase = .daytime,
        isStrictCurfew: Bool = false,
        isDuskCueActive: Bool = false,
        isFocusLocked: Bool = false,
        canUseBreakGlass: Bool = false,
        breakGlassWaitSeconds: TimeInterval = 30.0,
        breakGlassMinNoteLength: Int = 4,
        onProceed: @escaping () -> Void,
        onBreakGlass: ((String) -> Bool)? = nil,
        onCloseApp: @escaping () -> Void,
        session: OverlaySession? = nil
    ) {
        self.appName = appName
        self.domainName = domainName
        self.duration = duration
        self.cooldownDuration = cooldownDuration
        self.focusPhase = focusPhase
        self.isStrictCurfew = isStrictCurfew
        self.isDuskCueActive = isDuskCueActive
        self.isFocusLocked = isFocusLocked
        self.canUseBreakGlass = canUseBreakGlass
        self.breakGlassWaitSeconds = breakGlassWaitSeconds
        self.breakGlassMinNoteLength = breakGlassMinNoteLength
        self.onProceed = onProceed
        self.onBreakGlass = onBreakGlass
        self.onCloseApp = onCloseApp
        _session = State(
            initialValue: session ?? OverlaySession(
                duration: duration,
                breakGlassWaitSeconds: breakGlassWaitSeconds
            )
        )
    }

    public var body: some View {
        VStack(spacing: ForestTheme.Spacing.l) {
            if usesDuskStyling {
                HStack(spacing: ForestTheme.Spacing.xs) {
                    Image(systemName: "moon.stars.fill")
                        .font(.caption)
                        .accessibilityHidden(true)
                    Text(focusPhase == .curfew ? "Curfew" : (focusPhase == .windDown ? "Wind-Down" : "Evening Dusk"))
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(secondaryTextColor)
                .padding(.horizontal, ForestTheme.Spacing.m)
                .padding(.vertical, ForestTheme.Spacing.xs)
                .background(ForestTheme.adaptiveDuskButtonFill)
                .clipShape(Capsule())
                .accessibilityElement(children: .combine)
            }

            VStack(spacing: ForestTheme.Spacing.xs) {
                HStack(spacing: ForestTheme.Spacing.s) {
                    Image(systemName: "shield.lefthalf.filled")
                        .foregroundStyle(accentColor)
                        .font(.title2)
                        .accessibilityHidden(true)
                    Text(targetDisplayTitle)
                        .font(.title2.weight(.medium))
                        .foregroundStyle(.primary)
                }
                Text("Take a breath before continuing.")
                    .font(.subheadline)
                    .foregroundStyle(secondaryTextColor)
            }
            .accessibilityElement(children: .combine)

            ZStack {
                Circle()
                    .fill(bubbleFillGradient)
                    .frame(width: 210, height: 210)
                    .scaleEffect(reduceMotion ? 1.0 : session.breathScale)

                Circle()
                    .strokeBorder(
                        session.breathPhase == "Hold" ? accentColor.opacity(0.85) : secondaryAccentColor.opacity(0.55),
                        lineWidth: 3
                    )
                    .frame(width: 158, height: 158)
                    .scaleEffect(reduceMotion ? 1.0 : session.breathScale)

                VStack(spacing: ForestTheme.Spacing.s) {
                    Image(systemName: breathSymbol)
                        .font(.system(size: breathIconSize))
                        .foregroundStyle(
                            session.isBreathingComplete
                                ? accentColor
                                : (session.breathPhase == "Hold" ? secondaryTextColor : .primary)
                        )
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)

                    Text(session.isBreathingComplete ? "Ready" : session.breathPhase)
                        .font(.headline.weight(.semibold))
                        .contentTransition(reduceMotion ? .identity : .numericText())

                    if !session.isBreathingComplete {
                        Text("\(Int(ceil(session.timeRemaining)))s")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(secondaryTextColor)
                            .contentTransition(reduceMotion ? .identity : .numericText())
                    }
                }
            }
            .frame(height: 214)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                session.isBreathingComplete
                    ? "Breathing exercise complete. Ready to continue."
                    : "\(session.breathPhase), \(Int(ceil(session.timeRemaining))) seconds remaining"
            )

            VStack(spacing: ForestTheme.Spacing.m) {
                Text(
                    isStrictCurfew
                        ? "Curfew is active. Rest comes first."
                        : (isFocusLocked ? "This app isn't on your Focus allowlist." : "Do you still want to open this?")
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

                Button(action: onCloseApp) {
                    HStack(spacing: ForestTheme.Spacing.s) {
                        Image(systemName: "leaf.fill")
                            .accessibilityHidden(true)
                        Text(closeActionLabel)
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, ForestTheme.Spacing.m)
                    .background(primaryActionGradient)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: ForestTheme.Radius.m, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(domainName != nil ? "Close tab" : "Close application")
                .accessibilityInputLabels([closeActionLabel, domainName != nil ? "Close tab" : "Close application"])

                if isStrictCurfew {
                    BreakGlassSection(
                        session: session,
                        canUseBreakGlass: canUseBreakGlass,
                        minNoteLength: breakGlassMinNoteLength,
                        usesDuskStyling: usesDuskStyling,
                        onBreakGlass: onBreakGlass
                    )
                } else if isFocusLocked {
                    Text("Focus Session is active. Stay on track.")
                        .font(.callout)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(.top, ForestTheme.Spacing.xs)
                } else {
                    Button(action: onProceed) {
                        HStack(spacing: ForestTheme.Spacing.xs) {
                            Image(systemName: session.isBreathingComplete ? "arrow.forward.circle" : "lock.fill")
                                .contentTransition(.symbolEffect(.replace))
                                .accessibilityHidden(true)
                            Text(continueButtonLabel)
                                .font(.subheadline.weight(session.isBreathingComplete ? .medium : .regular))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, ForestTheme.Spacing.s)
                        .background(session.isBreathingComplete ? continueButtonFill : Color.primary.opacity(0.06))
                        .foregroundStyle(session.isBreathingComplete ? continueButtonText : .secondary)
                        .clipShape(RoundedRectangle(cornerRadius: ForestTheme.Radius.m, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(!session.isBreathingComplete)
                    .opacity(session.isBreathingComplete ? 1.0 : 0.65)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: session.isBreathingComplete)
                    .accessibilityLabel(
                        session.isBreathingComplete
                            ? continueButtonLabel
                            : "Locked until breathing exercise finishes"
                    )
                    .accessibilityInputLabels(["Continue", continueButtonLabel])
                }
            }
            .frame(maxWidth: 360)
            .accessibilityElement(children: .contain)
        }
        .padding(ForestTheme.Spacing.xl)
        .frame(maxWidth: 480)
        .grasslookFloatingGlass(
            cornerRadius: ForestTheme.Radius.l,
            tint: usesDuskStyling ? ForestTheme.duskAccent.opacity(0.14) : nil
        )
        .opacity(viewOpacity)
        .accessibilityElement(children: .contain)
        .onAppear {
            session.start(reduceMotion: reduceMotion)
            if reduceMotion {
                viewOpacity = 1.0
            } else {
                withAnimation(.easeInOut(duration: 0.35)) {
                    viewOpacity = 1.0
                }
            }
        }
        .onDisappear {
            session.cancel()
        }
    }
}
