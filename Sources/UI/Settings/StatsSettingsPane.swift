// Preferences pane displaying local break and focus statistics with reset action.

import SwiftUI

/// Break time, breaks taken, distraction avoidance metrics, and reset pane.
struct StatsSettingsPane: View {
    @ObservedObject var analytics: AnalyticsManager

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 10) {
                GridRow {
                    SettingsFormLabel(text: "Break time:")
                    statValueRow("\(analytics.mindfulMinutes) min", symbol: "clock")
                }

                GridRow {
                    SettingsFormLabel(text: "Breaks taken:")
                    statValueRow("\(analytics.breaksTaken)", symbol: "eye")
                }

                GridRow {
                    SettingsFormLabel(text: "Distractions avoided:")
                    statValueRow("\(analytics.distractionsAvoided)", symbol: "shield")
                }

                GridRow {
                    SettingsFormLabel(text: "Avoided rate:")
                    statValueRow("\(Int(analytics.focusSuccessRate * 100))%", symbol: "leaf")
                }

                SettingsSectionSpacer()

                GridRow {
                    SettingsFormLabel(text: "Data:")
                    VStack(alignment: .leading, spacing: 6) {
                        Button("Reset Statistics", role: .destructive) {
                            analytics.resetStats()
                        }

                        Text("Clears counters for breaks taken and time saved. All statistics stay on your Mac.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func statValueRow(_ value: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityHidden(true)

            Text(value)
                .fontWeight(.medium)
                .monospacedDigit()
        }
    }
}
