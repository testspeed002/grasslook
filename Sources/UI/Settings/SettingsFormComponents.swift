// Shared layout metrics, form components, rule controls, and relaunch helper for Settings panes.

import AppKit
import SwiftUI

/// Fixed layout metrics shared across all Settings panes.
enum SettingsFormLayout {
    static let labelColumnWidth: CGFloat = 175
    static let sliderWidth: CGFloat = 220
    static let listBoxWidth: CGFloat = 390
}

/// Preference key reporting the laid-out height of the active Settings pane.
struct PaneHeightPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Right-aligned form label for the two-column Settings grid.
struct SettingsFormLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .frame(width: SettingsFormLayout.labelColumnWidth, alignment: .trailing)
    }
}

/// Vertical spacing row separating logical sections inside a Settings `Grid`.
struct SettingsSectionSpacer: View {
    var body: some View {
        GridRow {
            Color.clear
                .frame(height: 8)
                .gridCellColumns(2)
                .gridCellUnsizedAxes([.horizontal, .vertical])
        }
    }
}

/// Centered secondary caption displayed at the bottom of a Settings pane.
struct SettingsPaneFootnote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}

/// Scrollable bordered list box displaying target rules with toggle and delete actions.
struct TargetRuleListBox: View {
    let rules: [TargetRule]
    let emptyMessage: String
    let deleteHelp: String
    let deleteLabelPrefix: String
    let onToggle: (UUID, Bool) -> Void
    let onDelete: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if rules.isEmpty {
                Text(emptyMessage)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 0) {
                        ForEach(rules) { rule in
                            TargetRuleRow(
                                rule: rule,
                                deleteHelp: deleteHelp,
                                deleteAccessibilityLabel: "\(deleteLabelPrefix) \(rule.name)",
                                onToggle: { isEnabled in onToggle(rule.id, isEnabled) },
                                onDelete: { onDelete(rule.id) }
                            )
                        }
                    }
                }
                .frame(height: min(CGFloat(rules.count) * 32, 168))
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

private struct TargetRuleRow: View {
    let rule: TargetRule
    let deleteHelp: String
    let deleteAccessibilityLabel: String
    let onToggle: (Bool) -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Toggle(
                "",
                isOn: Binding(
                    get: { rule.isEnabled },
                    set: { onToggle($0) }
                )
            )
            .toggleStyle(.checkbox)
            .labelsHidden()
            .accessibilityLabel("Enable \(rule.name)")

            Image(systemName: rule.kindSymbol)
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityHidden(true)

            Text(rule.name)
                .lineLimit(1)

            Text(rule.kindDetail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 8)

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(deleteHelp)
            .accessibilityLabel(deleteAccessibilityLabel)
            .accessibilityInputLabels(["Delete \(rule.name)", "Remove \(rule.name)"])
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }
}

/// Input form for adding a website domain or desktop application rule.
struct TargetRuleInputForm: View {
    let kindPickerLabel: String
    @Binding var kindIndex: Int
    @Binding var selectedAppId: String
    @Binding var name: String
    @Binding var pattern: String
    @ObservedObject var appsProvider: InstalledAppsProvider
    let buttonTitle: String
    let buttonInputLabels: [String]
    let onAdd: () -> Void

    private var canSubmit: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(kindPickerLabel, selection: $kindIndex) {
                Text("Website Domain").tag(0)
                Text("Desktop App").tag(1)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: SettingsFormLayout.sliderWidth, alignment: .leading)
            .onChange(of: kindIndex) { _, _ in
                name = ""
                pattern = ""
                selectedAppId = ""
            }

            if kindIndex == 1 {
                HStack(spacing: 8) {
                    Picker("Installed application", selection: $selectedAppId) {
                        Text("Select from /Applications").tag("")
                        ForEach(appsProvider.installedApps) { app in
                            Text(app.name).tag(app.bundleIdentifier)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 240, alignment: .leading)
                    .onChange(of: selectedAppId) { _, newBundleId in
                        if let found = appsProvider.installedApps.first(where: { $0.bundleIdentifier == newBundleId }) {
                            name = found.name
                            pattern = found.bundleIdentifier
                        }
                    }

                    Button("Browse...") {
                        if let picked = InstalledAppsProvider.pickAppViaPanel() {
                            name = picked.name
                            pattern = picked.bundleIdentifier
                            selectedAppId = picked.bundleIdentifier
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                TextField(kindIndex == 0 ? "Name (e.g. YouTube)" : "App Name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 110, maxWidth: 145)
                    .onSubmit {
                        if canSubmit { onAdd() }
                    }

                TextField(kindIndex == 0 ? "Domain (e.g. youtube.com)" : "Bundle ID", text: $pattern)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 130, maxWidth: 175)
                    .onSubmit {
                        if canSubmit { onAdd() }
                    }

                Button(buttonTitle) {
                    onAdd()
                }
                .buttonStyle(.borderedProminent)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityInputLabels(buttonInputLabels)
                .disabled(!canSubmit)
            }
        }
    }
}

/// Relaunches the current app bundle via positional shell argument and terminates this instance.
@MainActor
func relaunchApp() {
    guard !GrasslookCoordinator.shared.isStrictCurfewActive else { return }
    let bundlePath = Bundle.main.bundlePath
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/bin/sh")
    task.arguments = ["-c", "sleep 0.2; /usr/bin/open -n \"$1\"", "_", bundlePath]
    try? task.run()
    NSApp.terminate(nil)
}

extension GrasslookCoordinator {
    /// Returns a SwiftUI `Binding` that reads `config` and persists mutations atomically via `updateConfig`.
    func configBinding<Value>(_ keyPath: WritableKeyPath<GrasslookConfig, Value>) -> Binding<Value> {
        Binding(
            get: { self.config[keyPath: keyPath] },
            set: { newValue in
                self.updateConfig { $0[keyPath: keyPath] = newValue }
            }
        )
    }
}

private extension TargetRule {
    var kindSymbol: String {
        switch kind {
        case .application: return "macwindow"
        case .website: return "globe"
        }
    }

    var kindDetail: String {
        switch kind {
        case .application(let bundle): return bundle
        case .website(let domain): return domain
        }
    }
}
