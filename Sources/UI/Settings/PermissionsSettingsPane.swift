// Preferences pane for Accessibility trust status, System Settings shortcuts, and browser automation state.

import ApplicationServices
import SwiftUI

/// Accessibility and browser automation permission status pane.
struct PermissionsSettingsPane: View {
    let coordinator: GrasslookCoordinator

    @State private var isAccessibilityTrusted: Bool = AXIsProcessTrusted()
    @State private var browserSnapshots: [BrowserPermissionSnapshot] = []
    @State private var permissionRefreshTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 10) {
                GridRow {
                    SettingsFormLabel(text: "Accessibility:")
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: isAccessibilityTrusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(isAccessibilityTrusted ? Color.green : Color.orange)
                                .accessibilityHidden(true)

                            Text(isAccessibilityTrusted ? "Accessibility access granted" : "Accessibility permission required")
                                .fontWeight(.medium)
                        }

                        Text("Required to inspect active tabs across browsers.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                GridRow {
                    SettingsFormLabel(text: "Actions:")
                        .gridCellAnchor(.topTrailing)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            if isAccessibilityTrusted {
                                Button("Prompt Access") {
                                    promptAccessibilityAccess()
                                }
                            } else {
                                Button("Prompt Access") {
                                    promptAccessibilityAccess()
                                }
                                .buttonStyle(.borderedProminent)
                            }

                            Button("Open Accessibility") {
                                openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
                            }

                            Button("Open Automation") {
                                openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
                            }
                        }

                        HStack(spacing: 8) {
                            Button("Re-check") {
                                isAccessibilityTrusted = AXIsProcessTrusted()
                                refreshBrowserStatusesNow(forceDiscovery: true)
                            }

                            Button("Relaunch App") {
                                relaunchApp()
                            }
                        }

                        Text("Enable Grasslook in System Settings > Privacy & Security > Accessibility, then relaunch.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                SettingsSectionSpacer()

                GridRow {
                    SettingsFormLabel(text: "Detected browsers:")
                        .gridCellAnchor(.topTrailing)

                    VStack(alignment: .leading, spacing: 0) {
                        if browserSnapshots.isEmpty {
                            Text("Scanning installed browsers...")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                        } else {
                            ScrollView(.vertical, showsIndicators: true) {
                                VStack(spacing: 0) {
                                    ForEach(browserSnapshots) { snapshot in
                                        browserSnapshotRow(snapshot)
                                    }
                                }
                            }
                            .frame(height: min(CGFloat(browserSnapshots.count) * 44, 176))
                        }
                    }
                    .frame(width: SettingsFormLayout.listBoxWidth, alignment: .leading)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }

            SettingsPaneFootnote(text: "Used only to check active browser tabs.")
        }
        .onAppear {
            isAccessibilityTrusted = AXIsProcessTrusted()
            startPermissionRefresh()
        }
        .onDisappear {
            stopPermissionRefresh()
        }
    }

    private func browserSnapshotRow(_ snapshot: BrowserPermissionSnapshot) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.profile.displayName)
                    .lineLimit(1)

                Text("\(snapshot.profile.engine.displayName), \(snapshot.profile.scriptingDialect.displayName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                Image(systemName: statusSymbol(for: snapshot.automationStatus))
                    .foregroundStyle(statusColor(for: snapshot.automationStatus))
                    .accessibilityHidden(true)

                Text(snapshot.automationStatus.displayName)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(statusColor(for: snapshot.automationStatus))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(statusColor(for: snapshot.automationStatus).opacity(0.14))
            .clipShape(Capsule())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private func startPermissionRefresh() {
        permissionRefreshTask?.cancel()
        permissionRefreshTask = Task { @MainActor in
            while !Task.isCancelled {
                isAccessibilityTrusted = AXIsProcessTrusted()
                let browsers = coordinator.browserDiscovery.discoverInstalledBrowsers(forceRefresh: false)
                let snapshots = await coordinator.permissionChecker.checkStatuses(for: browsers)
                guard !Task.isCancelled else { break }
                browserSnapshots = snapshots
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    private func stopPermissionRefresh() {
        permissionRefreshTask?.cancel()
        permissionRefreshTask = nil
    }

    private func refreshBrowserStatusesNow(forceDiscovery: Bool) {
        Task { @MainActor in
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
