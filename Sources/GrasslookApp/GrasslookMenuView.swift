import AppKit
import SwiftUI

/// Single "Now" menu bar popover reading `coordinator.statusStore.status`.
public struct GrasslookMenuView: View {
    @ObservedObject private var coordinator: GrasslookCoordinator
    @ObservedObject private var launchState = PublikLaunchState.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showQuitCurfewAlert = false

    private let isSignedInOverride: Bool?

    public init(coordinator: GrasslookCoordinator, isSignedInOverride: Bool? = nil) {
        self.coordinator = coordinator
        self.isSignedInOverride = isSignedInOverride
    }

    private var isSignedIn: Bool { isSignedInOverride ?? launchState.isSignedIn }
    private var status: GrasslookStatus { coordinator.statusStore.status }

    public var body: some View {
        Group {
            if isSignedIn { activeBody } else { lockedBody }
        }
        .padding(ForestTheme.Spacing.m)
        .frame(width: 300)
        .onAppear {
            coordinator.setPopoverVisible(true)
            Task { @MainActor in
                await coordinator.permissionHealth.refreshNow()
                coordinator.refreshStatus()
            }
        }
        .onDisappear { coordinator.setPopoverVisible(false) }
        .alert("Strict Curfew Is Active", isPresented: $showQuitCurfewAlert) {
            Button("Keep Curfew", role: .cancel) {}
            Button("Quit Anyway", role: .destructive) {
                GrasslookAppDelegate.allowStrictCurfewQuitOnce = true
                NSApplication.shared.terminate(nil)
            }
        } message: {
            Text("Curfew ends at \(curfewEndLabel). Quitting will pause break and website protections.")
        }
    }

    private var lockedBody: some View {
        VStack(alignment: .leading, spacing: ForestTheme.Spacing.m) {
            Label("Grasslook", systemImage: "leaf.fill")
                .font(.headline)
                .foregroundStyle(ForestTheme.sage)
            Divider()
            Text("Sign in with publik required")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Show Sign-In Window") {
                PublikGateWindowController.shared.focusIfOpen()
                dismiss()
            }
            .grasslookPrimaryButtonStyle()
            .frame(maxWidth: .infinity)
            Divider()
            HStack {
                Spacer()
                Button("Quit", role: .destructive) { NSApplication.shared.terminate(nil) }
                    .buttonStyle(.borderless)
                    .font(.footnote)
            }
        }
    }

    private var activeBody: some View {
        VStack(alignment: .leading, spacing: ForestTheme.Spacing.m) {
            nowCard
            if status.health.needsAttention { healthWarningRow }
            actionsSection
            Divider()
            focusSection
            Divider()
            footerSection
        }
    }

    private var nowCard: some View {
        VStack(alignment: .leading, spacing: ForestTheme.Spacing.s) {
            HStack(spacing: ForestTheme.Spacing.s) {
                modeBadge
                Spacer()
                if let minutes = status.nextBreakMinutes, status.nextBreakType != nil {
                    progressRing(minutes: minutes, progress: status.nextBreakProgress)
                }
            }
            Text(honestHeadline)
                .font(.headline)
                .contentTransition(.numericText())
            if status.nextBreakSeconds != nil, !status.strictBreakWarning {
                HStack(spacing: ForestTheme.Spacing.s) {
                    Button("+5m") { coordinator.postponeNextBreak(by: 300) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityLabel("Postpone next break by 5 minutes")
                    Button("Skip") { coordinator.skipNextBreak() }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var modeBadge: some View {
        let info = badgePresentation
        return HStack(spacing: ForestTheme.Spacing.xs) {
            Image(systemName: status.menuBarSymbol).accessibilityHidden(true)
            Text(info.label).font(.caption.weight(.semibold))
        }
        .padding(.horizontal, ForestTheme.Spacing.s)
        .padding(.vertical, ForestTheme.Spacing.xs)
        .background(info.fill, in: Capsule())
        .foregroundStyle(info.text)
        .accessibilityElement(children: .combine)
    }

    private func progressRing(minutes: Int, progress: Double) -> some View {
        HStack(spacing: ForestTheme.Spacing.xs) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.12), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: min(1, max(0, progress)))
                    .stroke(ringStyle, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
            Text("\(minutes)m")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Next break in \(minutes) minutes")
    }

    private var healthWarningRow: some View {
        HStack(spacing: ForestTheme.Spacing.s) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(ForestTheme.statusWarningText)
                .accessibilityHidden(true)
            Text(healthSummaryText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: ForestTheme.Spacing.xs)
            Button("Fix in Settings") {
                SettingsWindowController.shared.show(coordinator: coordinator, initialTab: .system)
                NSApp.activate(ignoringOtherApps: true)
                dismiss()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(ForestTheme.Spacing.s)
        .background(ForestTheme.statusWarningFill, in: RoundedRectangle(cornerRadius: ForestTheme.Radius.s, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var actionsSection: some View {
        let microSecs = max(1, Int(coordinator.scheduler.microDuration.rounded()))
        return VStack(spacing: ForestTheme.Spacing.s) {
            Button {
                dismiss()
                coordinator.scheduler.triggerBreakNow(type: .micro)
            } label: {
                Label(
                    status.strictBreakWarning ? "Start \(microSecs)s locked break" : "Take eye break (\(microSecs)s)",
                    systemImage: "eye.fill"
                )
                .frame(maxWidth: .infinity)
            }
            .grasslookPrimaryButtonStyle()

            HStack(spacing: ForestTheme.Spacing.s) {
                Button("Long break") {
                    dismiss()
                    coordinator.scheduler.triggerBreakNow(type: .long)
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)

                if case .paused = status.mode {
                    Button("Resume") {
                        coordinator.scheduler.resume()
                        coordinator.refreshStatus()
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                } else {
                    Menu("Pause") {
                        Button("15 minutes") { coordinator.pauseBreaks(for: 900) }
                        Button("1 hour") { coordinator.pauseBreaks(for: 3600) }
                        Button("Until tomorrow") { coordinator.pauseBreaks(for: secondsUntilTomorrow()) }
                        Divider()
                        Button("Indefinitely") { coordinator.pauseBreaks(for: nil) }
                    }
                    .menuStyle(.borderedButton)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var focusSection: some View {
        VStack(alignment: .leading, spacing: ForestTheme.Spacing.s) {
            if case .focus(let endsAt, _) = status.mode {
                HStack {
                    Label("Focus · \(formattedMinutesLeft(until: endsAt)) left", systemImage: "scope")
                        .font(.subheadline.weight(.medium))
                        .contentTransition(.numericText())
                    Spacer()
                    Button("End Focus") { coordinator.endFocusSession() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            } else {
                HStack(spacing: ForestTheme.Spacing.s) {
                    Text("Focus").font(.subheadline.weight(.medium))
                    Spacer()
                    ForEach([25, 45, 60], id: \.self) { mins in
                        Button("\(mins)m") { coordinator.startFocusSession(duration: TimeInterval(mins * 60)) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityLabel("Start \(mins)-minute focus session")
                    }
                }
            }
            if let detail = status.statusDetail {
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var footerSection: some View {
        HStack {
            Button {
                SettingsWindowController.shared.show(coordinator: coordinator)
                NSApp.activate(ignoringOtherApps: true)
                dismiss()
            } label: {
                Label("Settings...", systemImage: "gearshape")
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(",", modifiers: .command)
            Spacer()
            Button(coordinator.isStrictCurfewActive ? "Quit..." : "Quit") {
                if coordinator.isStrictCurfewActive { showQuitCurfewAlert = true } else { NSApplication.shared.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.red)
        }
        .font(.footnote)
    }

    private var honestHeadline: String {
        switch status.mode {
        case .curfew(let endsAt, _): return "Curfew until \(Self.timeFormatter.string(from: endsAt))"
        case .focus(let endsAt, _): return "Focus · \(formattedMinutesLeft(until: endsAt)) left"
        case .windDown(let curfewAt): return "Wind-down · Curfew \(Self.timeFormatter.string(from: curfewAt))"
        case .paused(let reason): return reason.displayTitle
        case .daytime, .inBreak: return status.statusHeadline
        }
    }

    private var badgePresentation: (label: String, fill: Color, text: Color) {
        switch status.mode {
        case .curfew(_, let isStrict):
            return (isStrict ? "Strict Curfew" : "Curfew", ForestTheme.adaptiveDuskButtonFill, ForestTheme.adaptiveDuskText)
        case .windDown:
            return ("Wind-Down", ForestTheme.adaptiveDuskButtonFill, ForestTheme.adaptiveDuskText)
        case .focus:
            return ("Focus", ForestTheme.adaptiveForestButtonFill, ForestTheme.adaptiveAccentText)
        case .paused:
            return ("Paused", ForestTheme.statusWarningFill, ForestTheme.statusWarningText)
        case .inBreak(_, let isStrict):
            return (isStrict ? "Locked Break" : "Break", ForestTheme.adaptiveForestButtonFill, ForestTheme.adaptiveAccentText)
        case .daytime:
            return ("Daytime", ForestTheme.adaptiveForestButtonFill, ForestTheme.adaptiveAccentText)
        }
    }

    private var ringStyle: LinearGradient {
        switch status.mode {
        case .curfew, .windDown: return ForestTheme.duskRingGradient
        default: return ForestTheme.lushGradient
        }
    }

    private var healthSummaryText: String {
        if !status.health.accessibilityTrusted && !status.health.automationBlockedBrowsers.isEmpty {
            return "Accessibility & browser automation need attention."
        }
        if !status.health.accessibilityTrusted {
            return "Accessibility permission needed for tab checks."
        }
        return "Browser automation blocked: \(status.health.automationBlockedBrowsers.joined(separator: ", "))"
    }

    private var curfewEndLabel: String {
        Self.timeFormatter.string(from: coordinator.config.focusSchedule.nextCurfewEnd(after: Date()) ?? Date())
    }

    private func formattedMinutesLeft(until date: Date) -> String {
        "\(max(1, Int(ceil(date.timeIntervalSinceNow / 60.0))))m"
    }

    private func secondsUntilTomorrow() -> TimeInterval {
        let now = Date()
        if let morning = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 6, minute: 0, second: 0), matchingPolicy: .nextTime) {
            return max(3600, morning.timeIntervalSince(now))
        }
        return 8 * 3600
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter
    }()
}
