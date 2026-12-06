// Reusable target rule list with per-rule timing pickers, lazy app picker, and inline validation.

import SwiftUI

/// Scrollable list of target rules with enable toggle, delay/cooldown pickers, and delete action.
struct TargetRuleListBox: View {
    let rules: [TargetRule]
    let emptyMessage: String
    let deleteHelp: String
    let onUpdate: (UUID, (inout TargetRule) -> Void) -> Void
    let onDelete: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if rules.isEmpty {
                Text(emptyMessage)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(ForestTheme.Spacing.m)
            } else {
                ForEach(rules) { rule in
                    TargetRuleRow(
                        rule: rule,
                        deleteHelp: deleteHelp,
                        onUpdate: { mutate in onUpdate(rule.id, mutate) },
                        onDelete: { onDelete(rule.id) }
                    )
                    if rule.id != rules.last?.id {
                        Divider()
                    }
                }
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(
            RoundedRectangle(cornerRadius: ForestTheme.Radius.s, style: .continuous)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: ForestTheme.Radius.s, style: .continuous))
    }
}

private struct TargetRuleRow: View {
    let rule: TargetRule
    let deleteHelp: String
    let onUpdate: ((inout TargetRule) -> Void) -> Void
    let onDelete: () -> Void

    private static let delayOptions: [TimeInterval] = [5, 10, 15, 20, 30]
    private static let cooldownOptions: [TimeInterval] = [300, 900, 1800]

    var body: some View {
        HStack(spacing: ForestTheme.Spacing.s) {
            Toggle(
                "",
                isOn: Binding(
                    get: { rule.isEnabled },
                    set: { enabled in onUpdate { $0.isEnabled = enabled } }
                )
            )
            .toggleStyle(.checkbox)
            .labelsHidden()
            .accessibilityLabel("Enable \(rule.name)")

            Image(systemName: rule.kindSymbol)
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(rule.name)
                    .lineLimit(1)
                Text(rule.kindDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: ForestTheme.Spacing.s)

            Picker(
                "Delay",
                selection: Binding(
                    get: { rule.delayDuration },
                    set: { delay in onUpdate { $0.delayDuration = delay } }
                )
            ) {
                ForEach(availableDelays, id: \.self) { seconds in
                    Text("\(Int(seconds))s").tag(seconds)
                }
            }
            .labelsHidden()
            .frame(width: 68)
            .help("Pause duration before continuing")
            .accessibilityLabel("\(rule.name) delay")

            Picker(
                "Cooldown",
                selection: Binding(
                    get: { rule.cooldownDuration },
                    set: { cooldown in onUpdate { $0.cooldownDuration = cooldown } }
                )
            ) {
                ForEach(availableCooldowns, id: \.self) { seconds in
                    Text("\(Int(seconds / 60))m").tag(seconds)
                }
            }
            .labelsHidden()
            .frame(width: 68)
            .help("Time before prompting again")
            .accessibilityLabel("\(rule.name) cooldown")

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(deleteHelp)
            .accessibilityLabel("Delete \(rule.name)")
            .accessibilityInputLabels(["Delete \(rule.name)", "Remove \(rule.name)"])
        }
        .padding(.horizontal, ForestTheme.Spacing.m)
        .padding(.vertical, ForestTheme.Spacing.s)
    }

    private var availableDelays: [TimeInterval] {
        Array(Set(Self.delayOptions + [rule.delayDuration])).sorted()
    }

    private var availableCooldowns: [TimeInterval] {
        Array(Set(Self.cooldownOptions + [rule.cooldownDuration])).sorted()
    }
}

/// Add-target controls with lazy installed-app popover, Browse panel, and inline validation feedback.
struct TargetRuleAddControls: View {
    @Binding var kindIndex: Int
    @Binding var name: String
    @Binding var pattern: String
    @ObservedObject var appsProvider: InstalledAppsProvider
    let buttonTitle: String
    let onAdd: () -> String?

    @State private var validationError: String?
    @State private var isAppPickerPresented = false

    var body: some View {
        VStack(alignment: .leading, spacing: ForestTheme.Spacing.s) {
            HStack(spacing: ForestTheme.Spacing.s) {
                Picker("Target type", selection: $kindIndex) {
                    Text("Website").tag(0)
                    Text("Desktop App").tag(1)
                }
                .labelsHidden()
                .frame(width: 130)
                .onChange(of: kindIndex) { _, _ in
                    name = ""
                    pattern = ""
                    validationError = nil
                }

                if kindIndex == 1 {
                    Button("Choose App…") {
                        appsProvider.loadIfNeeded()
                        isAppPickerPresented = true
                    }
                    .popover(isPresented: $isAppPickerPresented, arrowEdge: .bottom) {
                        installedAppsPopover
                    }

                    Button("Browse…") {
                        if let picked = InstalledAppsProvider.pickAppViaPanel() {
                            name = picked.name
                            pattern = picked.bundleIdentifier
                            validationError = nil
                        }
                    }
                }
            }

            HStack(spacing: ForestTheme.Spacing.s) {
                TextField(kindIndex == 0 ? "Name (e.g. YouTube)" : "App Name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: name) { _, _ in validationError = nil }
                    .onSubmit { submit() }

                TextField(kindIndex == 0 ? "Domain (e.g. youtube.com)" : "Bundle ID", text: $pattern)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: pattern) { _, _ in validationError = nil }
                    .onSubmit { submit() }

                Button(buttonTitle) {
                    submit()
                }
                .buttonStyle(.borderedProminent)
            }

            if let validationError {
                Label(validationError, systemImage: "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var installedAppsPopover: some View {
        VStack(alignment: .leading, spacing: ForestTheme.Spacing.s) {
            if appsProvider.isLoading && appsProvider.installedApps.isEmpty {
                ProgressView("Scanning Applications…")
                    .padding(ForestTheme.Spacing.m)
            } else if appsProvider.installedApps.isEmpty {
                Text("No applications found.")
                    .foregroundStyle(.secondary)
                    .padding(ForestTheme.Spacing.m)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(appsProvider.installedApps) { app in
                            Button {
                                name = app.name
                                pattern = app.bundleIdentifier
                                validationError = nil
                                isAppPickerPresented = false
                            } label: {
                                HStack {
                                    Text(app.name)
                                    Spacer()
                                    Text(app.bundleIdentifier)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, ForestTheme.Spacing.s)
                            .padding(.vertical, ForestTheme.Spacing.xs)
                        }
                    }
                    .padding(ForestTheme.Spacing.xs)
                }
            }
        }
        .frame(width: 340, height: 240)
    }

    private func submit() {
        if let error = onAdd() {
            validationError = error
        } else {
            validationError = nil
        }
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
