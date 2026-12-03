// Preferences pane for break chimes, breathing audio cues, volume, and sound preview.

import SwiftUI

/// Sound effects, volume slider, and preview buttons settings pane.
struct SoundSettingsPane: View {
    @ObservedObject var coordinator: GrasslookCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 10) {
                GridRow {
                    SettingsFormLabel(text: "Sound effects:")
                    Toggle(
                        "Play sound for breaks and breathing cues",
                        isOn: coordinator.configBinding(\.isSoundEnabled)
                    )
                    .toggleStyle(.checkbox)
                }

                GridRow {
                    SettingsFormLabel(text: "Volume:")
                    HStack(spacing: 8) {
                        Slider(value: coordinator.configBinding(\.audioVolume), in: 0.1...1.0)
                            .frame(width: SettingsFormLayout.sliderWidth)
                            .disabled(!coordinator.config.isSoundEnabled)
                            .accessibilityLabel("Sound volume")
                            .accessibilityValue("\(Int(coordinator.config.audioVolume * 100)) percent")

                        Text("\(Int(coordinator.config.audioVolume * 100))%")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .leading)
                    }
                }

                SettingsSectionSpacer()

                GridRow {
                    SettingsFormLabel(text: "Preview:")
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Button("Test Break Sound") {
                                coordinator.audio.playBreakStartChime()
                            }
                            .disabled(!coordinator.config.isSoundEnabled)

                            Button("Test Breathing Sound") {
                                coordinator.audio.playBreathingCue()
                            }
                            .disabled(!coordinator.config.isSoundEnabled)
                        }

                        Text("Plays Glass when a break starts, Hero when it ends, and Breeze for breathing cues.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            SettingsPaneFootnote(text: "Audio follows macOS volume and mute settings.")
        }
    }
}
