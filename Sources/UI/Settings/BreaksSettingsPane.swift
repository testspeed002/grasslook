// Preferences pane for break intervals, automation toggles, menu bar countdown, and bedtime curfew.

import SwiftUI

/// Break timer, automation, menu bar, and curfew configuration pane.
struct BreaksSettingsPane: View {
    @ObservedObject var coordinator: GrasslookCoordinator
    @ObservedObject var launchAtLogin: LaunchAtLoginManager

    init(coordinator: GrasslookCoordinator) {
        self.coordinator = coordinator
        self.launchAtLogin = coordinator.launchAtLogin
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 10) {
                GridRow {
                    SettingsFormLabel(text: "Eye rest duration:")
                    HStack(spacing: 8) {
                        Slider(value: coordinator.configBinding(\.microDuration), in: 10...60, step: 5)
                            .frame(width: SettingsFormLayout.sliderWidth)
                            .accessibilityLabel("Eye rest duration")
                            .accessibilityValue("\(Int(coordinator.config.microDuration)) seconds")

                        Text("\(Int(coordinator.config.microDuration))s")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .leading)
                    }
                }

                GridRow {
                    SettingsFormLabel(text: "Eye rest interval:")
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Slider(value: microIntervalMinutesBinding, in: 10...45, step: 5)
                                .frame(width: SettingsFormLayout.sliderWidth)
                                .accessibilityLabel("Eye rest interval")
                                .accessibilityValue("\(Int(coordinator.config.microInterval / 60.0)) minutes")

                            Text("\(Int(coordinator.config.microInterval / 60.0))m")
                                .monospacedDigit()
                                .frame(width: 40, alignment: .leading)
                        }

                        Text("Every 20 minutes, look 20 feet away for 20 seconds.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                SettingsSectionSpacer()

                GridRow {
                    SettingsFormLabel(text: "Movement duration:")
                    HStack(spacing: 8) {
                        Slider(value: minutesBinding(\.longDuration), in: 2...15, step: 1)
                            .frame(width: SettingsFormLayout.sliderWidth)
                            .accessibilityLabel("Movement duration")
                            .accessibilityValue("\(Int(coordinator.config.longDuration / 60.0)) minutes")

                        Text("\(Int(coordinator.config.longDuration / 60.0))m")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .leading)
                    }
                }

                GridRow {
                    SettingsFormLabel(text: "Movement interval:")
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Slider(value: longIntervalMinutesBinding, in: 30...120, step: 15)
                                .frame(width: SettingsFormLayout.sliderWidth)
                                .accessibilityLabel("Movement interval")
                                .accessibilityValue("\(Int(coordinator.config.longInterval / 60.0)) minutes")

                            Text("\(Int(coordinator.config.longInterval / 60.0))m")
                                .monospacedDigit()
                                .frame(width: 40, alignment: .leading)
                        }

                        Text("Prompts you to stand up, stretch, and move.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                SettingsSectionSpacer()

                GridRow {
                    SettingsFormLabel(text: "Automation:")
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(
                            "Pause countdowns when away (idle > \(max(1, Int(coordinator.config.idleThreshold / 60)))m)",
                            isOn: coordinator.configBinding(\.smartPauseEnabled)
                        )
                        .toggleStyle(.checkbox)

                        Toggle(
                            "Show \(max(1, Int(coordinator.config.preBreakWarningLeadSeconds)))s pre-break warning",
                            isOn: preBreakWarningBinding
                        )
                            .toggleStyle(.checkbox)

                        Toggle("Launch at Login", isOn: launchAtLoginBinding)
                            .toggleStyle(.checkbox)

                        if launchAtLogin.requiresApproval {
                            HStack(spacing: 4) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                    .accessibilityHidden(true)
                                Text("Approve Grasslook in System Settings > General > Login Items.")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                            .padding(.leading, 18)
                        }

                        if let launchAtLoginError = launchAtLogin.lastErrorMessage {
                            HStack(spacing: 4) {
                                Image(systemName: "xmark.octagon.fill")
                                    .foregroundStyle(.red)
                                    .accessibilityHidden(true)
                                Text(launchAtLoginError)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                            .padding(.leading, 18)
                        }
                    }
                }

                GridRow {
                    SettingsFormLabel(text: "Menu bar:")
                    Toggle(
                        "Show time remaining in menu bar",
                        isOn: coordinator.configBinding(\.showMenuBarCountdown)
                    )
                    .toggleStyle(.checkbox)
                }

                SettingsSectionSpacer()

                GridRow {
                    SettingsFormLabel(text: "Bedtime curfew:")
                    Toggle(
                        "Enable wind-down and strict curfew",
                        isOn: coordinator.configBinding(\.focusSchedule.isEnabled)
                    )
                    .toggleStyle(.checkbox)
                }

                GridRow {
                    SettingsFormLabel(text: "Curfew hours:")
                    HStack(spacing: 8) {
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
                    .disabled(!coordinator.config.focusSchedule.isEnabled)
                }

                GridRow {
                    SettingsFormLabel(text: "Wind-down:")
                    HStack(spacing: 8) {
                        Text("\(coordinator.config.focusSchedule.windDownMinutes) min before curfew")
                            .monospacedDigit()

                        Stepper("", value: coordinator.configBinding(\.focusSchedule.windDownMinutes), in: 0...120, step: 5)
                            .labelsHidden()
                            .accessibilityLabel("Wind-down minutes")
                            .accessibilityValue("\(coordinator.config.focusSchedule.windDownMinutes) minutes")
                    }
                    .disabled(!coordinator.config.focusSchedule.isEnabled)
                }

                GridRow {
                    SettingsFormLabel(text: "Strictness:")
                    Picker("Strictness", selection: coordinator.configBinding(\.focusSchedule.strictness)) {
                        Text("Gentle").tag(StrictnessLevel.gentle)
                        Text("Strict Curfew").tag(StrictnessLevel.curfewStrict)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: SettingsFormLayout.sliderWidth, alignment: .leading)
                    .disabled(!coordinator.config.focusSchedule.isEnabled)
                }
            }

            SettingsPaneFootnote(text: "Timers pause automatically when your Mac sleeps.")
        }
        .onAppear {
            launchAtLogin.refreshStatus()
        }
    }

    private var microIntervalMinutesBinding: Binding<Double> {
        Binding(
            get: { coordinator.config.microInterval / 60.0 },
            set: { newMinutes in
                let newSeconds = newMinutes * 60.0
                coordinator.updateConfig { config in
                    config.microInterval = newSeconds
                    config.longInterval = max(config.longInterval, newSeconds)
                }
            }
        )
    }

    private var longIntervalMinutesBinding: Binding<Double> {
        Binding(
            get: { coordinator.config.longInterval / 60.0 },
            set: { newMinutes in
                let newSeconds = newMinutes * 60.0
                coordinator.updateConfig { config in
                    config.longInterval = newSeconds
                    config.microInterval = min(config.microInterval, newSeconds)
                }
            }
        )
    }

    private func minutesBinding(_ keyPath: WritableKeyPath<GrasslookConfig, TimeInterval>) -> Binding<Double> {
        Binding(
            get: { coordinator.config[keyPath: keyPath] / 60.0 },
            set: { newMinutes in
                coordinator.updateConfig { $0[keyPath: keyPath] = newMinutes * 60.0 }
            }
        )
    }

    private var preBreakWarningBinding: Binding<Bool> {
        Binding(
            get: { coordinator.config.preBreakWarningEnabled },
            set: { newValue in
                coordinator.updateConfig { $0.preBreakWarningEnabled = newValue }
                if newValue {
                    Task {
                        _ = await coordinator.notifications.requestAuthorizationIfNeeded()
                    }
                }
            }
        )
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin.isEnabled },
            set: { newValue in
                launchAtLogin.setEnabled(newValue)
            }
        )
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
