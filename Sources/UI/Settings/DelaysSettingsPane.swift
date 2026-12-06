// Preferences pane for blocked/allowed targets, focus mode, and browser enforcement options.

import SwiftUI

/// App and website interception rules, allowlist mode, and browser behavior settings pane.
struct DelaysSettingsPane: View {
    @ObservedObject var coordinator: GrasslookCoordinator
    @StateObject private var appsProvider = InstalledAppsProvider()

    @State private var newRuleName: String = ""
    @State private var newRulePattern: String = ""
    @State private var newRuleKindIndex: Int = 0
    @State private var selectedInstalledAppId: String = ""

    @State private var newAllowedName: String = ""
    @State private var newAllowedPattern: String = ""
    @State private var newAllowedKindIndex: Int = 0
    @State private var selectedAllowedAppId: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 10) {
                GridRow {
                    SettingsFormLabel(text: "Blocked targets:")
                        .gridCellAnchor(.topTrailing)

                    TargetRuleListBox(
                        rules: coordinator.config.targetRules,
                        emptyMessage: "No blocked targets configured.",
                        deleteHelp: "Delete rule",
                        deleteLabelPrefix: "Delete",
                        onToggle: { id, enabled in toggleRule(in: \.targetRules, id: id, enabled: enabled) },
                        onDelete: { id in deleteRule(from: \.targetRules, id: id) }
                    )
                }

                SettingsSectionSpacer()

                GridRow {
                    SettingsFormLabel(text: "Add target:")
                    TargetRuleInputForm(
                        kindPickerLabel: "Target kind",
                        kindIndex: $newRuleKindIndex,
                        selectedAppId: $selectedInstalledAppId,
                        name: $newRuleName,
                        pattern: $newRulePattern,
                        appsProvider: appsProvider,
                        buttonTitle: "Add",
                        buttonInputLabels: ["Add", "Add target"],
                        onAdd: addBlockedRule
                    )
                }

                SettingsSectionSpacer()

                GridRow {
                    SettingsFormLabel(text: "Focus mode:")
                    VStack(alignment: .leading, spacing: 6) {
                        Picker("Focus mode", selection: coordinator.configBinding(\.blockingMode)) {
                            Text("Blocklist (block listed targets)").tag(BlockingMode.blocklist)
                            Text("Allowed-Only during Focus Session").tag(BlockingMode.allowlistDuringFocus)
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 280, alignment: .leading)

                        Text("During a focus session, apps outside your allowed apps and sites outside your allowed sites are blocked. Essential macOS apps remain exempt.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if coordinator.config.blockingMode == .allowlistDuringFocus {
                    GridRow {
                        SettingsFormLabel(text: "Allowed list:")
                            .gridCellAnchor(.topTrailing)

                        VStack(alignment: .leading, spacing: 6) {
                            TargetRuleListBox(
                                rules: coordinator.config.allowedRules,
                                emptyMessage: "No allowed apps or sites configured.",
                                deleteHelp: "Delete allowed rule",
                                deleteLabelPrefix: "Delete allowed rule",
                                onToggle: { id, enabled in toggleRule(in: \.allowedRules, id: id, enabled: enabled) },
                                onDelete: { id in deleteRule(from: \.allowedRules, id: id) }
                            )

                            if !coordinator.config.allowedRules.contains(where: \.isEnabled) {
                                HStack(spacing: 4) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(.orange)
                                        .accessibilityHidden(true)
                                    Text("Add at least one allowed app or site before Allowed-Only blocking takes effect.")
                                        .font(.caption)
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                    }

                    GridRow {
                        SettingsFormLabel(text: "Add allowed:")
                        TargetRuleInputForm(
                            kindPickerLabel: "Allowed target kind",
                            kindIndex: $newAllowedKindIndex,
                            selectedAppId: $selectedAllowedAppId,
                            name: $newAllowedName,
                            pattern: $newAllowedPattern,
                            appsProvider: appsProvider,
                            buttonTitle: "Allow",
                            buttonInputLabels: ["Allow", "Add allowed"],
                            onAdd: addAllowedRule
                        )
                    }
                }

                SettingsSectionSpacer()

                GridRow {
                    SettingsFormLabel(text: "Blocked tabs:")
                    Picker("Tab action", selection: coordinator.configBinding(\.browserEnforcementAction)) {
                        Text("Redirect to Shield Page").tag(BrowserEnforcementAction.redirectToShield)
                        Text("Close Tab").tag(BrowserEnforcementAction.closeTab)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: SettingsFormLayout.sliderWidth, alignment: .leading)
                }

                GridRow {
                    SettingsFormLabel(text: "Focus lock:")
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(
                            "Prevent continuing to blocked websites",
                            isOn: coordinator.configBinding(\.blockWebsiteContinue)
                        )
                        .toggleStyle(.checkbox)

                        Text("Hides the Continue button on the shield page. Always enforced during curfew.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 18)
                    }
                }

                GridRow {
                    SettingsFormLabel(text: "Non-scriptable:")
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(
                            "Send Cmd+W to close tab in non-scriptable browsers",
                            isOn: coordinator.configBinding(\.sendCmdWToNonScriptableBrowsers)
                        )
                        .toggleStyle(.checkbox)

                        Text("When off, Grasslook hides the browser window instead.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 18)
                    }
                }
            }

            SettingsPaneFootnote(text: "Delays trigger when you open blocked apps or sites.")
        }
    }

    private func toggleRule(in keyPath: WritableKeyPath<GrasslookConfig, [TargetRule]>, id: UUID, enabled: Bool) {
        coordinator.updateConfig { config in
            if let index = config[keyPath: keyPath].firstIndex(where: { $0.id == id }) {
                config[keyPath: keyPath][index].isEnabled = enabled
            }
        }
    }

    private func deleteRule(from keyPath: WritableKeyPath<GrasslookConfig, [TargetRule]>, id: UUID) {
        coordinator.updateConfig { config in
            config[keyPath: keyPath].removeAll { $0.id == id }
        }
    }

    private func addBlockedRule() {
        guard let rule = makeTargetRule(
            name: newRuleName,
            pattern: newRulePattern,
            kindIndex: newRuleKindIndex,
            existingRules: coordinator.config.targetRules
        ) else {
            return
        }
        coordinator.updateConfig { $0.targetRules.append(rule) }
        newRuleName = ""
        newRulePattern = ""
        selectedInstalledAppId = ""
    }

    private func addAllowedRule() {
        guard let rule = makeTargetRule(
            name: newAllowedName,
            pattern: newAllowedPattern,
            kindIndex: newAllowedKindIndex,
            existingRules: coordinator.config.allowedRules
        ) else {
            return
        }
        coordinator.updateConfig { $0.allowedRules.append(rule) }
        newAllowedName = ""
        newAllowedPattern = ""
        selectedAllowedAppId = ""
    }

    private func makeTargetRule(
        name: String,
        pattern: String,
        kindIndex: Int,
        existingRules: [TargetRule]
    ) -> TargetRule? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return nil }

        let kind: TargetRuleKind
        if kindIndex == 0 {
            guard let normalizedDomain = Self.normalizedWebsitePattern(pattern) else { return nil }
            let isDuplicate = existingRules.contains { existing in
                if case .website(let existingPattern) = existing.kind {
                    let normalizedExisting = Self.normalizedWebsitePattern(existingPattern)
                        ?? existingPattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    return normalizedExisting == normalizedDomain
                }
                return false
            }
            guard !isDuplicate else { return nil }
            kind = .website(domainPattern: normalizedDomain)
        } else {
            let trimmedBundleId = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedBundleId.isEmpty else { return nil }
            let loweredBundleId = trimmedBundleId.lowercased()
            let isDuplicate = existingRules.contains { existing in
                if case .application(let existingBundleId) = existing.kind {
                    return existingBundleId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == loweredBundleId
                }
                return false
            }
            guard !isDuplicate else { return nil }
            kind = .application(bundleIdentifier: trimmedBundleId)
        }

        return TargetRule(name: trimmedName, kind: kind, delayDuration: 5.0, cooldownDuration: 900.0)
    }

    /// Normalizes a user-entered domain or pasted URL to a lowercase hostname without scheme, path, port, or trailing dot.
    internal static func normalizedWebsitePattern(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }

        let hasWildcard = trimmed.hasPrefix("*.")
        let candidate = hasWildcard ? String(trimmed.dropFirst(2)) : trimmed
        guard !candidate.isEmpty else { return nil }

        let parsedURL: URL?
        if candidate.contains("://") {
            parsedURL = URL(string: candidate)
        } else {
            parsedURL = URL(string: "https://\(candidate)")
        }

        guard var host = parsedURL?.host?.lowercased(), !host.isEmpty else {
            return nil
        }

        while host.hasPrefix(".") {
            host.removeFirst()
        }
        while host.hasSuffix(".") {
            host.removeLast()
        }

        guard !host.isEmpty,
              host.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            return nil
        }

        return hasWildcard ? "*.\(host)" : host
    }
}
