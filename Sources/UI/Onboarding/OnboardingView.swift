import AppKit
import ApplicationServices
import SwiftUI
import UserNotifications

/// Window controller for first-run value-moment onboarding.
@MainActor
public final class OnboardingWindowController: NSObject, NSWindowDelegate {
    public static let shared = OnboardingWindowController()

    private var window: NSWindow?
    private var hostingController: NSHostingController<OnboardingView>?
    private weak var coordinator: GrasslookCoordinator?
    private var isActivationEntered = false

    internal override init() {
        super.init()
    }

    public func show(coordinator: GrasslookCoordinator) {
        if let existing = window, self.coordinator === coordinator {
            enterActivationIfNeeded()
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let panel = makeOnboardingWindow(coordinator: coordinator)
        enterActivationIfNeeded()
        panel.makeKeyAndOrderFront(nil)
    }

    internal func makeOnboardingWindow(coordinator: GrasslookCoordinator) -> NSWindow {
        close()

        self.coordinator = coordinator
        let view = OnboardingView(coordinator: coordinator) { [weak self] in
            self?.close()
        }
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = [.preferredContentSize]
        self.hostingController = controller

        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Welcome to Grasslook"
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.contentViewController = controller
        controller.view.layoutSubtreeIfNeeded()
        panel.setContentSize(controller.view.fittingSize)
        panel.center()
        self.window = panel
        return panel
    }

    public func close() {
        window?.close()
    }

    public func windowWillClose(_ notification: Notification) {
        window = nil
        hostingController = nil
        coordinator = nil
        if isActivationEntered {
            isActivationEntered = false
            AppActivationPolicy.leave()
        }
    }

    private func enterActivationIfNeeded() {
        if !isActivationEntered {
            AppActivationPolicy.enter()
            isActivationEntered = true
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

/// Value-moment-first onboarding view with contextual permission priming and bedtime curfew opt-in.
public struct OnboardingView: View {
    private enum Step {
        case welcome
        case setup
    }

    @ObservedObject private var coordinator: GrasslookCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: Step = .welcome
    @State private var previewSecondsRemaining: Int?
    @State private var previewTask: Task<Void, Never>?

    private let onComplete: () -> Void

    public init(coordinator: GrasslookCoordinator, onComplete: @escaping () -> Void) {
        self.coordinator = coordinator
        self.onComplete = onComplete
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: ForestTheme.Spacing.l) {
            header
            if step == .welcome {
                welcomeStep
            } else {
                setupStep
            }
        }
        .padding(ForestTheme.Spacing.xl)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onDisappear {
            previewTask?.cancel()
            previewTask = nil
        }
    }

    private var header: some View {
        HStack(spacing: ForestTheme.Spacing.m) {
            Image(systemName: "leaf.fill")
                .font(.largeTitle)
                .foregroundStyle(ForestTheme.sage)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: ForestTheme.Spacing.xs) {
                Text("Grasslook")
                    .font(.title2.weight(.semibold))
                Text("Rest your eyes on schedule and pause distracting loops.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: ForestTheme.Spacing.l) {
            VStack(alignment: .leading, spacing: ForestTheme.Spacing.m) {
                if let remaining = previewSecondsRemaining {
                    HStack(spacing: ForestTheme.Spacing.m) {
                        Image(systemName: "eye.fill")
                            .font(.title2)
                            .foregroundStyle(ForestTheme.sage)
                            .scaleEffect(reduceMotion ? 1.0 : (remaining % 2 == 0 ? 1.08 : 0.96))
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.9), value: remaining)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: ForestTheme.Spacing.xs) {
                            Text("Look 20 feet away · \(remaining)s")
                                .font(.headline.monospacedDigit())
                                .contentTransition(.numericText())
                            Text("Relax your shoulders and blink slowly.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("Every 20 minutes, Grasslook gently dims your screens for 20 seconds so your eyes can refocus.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(ForestTheme.Spacing.l)
            .grasslookFloatingGlass(cornerRadius: ForestTheme.Radius.m)
            .accessibilityElement(children: .contain)

            HStack(spacing: ForestTheme.Spacing.m) {
                Button(previewSecondsRemaining == nil ? "Try 10s eye rest" : "Restart 10s preview") {
                    startEyeRestPreview()
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Set up my schedule") {
                    previewTask?.cancel()
                    step = .setup
                }
                .grasslookPrimaryButtonStyle()
            }
        }
    }

    private var setupStep: some View {
        VStack(alignment: .leading, spacing: ForestTheme.Spacing.l) {
            permissionsCard
            curfewCard
            HStack {
                Button("Back") {
                    step = .welcome
                }
                .buttonStyle(.borderless)
                Spacer()
                Button("Start Using Grasslook") {
                    coordinator.completeOnboarding()
                    onComplete()
                }
                .grasslookPrimaryButtonStyle()
            }
        }
    }

    private var permissionsCard: some View {
        let health = coordinator.statusStore.status.health
        return VStack(alignment: .leading, spacing: ForestTheme.Spacing.s) {
            Text("Helpful Permissions")
                .font(.headline)
            Text("Notifications warn 30s before a break. Accessibility lets Grasslook pause distracting tabs during focus or curfew.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)

            HStack(spacing: ForestTheme.Spacing.s) {
                Button(health.notificationsAuthorized ? "Notifications Ready" : "Enable Notifications") {
                    requestNotifications()
                }
                .buttonStyle(.bordered)
                .disabled(health.notificationsAuthorized)

                Button(health.accessibilityTrusted ? "Accessibility Ready" : "Grant Accessibility") {
                    let options = ["AXTrustedCheckOptionPrompt" as CFString: true] as CFDictionary
                    _ = AXIsProcessTrustedWithOptions(options)
                }
                .buttonStyle(.bordered)
                .disabled(health.accessibilityTrusted)
            }

            HStack(spacing: ForestTheme.Spacing.s) {
                Button("Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.borderless)
                .font(.caption)

                Button("Re-check") {
                    Task { @MainActor in
                        await coordinator.permissionHealth.refreshNow(forceDiscovery: true)
                        coordinator.refreshStatus()
                    }
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(ForestTheme.Spacing.m)
        .grasslookFloatingGlass(cornerRadius: ForestTheme.Radius.m)
        .accessibilityElement(children: .contain)
    }

    private var curfewCard: some View {
        let schedule = coordinator.config.focusSchedule
        let startText = String(format: "%02d:%02d", schedule.curfewStart.hour, schedule.curfewStart.minute)
        let endText = String(format: "%02d:%02d", schedule.curfewEnd.hour, schedule.curfewEnd.minute)

        return VStack(alignment: .leading, spacing: ForestTheme.Spacing.s) {
            Toggle("Enable Bedtime Curfew (\(startText) to \(endText))", isOn: coordinator.configBinding(\.focusSchedule.isEnabled))
                .font(.headline)
            Text(
                schedule.strictness == .curfewStrict
                    ? "Strict mode locks break skipping and asks for confirmation before quitting during curfew."
                    : "Gentle mode reminds you to wind down and dims distracting sites after \(startText)."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(ForestTheme.Spacing.m)
        .grasslookFloatingGlass(cornerRadius: ForestTheme.Radius.m)
        .accessibilityElement(children: .contain)
    }

    private func startEyeRestPreview() {
        previewTask?.cancel()
        previewSecondsRemaining = 10
        previewTask = Task { @MainActor in
            for tick in stride(from: 9, through: 0, by: -1) {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                previewSecondsRemaining = tick == 0 ? nil : tick
            }
        }
    }

    private func requestNotifications() {
        guard Bundle.main.bundleURL.pathExtension == "app", Bundle.main.bundleIdentifier != nil else { return }
        Task { @MainActor in
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            await coordinator.permissionHealth.refreshNow()
            coordinator.refreshStatus()
        }
    }
}
