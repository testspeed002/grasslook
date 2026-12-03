// Preferences window tab identifiers, labels, symbols, and CLI flag mapping.

import AppKit

/// Tabs available in the Grasslook preferences window.
public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case breaks = "Breaks"
    case friction = "Delays"
    case sensory = "Sound"
    case stats = "Stats"
    case permissions = "Permissions"

    public var id: String { rawValue }

    /// Window title displayed when this tab is selected.
    public var title: String {
        switch self {
        case .breaks: return "Break Timers"
        case .friction: return "App & Web Delays"
        case .sensory: return "Sound"
        case .stats: return "Statistics"
        case .permissions: return "Permissions"
        }
    }

    /// Outline SF Symbol used in the preferences toolbar.
    public var systemImage: String {
        switch self {
        case .breaks: return "timer"
        case .friction: return "shield"
        case .sensory: return "speaker.wave.2"
        case .stats: return "chart.bar"
        case .permissions: return "lock.shield"
        }
    }

    /// Stable toolbar item identifier matching this preferences pane.
    public var toolbarItemIdentifier: NSToolbarItem.Identifier {
        NSToolbarItem.Identifier("com.grasslook.settings.\(rawValue.lowercased())")
    }

    /// Resolves a tab from its toolbar item identifier.
    public init?(toolbarItemIdentifier: NSToolbarItem.Identifier) {
        guard let matched = Self.allCases.first(where: { $0.toolbarItemIdentifier == toolbarItemIdentifier }) else {
            return nil
        }
        self = matched
    }

    /// Resolves a tab from a CLI argument name.
    public init?(cliName: String) {
        switch cliName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "breaks":
            self = .breaks
        case "delays", "friction":
            self = .friction
        case "sound", "sensory":
            self = .sensory
        case "stats", "statistics":
            self = .stats
        case "permissions":
            self = .permissions
        default:
            return nil
        }
    }
}
