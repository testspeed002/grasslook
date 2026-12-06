// Emergency break-glass section for strict curfew friction overlays.

import SwiftUI

/// Renders the curfew emergency break-glass disclosure, wait timer, and intention note form.
public struct BreakGlassSection: View {
    @Bindable public var session: OverlaySession
    public let canUseBreakGlass: Bool
    public let minNoteLength: Int
    public let usesDuskStyling: Bool
    public let onBreakGlass: ((String) -> Bool)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var trimmedNote: String {
        session.breakGlassNote.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSubmit: Bool {
        session.breakGlassSecondsRemaining <= 0 && trimmedNote.count >= minNoteLength
    }

    private var secondaryTextColor: Color {
        usesDuskStyling ? ForestTheme.adaptiveDuskText : ForestTheme.adaptiveAccentText
    }

    /// Creates a break-glass section bound to an active `OverlaySession`.
    public init(
        session: OverlaySession,
        canUseBreakGlass: Bool,
        minNoteLength: Int = 4,
        usesDuskStyling: Bool = false,
        onBreakGlass: ((String) -> Bool)?
    ) {
        self.session = session
        self.canUseBreakGlass = canUseBreakGlass
        self.minNoteLength = minNoteLength
        self.usesDuskStyling = usesDuskStyling
        self.onBreakGlass = onBreakGlass
    }

    public var body: some View {
        Group {
            if canUseBreakGlass {
                if session.isBreakGlassExpanded {
                    expandedForm
                } else {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            session.startBreakGlassCountdown()
                        }
                    } label: {
                        HStack(spacing: ForestTheme.Spacing.xs) {
                            Image(systemName: "key.fill")
                                .accessibilityHidden(true)
                            Text("Emergency Break-Glass")
                                .font(.subheadline.weight(.medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, ForestTheme.Spacing.s)
                        .background(ForestTheme.statusWarningFill)
                        .foregroundStyle(ForestTheme.statusWarningText)
                        .clipShape(RoundedRectangle(cornerRadius: ForestTheme.Radius.m, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Emergency break-glass")
                    .accessibilityHint("Opens a short delay and intention note to unlock one curfew pass")
                }
            } else {
                Text("Break-glass passes used for tonight. Access resets when curfew ends.")
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding(.top, ForestTheme.Spacing.xs)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var expandedForm: some View {
        VStack(alignment: .leading, spacing: ForestTheme.Spacing.s) {
            if session.breakGlassSecondsRemaining > 0 {
                HStack(spacing: ForestTheme.Spacing.xs) {
                    Image(systemName: "hourglass")
                        .font(.caption)
                        .accessibilityHidden(true)
                    Text("Break-glass available in \(Int(ceil(session.breakGlassSecondsRemaining)))s")
                        .font(.caption.monospacedDigit())
                        .contentTransition(reduceMotion ? .identity : .numericText())
                }
                .foregroundStyle(ForestTheme.statusWarningText)
                .padding(.horizontal, ForestTheme.Spacing.s)
                .padding(.vertical, ForestTheme.Spacing.xs)
                .background(ForestTheme.statusWarningFill)
                .clipShape(Capsule())
            } else {
                Text("Write a short intention note to unlock one pass:")
                    .font(.caption)
                    .foregroundStyle(secondaryTextColor)
            }

            TextField("Why do you need access right now?", text: $session.breakGlassNote)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Intention note")

            HStack {
                Text("Minimum \(minNoteLength) characters")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Use Break-Glass Pass") {
                    _ = onBreakGlass?(trimmedNote)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(!canSubmit)
            }
        }
        .padding(ForestTheme.Spacing.m)
        .background(Color.primary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: ForestTheme.Radius.m, style: .continuous))
    }
}
