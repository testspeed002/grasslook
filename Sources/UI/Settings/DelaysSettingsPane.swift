// Grouped preferences pane for focus mode, target rules, bedtime curfew, and website blocking.

import SwiftUI

/// App/website interception rules, allowlist mode, bedtime curfew, and browser behavior pane.
struct DelaysSettingsPane: View {
    @ObservedObject var coordinator: GrasslookCoordinator
    @ObservedObject var appsProvider: InstalledAppsProvider

    @State private var newRuleName = ""
    @State private var newRulePattern = ""
    @State private var newRuleKindIndex = 0

    @State private var newAllowedName = ""
    @State private var newAllowedPattern = ""
    @State private var newAllowedKindIndex = 0

    var body: some View {
        Form {
            Section {
                Picker("Blocking mode", selection: coordinator.configBinding(\.blockingMode)) {
                    Text("Block listed targets").tag(BlockingMode.blocklist)
                    Text("Allowed-only during Focus Session").tag(BlockingMode.allowlistDuringFocus)
                }
                .help("Choose whether Focus Sessions block specific distractions or allow only approved apps and sites.")
            } header: {
                Text("Focus Mode")
            } footer: {
                Text("During an Allowed-only Focus Session, apps and sites outside your allowlist are blocked. Essential macOS apps remain exempt.")
            }

            if coordinator.config.blockingMode == .allowlistDuringFocus {
                Section {
                    TargetRuleListBox(
                        rules: coordinator.config.allowedRules,
                        emptyMessage: "No allowed apps or sites configured.",
                        deleteHelp: "Delete allowed rule",
                        onUpdate: { id, mutate in updateRule(in: \.allowedRules, id: id, mutate: mutate) },
                        onDelete: { id in deleteRule(from: \.allowedRules, id: id) }
                    )

                    if !coordinator.config.allowedRules.contains(where: \.isEnabled) {
                        Label(
                            "Add at least one enabled app or site before Allowed-only blocking takes effect.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(ForestTheme.statusWarningText)
                    }

                    TargetRuleAddControls(
                        kindIndex: $newAllowedKindIndex,
                        name: $newAllowedName,
                        pattern: $newAllowedPattern,
                        appsProvider: appsProvider,
                        buttonTitle: "Allow",
                        onAdd: addAllowedRule
                    )
                } header: {
                    Text("Allowed Apps & Websites")
                }
            }

            Section {
                TargetRuleListBox(
                    rules: coordinator.config.targetRules,
                    emptyMessage: "No blocked targets configured.",
                    deleteHelp: "Delete rule",
                    onUpdate: { id, mutate in updateRule(in: \.targetRules, id: id, mutate: mutate) },
                    onDelete: { id in deleteRule(from: \.targetRules, id: id) }
                )

                TargetRuleAddControls(
                    kindIndex: $newRuleKindIndex,
                    name: $newRuleName,
                    pattern: $newRulePattern,
                    appsProvider: appsProvider,
                    buttonTitle: "Add",
                    onAdd: addBlockedRule
                )
            } header: {
                Text("Blocked Apps & Websites")
            } footer: {
                Text("Delays trigger when you open a listed app or site. Adjust per-rule pause and cooldown durations inline.")
            }

            Section {
                Toggle(
                    "Enable wind-down and bedtime curfew",
                    isOn: coordinator.configBinding(\.focusSchedule.isEnabled)
                )
                .help("Automatically tightens blocking and break enforcement during evening hours.")

                LabeledContent("Curfew hours") {
                    HStack(spacing: ForestTheme.Spacing.s) {
                        DatePicker(
                            "Curfew start",
                            selection: timeBinding(\.focusSchedule.curfewStart),
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                        .datePickerStyle(.stepperField)
                        .accessibilityLabel("Curfew start time")

                        Text("to")
                            .foregroundStyle(.secondary)

                        DatePicker(
                            "Curfew end",
                            selection: timeBinding(\.focusSchedule.curfewEnd),
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                        .datePickerStyle(.stepperField)
                        .accessibilityLabel("Curfew end time")
                    }
                }
                .disabled(!coordinator.config.focusSchedule.isEnabled)

                LabeledContent("Wind-down") {
                    HStack(spacing: ForestTheme.Spacing.s) {
                        Text("\(coordinator.config.focusSchedule.windDownMinutes) min before curfew")
                            .monospacedDigit()

                        Stepper("", value: coordinator.configBinding(\.focusSchedule.windDownMinutes), in: 0...120, step: 5)
                            .labelsHidden()
                            .accessibilityLabel("Wind-down minutes")
                            .accessibilityValue("\(coordinator.config.focusSchedule.windDownMinutes) minutes")
                    }
                }
                .disabled(!coordinator.config.focusSchedule.isEnabled)

                Picker("Strictness", selection: coordinator.configBinding(\.focusSchedule.strictness)) {
                    Text("Gentle").tag(StrictnessLevel.gentle)
                    Text("Strict Curfew").tag(StrictnessLevel.curfewStrict)
                }
                .disabled(!coordinator.config.focusSchedule.isEnabled)
                .help("Strict Curfew locks break skipping, postponing, and continuing to blocked sites until curfew ends.")
            } header: {
                Text("Bedtime Curfew & Wind-Down")
            } footer: {
                Text("Strict Curfew disables break skipping, postponing, and the Continue button on blocked sites during curfew hours.")
            }

            Section {
                Picker("When a blocked site opens", selection: coordinator.configBinding(\.browserEnforcementAction)) {
                    Text("Show pause page").tag(BrowserEnforcementAction.redirectToShield)
                    Text("Close tab").tag(BrowserEnforcementAction.closeTab)
                }
                .help("Choose whether blocked tabs show a pause page or close immediately.")

                Toggle(
                    "Prevent continuing to blocked websites",
                    isOn: coordinator.configBinding(\.blockWebsiteContinue)
                )
                .help("Hides the Continue button on the pause page. Always enforced during strict curfew.")

                Toggle(
                    "Close tab with Cmd+W",
                    isOn: coordinator.configBinding(\.sendCmdWToNonScriptableBrowsers)
                )
                .help("Fallback for browsers without AppleScript support. When off, Grasslook hides the browser window instead.")
            } header: {
                Text("Website Blocking")
            } footer: {
                Text("Fallback for browsers without AppleScript: sends Cmd+W to close the tab, or hides the browser window when off.")
            }
        }
        .formStyle(.grouped)
    }

    private func updateRule(
        in keyPath: WritableKeyPath<GrasslookConfig, [TargetRule]>,
        id: UUID,
        mutate: (inout TargetRule) -> Void
    ) {
        coordinator.updateConfig { config in
            if let index = config[keyPath: keyPath].firstIndex(where: { $0.id == id }) {
                mutate(&config[keyPath: keyPath][index])
            }
        }
    }

    private func deleteRule(from keyPath: WritableKeyPath<GrasslookConfig, [TargetRule]>, id: UUID) {
        coordinator.updateConfig { config in
            config[keyPath: keyPath].removeAll { $0.id == id }
        }
    }

    private func addBlockedRule() -> String? {
        switch makeTargetRule(
            name: newRuleName,
            pattern: newRulePattern,
            kindIndex: newRuleKindIndex,
            existingRules: coordinator.config.targetRules
        ) {
        case .success(let rule):
            coordinator.updateConfig { $0.targetRules.append(rule) }
            newRuleName = ""
            newRulePattern = ""
            return nil
        case .failure(let error):
            return error.message
        }
    }

    private func addAllowedRule() -> String? {
        switch makeTargetRule(
            name: newAllowedName,
            pattern: newAllowedPattern,
            kindIndex: newAllowedKindIndex,
            existingRules: coordinator.config.allowedRules
        ) {
        case .success(let rule):
            coordinator.updateConfig { $0.allowedRules.append(rule) }
            newAllowedName = ""
            newAllowedPattern = ""
            return nil
        case .failure(let error):
            return error.message
        }
    }

    private struct RuleValidationError: Error {
        let message: String
    }

    private func makeTargetRule(
        name: String,
        pattern: String,
        kindIndex: Int,
        existingRules: [TargetRule]
    ) -> Result<TargetRule, RuleValidationError> {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            return .failure(RuleValidationError(message: "Enter a display name for this rule."))
        }

        let kind: TargetRuleKind
        if kindIndex == 0 {
            guard let normalizedDomain = Self.normalizedWebsitePattern(pattern) else {
                return .failure(RuleValidationError(message: "Enter a valid website domain (e.g. youtube.com)."))
            }
            let isDuplicate = existingRules.contains { existing in
                if case .website(let existingPattern) = existing.kind {
                    let normalizedExisting = Self.normalizedWebsitePattern(existingPattern)
                        ?? existingPattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    return normalizedExisting == normalizedDomain
                }
                return false
            }
            guard !isDuplicate else {
                return .failure(RuleValidationError(message: "\(normalizedDomain) is already in this list."))
            }
            kind = .website(domainPattern: normalizedDomain)
        } else {
            let trimmedBundleId = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedBundleId.isEmpty else {
                return .failure(RuleValidationError(message: "Choose an app or enter a bundle identifier."))
            }
            let loweredBundleId = trimmedBundleId.lowercased()
            let isDuplicate = existingRules.contains { existing in
                if case .application(let existingBundleId) = existing.kind {
                    return existingBundleId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == loweredBundleId
                }
                return false
            }
            guard !isDuplicate else {
                return .failure(RuleValidationError(message: "\(trimmedBundleId) is already in this list."))
            }
            kind = .application(bundleIdentifier: trimmedBundleId)
        }

        return .success(TargetRule(name: trimmedName, kind: kind, delayDuration: 5.0, cooldownDuration: 900.0))
    }

    /// Normalizes a user-entered domain or pasted URL to a lowercase hostname without scheme, path, port, or trailing dot.
    public static func normalizedWebsitePattern(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }

        let hasWildcard = trimmed.hasPrefix("*.")
        let candidate = hasWildcard ? String(trimmed.dropFirst(2)) : trimmed
        guard !candidate.isEmpty else { return nil }

        let parsedURL = candidate.contains("://")
            ? URL(string: candidate)
            : URL(string: "https://\(candidate)")

        guard var host = parsedURL?.host?.lowercased(), !host.isEmpty else {
            return nil
        }

        while host.hasPrefix(".") { host.removeFirst() }
        while host.hasSuffix(".") { host.removeLast() }

        guard !host.isEmpty,
              host.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            return nil
        }

        return hasWildcard ? "*.\(host)" : host
    }

    private func timeBinding(_ keyPath: WritableKeyPath<GrasslookConfig, TimeOfDay>) -> Binding<Date> {
        Binding(
            get: { date(from: coordinator.config[keyPath: keyPath]) },
            set: { newDate in
                coordinator.updateConfig { $0[keyPath: keyPath] = timeOfDay(from: newDate) }
            }
        )
    }

    private func date(from time: TimeOfDay) -> Date {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: Date())
        components.hour = time.hour
        components.minute = time.minute
        return calendar.date(from: components) ?? Date()
    }

    private func timeOfDay(from date: Date) -> TimeOfDay {
        let calendar = Calendar.current
        return TimeOfDay(
            hour: calendar.component(.hour, from: date),
            minute: calendar.component(.minute, from: date)
        )
    }
}
