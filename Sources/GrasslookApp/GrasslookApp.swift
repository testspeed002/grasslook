// Main application entry point, onboarding/settings launch, and Strict Curfew quit gating.

import AppKit
import os
import SwiftUI

/// Handles macOS application lifecycle and Strict Curfew break-glass quit confirmation.
@MainActor
public final class GrasslookAppDelegate: NSObject, NSApplicationDelegate {
    internal static var allowStrictCurfewQuitOnce: Bool = false

    private let logger = Logger(subsystem: "com.grasslook.app", category: "AppDelegate")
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
        powerOffObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isSystemPoweringOff = true
            }
        }

        let coordinator = GrasslookCoordinator.shared
        coordinator.start()

        let args = ProcessInfo.processInfo.arguments
        if args.contains("--open-settings") {
            let requestedTab = CLIArguments.value(for: "--settings-tab", in: args)
                .flatMap(SettingsTab.init(cliName:)) ?? .breaks
            Task { @MainActor in
                SettingsWindowController.shared.show(
                    coordinator: coordinator,
                    initialTab: requestedTab
                )
            }
        } else if !coordinator.config.hasCompletedOnboarding,
                  ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            Task { @MainActor in
                OnboardingWindowController.shared.show(coordinator: coordinator)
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

        let coordinator = GrasslookCoordinator.shared
        if coordinator.isStrictCurfewActive,
           ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            if Self.allowStrictCurfewQuitOnce {
                Self.allowStrictCurfewQuitOnce = false
                logger.info("Break-glass quit confirmed during Strict Curfew.")
                return .terminateNow
            }

            let curfewEnd = coordinator.config.focusSchedule.nextCurfewEnd(after: Date()) ?? Date()
            let formatter = DateFormatter()
            formatter.timeStyle = .short
            let endLabel = formatter.string(from: curfewEnd)

            let alert = NSAlert()
            alert.messageText = "Strict Curfew Is Active"
            alert.informativeText = "Curfew ends at \(endLabel). Quitting will pause break and website protections."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Keep Curfew")
            alert.addButton(withTitle: "Quit Anyway")

            NSApp.activate(ignoringOtherApps: true)
            let response = alert.runModal()
            if response == .alertSecondButtonReturn {
                logger.info("Break-glass quit confirmed via NSAlert during Strict Curfew.")
                return .terminateNow
            }
            logger.info("User kept Strict Curfew active on quit prompt.")
            return .terminateCancel
        }

        return .terminateNow
    }

    public func applicationWillTerminate(_ notification: Notification) {
        signInTask?.cancel()
        signInTask = nil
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

    var body: some Scene {
        MenuBarExtra {
            GrasslookMenuView(coordinator: coordinator)
        } label: {
            menuBarLabel
        }
        .menuBarExtraStyle(.window)
    }

    @ViewBuilder
    private var menuBarLabel: some View {
        let status = coordinator.statusStore.status
        if let title = status.menuBarTitle {
            HStack(spacing: ForestTheme.Spacing.xs) {
                Image(systemName: status.menuBarSymbol)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.monospacedDigit())
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Grasslook, \(title)")
        } else {
            Image(systemName: status.menuBarSymbol)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityLabel("Grasslook")
        }
    }
}
