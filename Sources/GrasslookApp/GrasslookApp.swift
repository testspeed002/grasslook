// Main application entry point, App Nap immunity, and Strict Curfew quit gating.

import AppKit
import os
import SwiftUI

/// Handles macOS application lifecycle, App Nap immunity, and Strict Curfew quit gating.
@MainActor
public final class GrasslookAppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(subsystem: "com.grasslook.app", category: "AppDelegate")
    private var activityToken: NSObjectProtocol?
    private var powerOffObserver: (any NSObjectProtocol)?
    private var signInTask: Task<Void, Never>?
    private var isSystemPoweringOff: Bool = false

    public func applicationDidFinishLaunching(_ notification: Notification) {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return
        }

        signInTask = Task { @MainActor [weak self] in
            _ = await Publik.ensureSignedIn(PublikGateWindowController.shared)
            guard !Task.isCancelled else { return }
            PublikLaunchState.shared.isSignedIn = true
            PublikGateWindowController.shared.dismiss()
            self?.startGrasslookAfterSignIn()
        }
    }

    private func startGrasslookAfterSignIn() {
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
            reason: "Maintain break timers and mindful browsing checks"
        )

        powerOffObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isSystemPoweringOff = true
            }
        }

        GrasslookCoordinator.shared.start()

        let args = ProcessInfo.processInfo.arguments
        if args.contains("--open-settings") {
            let requestedTab = CLIArguments.value(for: "--settings-tab", in: args)
                .flatMap(SettingsTab.init(cliName:)) ?? .breaks
            Task { @MainActor in
                SettingsWindowController.shared.show(
                    coordinator: GrasslookCoordinator.shared,
                    initialTab: requestedTab
                )
            }
        }
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isSystemPoweringOff || !PublikLaunchState.shared.isSignedIn {
            return .terminateNow
        }
        if let quitReason = NSAppleEventManager.shared().currentAppleEvent?
            .attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))?.enumCodeValue {
            let systemQuitReasons: Set<OSType> = [
                OSType(kAELogOut),
                OSType(kAEReallyLogOut),
                OSType(kAEShowRestartDialog),
                OSType(kAEShowShutdownDialog),
                OSType(kAERestart),
                OSType(kAEShutDown)
            ]
            if systemQuitReasons.contains(quitReason) {
                return .terminateNow
            }
        }
        if GrasslookCoordinator.shared.isStrictCurfewActive {
            logger.info("Blocked manual quit while Strict Curfew is active.")
            return .terminateCancel
        }
        return .terminateNow
    }

    public func applicationWillTerminate(_ notification: Notification) {
        signInTask?.cancel()
        signInTask = nil
        if let token = activityToken {
            ProcessInfo.processInfo.endActivity(token)
            activityToken = nil
        }
        if let observer = powerOffObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            powerOffObserver = nil
        }
    }
}

@main
struct GrasslookApp: App {
    @NSApplicationDelegateAdaptor(GrasslookAppDelegate.self) private var appDelegate
    @ObservedObject private var coordinator = GrasslookCoordinator.shared
    @ObservedObject private var scheduler = GrasslookCoordinator.shared.scheduler

    var body: some Scene {
        MenuBarExtra {
            GrasslookMenuContent(coordinator: coordinator)
        } label: {
            menuBarLabel(
                focusSessionRemaining: coordinator.focusMinutesRemaining.map { TimeInterval($0) * 60 }
            )
        }
        .menuBarExtraStyle(.window)
    }

    @ViewBuilder
    private func menuBarLabel(focusSessionRemaining: TimeInterval?) -> some View {
        if let title = Self.menuBarTitle(
            for: scheduler.state,
            showCountdown: coordinator.config.showMenuBarCountdown,
            focusSessionRemaining: focusSessionRemaining
        ) {
            HStack(spacing: 4) {
                Image(systemName: "leaf.fill")
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.monospacedDigit())
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Grasslook, \(title)")
        } else {
            Label("Grasslook", systemImage: "leaf.fill")
                .labelStyle(.iconOnly)
        }
    }

    static func menuBarTitle(
        for state: BreakState,
        showCountdown: Bool,
        focusSessionRemaining: TimeInterval? = nil
    ) -> String? {
        guard showCountdown else { return nil }
        if let focus = focusSessionRemaining, focus > 0 {
            let mins = Int(ceil(focus / 60.0))
            return "Focus \(mins)m"
        }
        switch state {
        case .inBreak:
            return "Break"
        case .paused:
            return "Paused"
        case .countingDown(let remaining, _):
            let mins = Int(ceil(remaining / 60.0))
            return "\(mins)m"
        default:
            return "Active"
        }
    }
}

struct GrasslookMenuContent: View {
    @ObservedObject var coordinator: GrasslookCoordinator
    @ObservedObject var scheduler: BreakScheduler
    @ObservedObject private var launchState = PublikLaunchState.shared
    private let isSignedInOverride: Bool?

    init(coordinator: GrasslookCoordinator, isSignedInOverride: Bool? = nil) {
        self.coordinator = coordinator
        self.scheduler = coordinator.scheduler
        self.isSignedInOverride = isSignedInOverride
    }

    private var isSignedIn: Bool {
        isSignedInOverride ?? launchState.isSignedIn
    }

    var body: some View {
        if !isSignedIn {
            lockedMenuContent
        } else {
            activeMenuContent
        }
    }

    private var lockedMenuContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "leaf.fill")
                    .font(.title3)
                    .foregroundStyle(ForestTheme.sage)
                    .accessibilityHidden(true)
                Text("Grasslook")
                    .font(.headline.weight(.semibold))
                Spacer()
            }

            Divider()

            Text("Sign in with publik required")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Button {
                PublikGateWindowController.shared.focusIfOpen()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "person.crop.circle.badge.checkmark")
                        .frame(width: 18, alignment: .center)
                        .accessibilityHidden(true)
                    Text("Show Sign-In Window")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .background(ForestTheme.adaptiveForestButtonFill)
                .foregroundStyle(ForestTheme.adaptiveForestButtonText)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)

            Divider()

            HStack {
                Spacer()
                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Text("Quit")
                        .foregroundStyle(Color.red)
                }
                .buttonStyle(.plain)
            }
            .font(.footnote)
        }
        .padding(14)
        .frame(width: 290)
    }

    private var activeMenuContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "leaf.fill")
                    .font(.title3)
                    .foregroundStyle(ForestTheme.sage)
                    .accessibilityHidden(true)
                Text("Grasslook")
                    .font(.headline.weight(.semibold))
                Spacer()
                statusBadge
            }

            Divider()

            // Countdown Status Cards
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "eye.fill")
                        .foregroundStyle(ForestTheme.sage)
                        .frame(width: 18, alignment: .center)
                        .accessibilityHidden(true)
                    Text("Next Micro-Break:")
                        .font(.subheadline)
                    Spacer()
                    Text(formattedMinutes(scheduler.secondsUntilNextMicro))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(ForestTheme.adaptiveAccentText)
                }

                HStack(spacing: 8) {
                    Image(systemName: "figure.walk")
                        .foregroundStyle(ForestTheme.foliage)
                        .frame(width: 18, alignment: .center)
                        .accessibilityHidden(true)
                    Text("Next Long Break:")
                        .font(.subheadline)
                    Spacer()
                    Text(formattedMinutes(scheduler.secondsUntilNextLong))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(ForestTheme.adaptiveAccentText)
                }
            }

            Divider()

            // Focus Session
            focusSessionSection

            Divider()

            // Quick Actions
            VStack(spacing: 8) {
                Button {
                    scheduler.triggerBreakNow(type: .micro)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                            .frame(width: 18, alignment: .center)
                            .accessibilityHidden(true)
                        Text("Take Micro-Break Now (\(formattedBreakDuration(scheduler.microDuration)))")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(ForestTheme.adaptiveForestButtonFill)
                    .foregroundStyle(ForestTheme.adaptiveForestButtonText)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)

                Button {
                    scheduler.triggerBreakNow(type: .long)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "figure.walk")
                            .frame(width: 18, alignment: .center)
                            .accessibilityHidden(true)
                        Text("Take Long Break Now (\(formattedBreakDuration(scheduler.longDuration)))")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(ForestTheme.adaptiveLushButtonFill)
                    .foregroundStyle(ForestTheme.adaptiveForestButtonText)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)

                Button {
                    if scheduler.state.isPaused {
                        scheduler.resume()
                    } else {
                        scheduler.pause(for: 3600.0)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: scheduler.state.isPaused ? "play.circle.fill" : "pause.circle.fill")
                            .frame(width: 18, alignment: .center)
                            .accessibilityHidden(true)
                        Text(scheduler.state.isPaused ? "Resume Breaks" : "Pause Breaks (1 Hour)")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(Color.primary.opacity(0.06))
                    .foregroundStyle(.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }

            Divider()

            // Navigation & Quit
            HStack {
                Button {
                    SettingsWindowController.shared.show(coordinator: coordinator)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "gearshape.fill")
                            .accessibilityHidden(true)
                        Text("Settings...")
                    }
                }
                .buttonStyle(.plain)
                .keyboardShortcut(",", modifiers: .command)

                Spacer()

                Button {
                    if !coordinator.isStrictCurfewActive {
                        NSApplication.shared.terminate(nil)
                    }
                } label: {
                    Text(coordinator.isStrictCurfewActive ? "Quit Locked (Curfew)" : "Quit")
                        .foregroundStyle(coordinator.isStrictCurfewActive ? Color.secondary : Color.red)
                }
                .buttonStyle(.plain)
                .disabled(coordinator.isStrictCurfewActive)
            }
            .font(.footnote)
        }
        .padding(14)
        .frame(width: 290)
    }

    private var focusSessionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if coordinator.isFocusSessionActive {
                TimelineView(.periodic(from: .now, by: 15)) { _ in
                    let remaining = coordinator.focusSessionRemaining
                    let mins = Int(ceil(max(1, remaining) / 60.0))
                    HStack(spacing: 8) {
                        Image(systemName: "scope")
                            .foregroundStyle(ForestTheme.sage)
                            .frame(width: 18, alignment: .center)
                            .accessibilityHidden(true)
                        Text("Focus Session · \(mins)m left")
                            .font(.subheadline.weight(.medium).monospacedDigit())
                        Spacer()
                    }
                }

                Button {
                    coordinator.endFocusSession()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "stop.circle.fill")
                            .frame(width: 18, alignment: .center)
                            .accessibilityHidden(true)
                        Text("End Focus Session")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(Color.primary.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "scope")
                        .foregroundStyle(ForestTheme.sage)
                        .frame(width: 18, alignment: .center)
                        .accessibilityHidden(true)
                    Text("Focus Session")
                        .font(.subheadline.weight(.medium))
                }

                HStack(spacing: 8) {
                    focusPresetButton(minutes: 25, duration: 1500)
                    focusPresetButton(minutes: 45, duration: 2700)
                    focusPresetButton(minutes: 60, duration: 3600)
                }
            }
        }
    }

    private func focusPresetButton(minutes: Int, duration: TimeInterval) -> some View {
        Button {
            coordinator.startFocusSession(duration: duration)
        } label: {
            Text("\(minutes)m")
                .font(.subheadline.weight(.medium).monospacedDigit())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(ForestTheme.adaptiveForestButtonFill)
                .foregroundStyle(ForestTheme.adaptiveForestButtonText)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Start \(minutes)-minute focus session")
        .accessibilityInputLabels(["\(minutes)m", "Start \(minutes)-minute focus session"])
    }

    private var statusBadge: some View {
        Text(scheduler.state.isPaused ? "Paused" : "Active")
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(scheduler.state.isPaused ? ForestTheme.adaptivePausedBadgeFill : ForestTheme.adaptiveForestButtonFill)
            .foregroundStyle(scheduler.state.isPaused ? ForestTheme.adaptivePausedBadgeText : ForestTheme.adaptiveAccentText)
            .clipShape(Capsule())
    }

    private func formattedMinutes(_ seconds: TimeInterval) -> String {
        let mins = Int(ceil(seconds / 60.0))
        return "in \(mins)m"
    }

    private func formattedBreakDuration(_ seconds: TimeInterval) -> String {
        let totalSeconds = max(1, Int(seconds.rounded()))
        if totalSeconds < 90 {
            return "\(totalSeconds)s"
        }
        let mins = max(1, Int((Double(totalSeconds) / 60.0).rounded()))
        return "\(mins)m"
    }
}
