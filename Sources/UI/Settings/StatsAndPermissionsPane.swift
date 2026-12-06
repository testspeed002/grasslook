// Grouped preferences pane for local statistics, system permissions, and launch behavior.

import ApplicationServices
import SwiftUI

/// Statistics, Accessibility/Automation permissions, and system lifecycle pane.
struct StatsAndPermissionsPane: View {
    @ObservedObject var coordinator: GrasslookCoordinator
    @ObservedObject var analytics: AnalyticsManager
    @ObservedObject var launchAtLogin: LaunchAtLoginManager

    @State private var isAccessibilityTrusted = AXIsProcessTrusted()
    @State private var browserSnapshots: [BrowserPermissionSnapshot] = []
    @State private var isResetAlertPresented = false

    init(coordinator: GrasslookCoordinator) {
        self.coordinator = coordinator
        self.analytics = coordinator.analytics
        self.launchAtLogin = coordinator.launchAtLogin
    }

    var body: some View {
        Form {
            Section {
                statRow("Breaks taken", value: "\(analytics.breaksTaken)", symbol: "eye")
                statRow("Break compliance", value: formattedRate(analytics.displayBreakComplianceRate), symbol: "checkmark.circle")
                statRow("Distractions avoided", value: "\(analytics.distractionsAvoided)", symbol: "shield")
                statRow("Avoided rate", value: formattedRate(analytics.displayFocusSuccessRate), symbol: "leaf")
                statRow("Eye rest time", value: "\(analytics.breakRestMinutes) min", symbol: "clock")

                Button("Reset Statistics", role: .destructive) {
                    isResetAlertPresented = true
                }
                .help("Clears all local break and distraction counters on this Mac.")
            } header: {
                Text("Statistics")
            } footer: {
                Text("All statistics stay on your Mac. Eye rest time counts completed breaks separately from delay waits.")
            }
            .accessibilityElement(children: .contain)

            Section {
                LabeledContent("Accessibility") {
                    if isAccessibilityTrusted {
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.green)
                    } else {
                        HStack(spacing: ForestTheme.Spacing.s) {
                            Button("Grant Accessibility") {
                                promptAccessibilityAccess()
                            }
                            .buttonStyle(.borderedProminent)

                            Button("Open System Settings") {
                                openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
                            }
                        }
                    }
                }
                .help("Required to inspect active browser tabs and detect distracting URLs.")

                LabeledContent("Browser automation") {
                    HStack(spacing: ForestTheme.Spacing.s) {
                        Button("Open Automation") {
                            openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
                        }
                        Button("Re-check") {
                            refreshPermissions(forceDiscovery: true)
                        }
                    }
                }

                if browserSnapshots.isEmpty {
                    Text("No supported browsers detected.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(browserSnapshots) { snapshot in
                        browserStatusRow(snapshot)
                    }
                }
            } header: {
                Text("Permissions")
            } footer: {
                Text("Used only to inspect active browser tabs locally on your Mac.")
            }
            .accessibilityElement(children: .contain)

            Section {
                Toggle("Launch at Login", isOn: launchAtLoginBinding)
                    .help("Automatically starts Grasslook in the menu bar when you sign in.")

                if launchAtLogin.requiresApproval {
                    Label("Approve Grasslook in System Settings > General > Login Items.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(ForestTheme.statusWarningText)
                }

                if let error = launchAtLogin.lastErrorMessage {
                    Label(error, systemImage: "xmark.octagon.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                LabeledContent("Setup assistant") {
                    Button("Run Setup Again") {
                        coordinator.resetOnboarding()
                        OnboardingWindowController.shared.show(coordinator: coordinator)
                    }
                }
                .help("Re-opens the initial welcome and permission setup flow.")
            } header: {
                Text("System")
            }
        }
        .formStyle(.grouped)
        .onAppear {
            launchAtLogin.refreshStatus()
            refreshPermissions(forceDiscovery: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermissions(forceDiscovery: false)
        }
        .alert("Reset Statistics?", isPresented: $isResetAlertPresented) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                analytics.resetStats()
            }
        } message: {
            Text("This clears all break and distraction counters stored on your Mac and cannot be undone.")
        }
    }

    private func statRow(_ title: String, value: String, symbol: String) -> some View {
        LabeledContent {
            Text(value)
                .fontWeight(.medium)
                .monospacedDigit()
        } label: {
            Label(title, systemImage: symbol)
        }
        .accessibilityElement(children: .combine)
    }

    private func browserStatusRow(_ snapshot: BrowserPermissionSnapshot) -> some View {
        LabeledContent {
            Label(snapshot.automationStatus.displayName, systemImage: statusSymbol(for: snapshot.automationStatus))
                .font(.caption.weight(.medium))
                .foregroundStyle(statusColor(for: snapshot.automationStatus))
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(snapshot.profile.displayName)
                Text("\(snapshot.profile.engine.displayName), \(snapshot.profile.scriptingDialect.displayName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func formattedRate(_ rate: Double?) -> String {
        guard let rate else { return "No data yet" }
        return "\(Int((rate * 100).rounded()))%"
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin.isEnabled },
            set: { launchAtLogin.setEnabled($0) }
        )
    }

    private func refreshPermissions(forceDiscovery: Bool) {
        isAccessibilityTrusted = AXIsProcessTrusted()
        Task { @MainActor in
            await coordinator.permissionHealth.refreshNow(forceDiscovery: forceDiscovery)
            coordinator.refreshStatus()
            let browsers = coordinator.browserDiscovery.discoverInstalledBrowsers(forceRefresh: forceDiscovery)
            browserSnapshots = await coordinator.permissionChecker.checkStatuses(for: browsers)
        }
    }

    private func promptAccessibilityAccess() {
        let options = ["AXTrustedCheckOptionPrompt" as CFString: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private func openSystemSettings(_ urlString: String) {
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }

    private func statusSymbol(for status: BrowserAutomationStatus) -> String {
        switch status {
        case .granted: return "checkmark.circle.fill"
        case .denied: return "xmark.circle.fill"
        case .prompt: return "questionmark.circle"
        case .notApplicable: return "accessibility"
        case .unknown: return "ellipsis.circle"
        }
    }

    private func statusColor(for status: BrowserAutomationStatus) -> Color {
        switch status {
        case .granted: return .green
        case .denied: return .red
        case .prompt: return .orange
        case .notApplicable: return .secondary
        case .unknown: return .yellow
        }
    }
}
