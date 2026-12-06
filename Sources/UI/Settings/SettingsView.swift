// Slim preferences pane router and dynamic height reporter for SettingsWindowController.

import SwiftUI

/// Two-column AppKit-hosted preferences pane sized dynamically to its content.
public struct SettingsPaneView: View {
    public let tab: SettingsTab

    private let coordinator: GrasslookCoordinator
    private let onLayoutHeightChange: (() -> Void)?
    @State private var lastReportedHeight: CGFloat = 0

    /// Creates a preferences pane bound to a coordinator.
    public init(
        tab: SettingsTab,
        coordinator: GrasslookCoordinator,
        onLayoutHeightChange: (() -> Void)? = nil
    ) {
        self.tab = tab
        self.coordinator = coordinator
        self.onLayoutHeightChange = onLayoutHeightChange
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 16) {
                switch tab {
                case .breaks:
                    BreaksSettingsPane(coordinator: coordinator)
                case .friction:
                    DelaysSettingsPane(coordinator: coordinator)
                case .sensory:
                    SoundSettingsPane(coordinator: coordinator)
                case .stats:
                    StatsSettingsPane(analytics: coordinator.analytics)
                case .permissions:
                    PermissionsSettingsPane(coordinator: coordinator)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .frame(width: SettingsWindowController.paneWidth, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .controlSize(.regular)
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .preference(key: PaneHeightPreferenceKey.self, value: proxy.size.height)
                }
            )
        }
        .frame(width: SettingsWindowController.paneWidth)
        .onPreferenceChange(PaneHeightPreferenceKey.self) { newHeight in
            guard newHeight > 0, abs(newHeight - lastReportedHeight) > 0.5 else { return }
            lastReportedHeight = newHeight
            Task { @MainActor in
                onLayoutHeightChange?()
            }
        }
    }
}
