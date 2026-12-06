// Native AppKit preferences window controller using NSToolbar (.preference) and clean teardown.

import AppKit
import SwiftUI

/// Reference-counted AppKit activation policy helper for menu-bar-only apps.
@MainActor
public enum AppActivationPolicy {
    private static var count = 0

    /// Switches the app to regular activation policy while a settings window is open.
    public static func enter() {
        count += 1
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Restores accessory activation policy when all settings windows have closed.
    public static func leave() {
        count = max(0, count - 1)
        guard count == 0 else { return }
        Task { @MainActor in
            guard count == 0 else { return }
            NSApp.setActivationPolicy(.accessory)
        }
    }
}

/// Routes a `SettingsTab` to its corresponding grouped SwiftUI pane.
public struct SettingsPaneView: View {
    public let tab: SettingsTab
    private let coordinator: GrasslookCoordinator
    private let appsProvider: InstalledAppsProvider?

    public init(
        tab: SettingsTab,
        coordinator: GrasslookCoordinator,
        appsProvider: InstalledAppsProvider? = nil
    ) {
        self.tab = tab
        self.coordinator = coordinator
        self.appsProvider = appsProvider
    }

    public var body: some View {
        Group {
            switch tab {
            case .breaks:
                BreaksSettingsPane(coordinator: coordinator)
            case .friction:
                DelaysSettingsPane(
                    coordinator: coordinator,
                    appsProvider: appsProvider ?? InstalledAppsProvider()
                )
            case .system:
                StatsAndPermissionsPane(coordinator: coordinator)
            }
        }
        .frame(width: SettingsWindowController.paneWidth, height: SettingsWindowController.paneHeight)
    }
}

/// Standalone macOS Preferences window controller modeled on native Safari Settings.
@MainActor
public final class SettingsWindowController: NSObject, NSWindowDelegate, NSToolbarDelegate {
    /// Fixed content width across all settings panes.
    public static let paneWidth: CGFloat = 640
    /// Stable content height across all settings panes.
    public static let paneHeight: CGFloat = 520

    /// Shared singleton settings window controller.
    public static let shared = SettingsWindowController()

    private static let toolbarIdentifier = NSToolbar.Identifier("GrasslookSettingsToolbar")

    private var window: NSWindow?
    private var hostingController: NSHostingController<SettingsPaneView>?
    private var appsProvider: InstalledAppsProvider?
    private weak var coordinator: GrasslookCoordinator?
    private var selectedTab: SettingsTab = .breaks
    internal private(set) var isActivationEntered = false

    /// Indicates whether the settings window is currently retained in memory.
    internal var hasRetainedWindow: Bool { window != nil }

    public override init() {
        super.init()
    }

    /// Presents the native preferences window for the given coordinator and optional initial tab.
    public func show(coordinator: GrasslookCoordinator, initialTab: SettingsTab? = nil) {
        if let existing = window, self.coordinator === coordinator {
            if let requestedTab = initialTab, selectedTab != requestedTab {
                selectTab(requestedTab, animated: false)
            }
            enterActivationIfNeeded()
            existing.makeKeyAndOrderFront(nil)
            return
        }

        if let previousWindow = window {
            previousWindow.close()
            releaseWindowResources()
        }

        let resolvedTab = initialTab ?? .breaks
        let settingsWindow = makeSettingsWindow(coordinator: coordinator, initialTab: resolvedTab)
        enterActivationIfNeeded()
        settingsWindow.makeKeyAndOrderFront(nil)
    }

    /// Builds and configures the preference-style NSWindow for live display or unit tests.
    internal func makeSettingsWindow(
        coordinator: GrasslookCoordinator,
        initialTab: SettingsTab = .breaks
    ) -> NSWindow {
        self.coordinator = coordinator
        self.selectedTab = initialTab
        let provider = appsProvider ?? InstalledAppsProvider()
        self.appsProvider = provider

        let controller = NSHostingController(
            rootView: SettingsPaneView(tab: initialTab, coordinator: coordinator, appsProvider: provider)
        )
        controller.sizingOptions = [.preferredContentSize]
        self.hostingController = controller

        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.paneWidth, height: Self.paneHeight),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        newWindow.toolbarStyle = .preference
        newWindow.titleVisibility = .visible
        newWindow.titlebarAppearsTransparent = false
        newWindow.backgroundColor = .windowBackgroundColor
        newWindow.isReleasedWhenClosed = false
        newWindow.title = initialTab.title
        newWindow.delegate = self

        let toolbar = NSToolbar(identifier: Self.toolbarIdentifier)
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        toolbar.selectedItemIdentifier = initialTab.toolbarItemIdentifier
        newWindow.toolbar = toolbar

        newWindow.contentViewController = controller
        self.window = newWindow
        newWindow.center()
        return newWindow
    }

    /// Switches the active preferences pane.
    internal func selectTab(_ tab: SettingsTab, animated: Bool) {
        guard let window, let coordinator else { return }
        selectedTab = tab
        window.toolbar?.selectedItemIdentifier = tab.toolbarItemIdentifier
        window.title = tab.title
        hostingController?.rootView = SettingsPaneView(
            tab: tab,
            coordinator: coordinator,
            appsProvider: appsProvider
        )
    }

    public func windowWillClose(_ notification: Notification) {
        releaseWindowResources()
    }

    // MARK: - NSToolbarDelegate

    public func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsTab.allCases.map(\.toolbarItemIdentifier)
    }

    public func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsTab.allCases.map(\.toolbarItemIdentifier)
    }

    public func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsTab.allCases.map(\.toolbarItemIdentifier)
    }

    public func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let tab = SettingsTab(toolbarItemIdentifier: itemIdentifier) else {
            return nil
        }

        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = tab.rawValue
        item.paletteLabel = tab.rawValue
        item.toolTip = tab.title
        item.image = NSImage(systemSymbolName: tab.systemImage, accessibilityDescription: tab.title)
        item.target = self
        item.action = #selector(selectToolbarTab(_:))
        item.isEnabled = true
        return item
    }

    @objc private func selectToolbarTab(_ sender: NSToolbarItem) {
        guard let tab = SettingsTab(toolbarItemIdentifier: sender.itemIdentifier) else { return }
        selectTab(tab, animated: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    private func enterActivationIfNeeded() {
        if !isActivationEntered {
            AppActivationPolicy.enter()
            isActivationEntered = true
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func releaseWindowResources() {
        appsProvider?.clearCache()
        appsProvider = nil
        window?.contentViewController = nil
        hostingController = nil
        window = nil
        coordinator = nil
        if isActivationEntered {
            isActivationEntered = false
            AppActivationPolicy.leave()
        }
    }
}

extension GrasslookCoordinator {
    /// Returns a SwiftUI `Binding` that reads `config` and persists mutations atomically via `updateConfig`.
    func configBinding<Value>(_ keyPath: WritableKeyPath<GrasslookConfig, Value>) -> Binding<Value> {
        Binding(
            get: { self.config[keyPath: keyPath] },
            set: { newValue in
                self.updateConfig { $0[keyPath: keyPath] = newValue }
            }
        )
    }
}
