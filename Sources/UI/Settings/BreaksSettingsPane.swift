// Grouped preferences pane for break schedules, smart pause, warnings, and sound cues.

import SwiftUI

/// Break timer, smart pause, warning, and sound configuration pane.
struct BreaksSettingsPane: View {
    @ObservedObject var coordinator: GrasslookCoordinator
    @State private var selectedPreviewCue: SoundPreviewCue = .breakStart

    private enum SoundPreviewCue: String, CaseIterable, Identifiable {
        case breakStart = "Break Start"
        case breathingCue = "Breathing Cue"

        var id: String { rawValue }
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Duration") {
                    sliderRow(
                        value: coordinator.configBinding(\.microDuration),
                        in: 10...60,
                        step: 5,
                        unitText: "\(Int(coordinator.config.microDuration))s",
                        accessibilityLabel: "Eye rest duration",
                        accessibilityValue: "\(Int(coordinator.config.microDuration)) seconds"
                    )
                }
                .help("How long each eye rest overlay lasts.")

                LabeledContent("Interval") {
                    sliderRow(
                        value: microIntervalMinutesBinding,
                        in: 10...45,
                        step: 5,
                        unitText: "\(Int(coordinator.config.microInterval / 60.0))m",
                        accessibilityLabel: "Eye rest interval",
                        accessibilityValue: "\(Int(coordinator.config.microInterval / 60.0)) minutes"
                    )
                }
                .help("Every 20 minutes, look 20 feet away for 20 seconds.")
            } header: {
                Text("Eye Rest")
            } footer: {
                Text("Every 20 minutes, look 20 feet away for 20 seconds.")
            }

            Section {
                LabeledContent("Duration") {
                    sliderRow(
                        value: minutesBinding(\.longDuration),
                        in: 2...15,
                        step: 1,
                        unitText: "\(Int(coordinator.config.longDuration / 60.0))m",
                        accessibilityLabel: "Movement duration",
                        accessibilityValue: "\(Int(coordinator.config.longDuration / 60.0)) minutes"
                    )
                }
                .help("How long each movement break lasts.")

                LabeledContent("Interval") {
                    sliderRow(
                        value: longIntervalMinutesBinding,
                        in: 30...120,
                        step: 15,
                        unitText: "\(Int(coordinator.config.longInterval / 60.0))m",
                        accessibilityLabel: "Movement interval",
                        accessibilityValue: "\(Int(coordinator.config.longInterval / 60.0)) minutes"
                    )
                }
                .help("Prompts you to stand up, stretch, and move.")
            } header: {
                Text("Movement Break")
            } footer: {
                Text("Prompts you to stand up, stretch, and move.")
            }

            Section {
                Toggle(
                    "Pause countdowns when away (idle > \(max(1, Int(coordinator.config.idleThreshold / 60)))m)",
                    isOn: coordinator.configBinding(\.smartPauseEnabled)
                )
                .help("Automatically pauses break timers when no keyboard or mouse input is detected.")

                Toggle(
                    "Show \(max(1, Int(coordinator.config.preBreakWarningLeadSeconds)))s pre-break warning",
                    isOn: preBreakWarningBinding
                )
                .help("Displays a brief notification before a break overlay appears.")

                Toggle(
                    "Show time remaining in menu bar",
                    isOn: coordinator.configBinding(\.showMenuBarCountdown)
                )
                .help("Displays the next break or focus countdown next to the menu bar icon.")
            } header: {
                Text("Smart Pause & Warnings")
            } footer: {
                Text("Timers pause automatically when your Mac sleeps.")
            }

            Section {
                Toggle(
                    "Play sound for breaks and breathing cues",
                    isOn: coordinator.configBinding(\.isSoundEnabled)
                )
                .help("Plays subtle macOS system chimes for break transitions and breathing cues.")

                LabeledContent("Volume") {
                    sliderRow(
                        value: audioVolumeBinding,
                        in: 0.1...1.0,
                        step: nil,
                        unitText: "\(Int(coordinator.config.audioVolume * 100))%",
                        accessibilityLabel: "Sound volume",
                        accessibilityValue: "\(Int(coordinator.config.audioVolume * 100)) percent"
                    )
                    .disabled(!coordinator.config.isSoundEnabled)
                }

                LabeledContent("Sound cue") {
                    HStack(spacing: ForestTheme.Spacing.s) {
                        Picker("Sound cue", selection: $selectedPreviewCue) {
                            ForEach(SoundPreviewCue.allCases) { cue in
                                Text(cue.rawValue).tag(cue)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 170)

                        Button("Preview") {
                            previewSelectedCue()
                        }
                        .disabled(!coordinator.config.isSoundEnabled)
                    }
                }
                .help("Plays Glass when a break starts, Hero when it ends, and Blow for breathing cues.")
            } header: {
                Text("Sound")
            } footer: {
                Text("Audio follows macOS volume and mute settings.")
            }
        }
        .formStyle(.grouped)
    }

    private func sliderRow(
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        step: Double?,
        unitText: String,
        accessibilityLabel: String,
        accessibilityValue: String
    ) -> some View {
        HStack(spacing: ForestTheme.Spacing.s) {
            Group {
                if let step {
                    Slider(value: value, in: range, step: step)
                } else {
                    Slider(value: value, in: range)
                }
            }
            .accessibilityLabel(accessibilityLabel)
            .accessibilityValue(accessibilityValue)

            Text(unitText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
    }

    private func previewSelectedCue() {
        switch selectedPreviewCue {
        case .breakStart:
            coordinator.audio.playBreakStartChime()
        case .breathingCue:
            coordinator.audio.playBreathingCue()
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

    private var audioVolumeBinding: Binding<Double> {
        Binding(
            get: { Double(coordinator.config.audioVolume) },
            set: { newVolume in
                coordinator.updateConfig { $0.audioVolume = Float(newVolume) }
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
}
