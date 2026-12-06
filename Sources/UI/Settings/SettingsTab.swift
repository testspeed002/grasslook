// Preferences window tab identifiers, labels, symbols, and CLI flag mapping.

import AppKit

/// Goal-based tabs available in the Grasslook preferences window.
public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case breaks = "Breaks"
    case friction = "Delays"
    case system = "System"

    public var id: String { rawValue }

    /// Window title displayed when this tab is selected.
    public var title: String {
        switch self {
        case .breaks: return "Breaks & Sound"
        case .friction: return "Focus & Delays"
        case .system: return "Stats & System"
        }
    }

    /// Outline SF Symbol used in the preferences toolbar.
    public var systemImage: String {
        switch self {
        case .breaks: return "timer"
        case .friction: return "shield"
        case .system: return "chart.bar"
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

    /// Resolves a tab from a CLI argument name, including legacy tab aliases.
    public init?(cliName: String) {
        switch cliName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "breaks", "sound", "sensory":
            self = .breaks
        case "delays", "friction":
            self = .friction
        case "stats", "statistics", "permissions", "system":
            self = .system
        default:
            return nil
        }
    }
}
