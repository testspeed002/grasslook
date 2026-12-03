import AppKit
import SwiftUI
import XCTest
@testable import Grasslook

final class GrasslookTests: XCTestCase {
    func testAppInitialization() {
        XCTAssertTrue(true, "Grasslook test suite initialized successfully.")
    }

    @MainActor
    func testOverlayPanelCanBecomeKeyAndMain() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let controller = OverlayWindowController()
        let panel = controller.createOverlayPanel(for: screen, rootView: AnyView(EmptyView()))
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertTrue(panel.canBecomeMain)
    }

    @MainActor
    func testSettingsWindowUsesNativePreferenceToolbarAndNoVisualEffectBlur() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrasslookSettingsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tempURL = tempDir.appendingPathComponent("config.json")
        let coordinator = GrasslookCoordinator(configStore: GrasslookConfigStore(fileURL: tempURL))
        let controller = SettingsWindowController()
        let window = controller.makeSettingsWindow(coordinator: coordinator, initialTab: .breaks)

        XCTAssertEqual(window.toolbarStyle, .preference)
        XCTAssertEqual(window.toolbar?.displayMode, .iconAndLabel)
        XCTAssertEqual(window.toolbar?.items.count, SettingsTab.allCases.count)
        XCTAssertEqual(window.title, "Break Timers")
        XCTAssertEqual(window.toolbar?.selectedItemIdentifier, SettingsTab.breaks.toolbarItemIdentifier)

        let contentView = try XCTUnwrap(window.contentView)
        XCTAssertFalse(containsVisualEffectView(in: contentView))
    }

    @MainActor
    func testSettingsWindowTabSwitchUpdatesTitleSelectionAndPinsTopEdge() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrasslookSettingsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tempURL = tempDir.appendingPathComponent("config.json")
        let coordinator = GrasslookCoordinator(configStore: GrasslookConfigStore(fileURL: tempURL))
        let controller = SettingsWindowController()
        let window = controller.makeSettingsWindow(coordinator: coordinator, initialTab: .breaks)
        let oldFrame = window.frame

        controller.selectTab(.sensory, animated: false)
        let newFrame = window.frame

        XCTAssertEqual(window.title, "Sound")
        XCTAssertEqual(window.toolbar?.selectedItemIdentifier, SettingsTab.sensory.toolbarItemIdentifier)
        XCTAssertLessThanOrEqual(abs(newFrame.maxY - oldFrame.maxY), 1.0)
        XCTAssertLessThan(newFrame.height, oldFrame.height)
    }

    @MainActor
    func testMenuBarTitleVisibilityStates() {
        XCTAssertEqual(GrasslookApp.menuBarTitle(for: .countingDown(secondsRemaining: 250, nextType: .micro), showCountdown: true), "5m")
        XCTAssertEqual(GrasslookApp.menuBarTitle(for: .paused(reason: .userManuallyPaused(until: nil)), showCountdown: true), "Paused")
        XCTAssertEqual(GrasslookApp.menuBarTitle(for: .inBreak(type: .micro, secondsRemaining: 20), showCountdown: true), "Break")
        XCTAssertEqual(GrasslookApp.menuBarTitle(for: .idle, showCountdown: true), "Active")

        XCTAssertNil(GrasslookApp.menuBarTitle(for: .countingDown(secondsRemaining: 250, nextType: .micro), showCountdown: false))
        XCTAssertNil(GrasslookApp.menuBarTitle(for: .paused(reason: .idleAwayFromKeyboard), showCountdown: false))
        XCTAssertNil(GrasslookApp.menuBarTitle(for: .inBreak(type: .micro, secondsRemaining: 20), showCountdown: false))
        XCTAssertNil(GrasslookApp.menuBarTitle(for: .idle, showCountdown: false))

        XCTAssertEqual(
            GrasslookApp.menuBarTitle(
                for: .countingDown(secondsRemaining: 250, nextType: .micro),
                showCountdown: true,
                focusSessionRemaining: 1500
            ),
            "Focus 25m"
        )
        XCTAssertNil(
            GrasslookApp.menuBarTitle(
                for: .countingDown(secondsRemaining: 250, nextType: .micro),
                showCountdown: false,
                focusSessionRemaining: 1500
            )
        )
    }

    @MainActor
    func testSettingsWindowSwitchesAllFiveTabsWithoutTouchingDefaultConfig() throws {
        let beforeSnapshot = snapshotDefaultConfig()
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tempURL = tempDir.appendingPathComponent("all-tabs-config.json")
        let coordinator = GrasslookCoordinator(configStore: GrasslookConfigStore(fileURL: tempURL))
        defer { coordinator.stop() }

        let controller = SettingsWindowController()
        let window = controller.makeSettingsWindow(coordinator: coordinator, initialTab: .breaks)

        for tab in SettingsTab.allCases {
            controller.selectTab(tab, animated: false)
            XCTAssertEqual(window.title, tab.title)
            XCTAssertEqual(window.toolbar?.selectedItemIdentifier, tab.toolbarItemIdentifier)
            let contentView = try XCTUnwrap(window.contentView)
            contentView.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(contentView.fittingSize.width, 0)
            XCTAssertGreaterThan(contentView.fittingSize.height, 0)
            XCTAssertFalse(containsVisualEffectView(in: contentView))
        }

        XCTAssertEqual(snapshotDefaultConfig(), beforeSnapshot)
    }

    @MainActor
    func testFrictionSettingsPaneHostsCleanlyUnderBlocklistAndAllowlist() throws {
        let beforeSnapshot = snapshotDefaultConfig()
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var heights: [BlockingMode: CGFloat] = [:]
        for mode in [BlockingMode.blocklist, BlockingMode.allowlistDuringFocus] {
            let tempURL = tempDir.appendingPathComponent("pane-\(mode.rawValue).json")
            let store = GrasslookConfigStore(fileURL: tempURL)
            var config = GrasslookConfig()
            config.blockingMode = mode
            config.allowedRules = [
                TargetRule(name: "Finder", kind: .application(bundleIdentifier: "com.apple.finder")),
                TargetRule(name: "Apple", kind: .website(domainPattern: "apple.com"))
            ]
            try store.save(config)

            let coordinator = GrasslookCoordinator(configStore: store)
            defer { coordinator.stop() }

            let hostingView = NSHostingView(
                rootView: SettingsPaneView(tab: .friction, coordinator: coordinator)
            )
            hostingView.frame = NSRect(x: 0, y: 0, width: SettingsWindowController.paneWidth, height: 900)
            hostingView.layoutSubtreeIfNeeded()

            let fittingSize = hostingView.fittingSize
            XCTAssertGreaterThan(fittingSize.width, 0)
            XCTAssertGreaterThan(fittingSize.height, 0)
            XCTAssertFalse(containsVisualEffectView(in: hostingView))
            heights[mode] = fittingSize.height
        }

        if let blocklistHeight = heights[.blocklist], let allowlistHeight = heights[.allowlistDuringFocus] {
            XCTAssertGreaterThan(allowlistHeight, blocklistHeight)
        }
        XCTAssertEqual(snapshotDefaultConfig(), beforeSnapshot)
    }

    @MainActor
    func testMenuContentHostsCleanlyForIdleAndActiveFocusSession() throws {
        let beforeSnapshot = snapshotDefaultConfig()
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Idle focus session
        let idleStore = GrasslookConfigStore(fileURL: tempDir.appendingPathComponent("menu-idle.json"))
        let idleCoordinator = GrasslookCoordinator(configStore: idleStore)
        defer { idleCoordinator.stop() }
        XCTAssertFalse(idleCoordinator.isFocusSessionActive)

        let idleHosting = NSHostingView(rootView: GrasslookMenuContent(coordinator: idleCoordinator))
        idleHosting.frame = NSRect(x: 0, y: 0, width: 290, height: 500)
        idleHosting.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(idleHosting.fittingSize.width, 0)
        XCTAssertGreaterThan(idleHosting.fittingSize.height, 0)
        XCTAssertFalse(containsVisualEffectView(in: idleHosting))

        // Active focus session
        let activeStore = GrasslookConfigStore(fileURL: tempDir.appendingPathComponent("menu-active.json"))
        let activeCoordinator = GrasslookCoordinator(configStore: activeStore)
        defer { activeCoordinator.stop() }
        activeCoordinator.startFocusSession(duration: 1500)
        XCTAssertTrue(activeCoordinator.isFocusSessionActive)

        let activeHosting = NSHostingView(rootView: GrasslookMenuContent(coordinator: activeCoordinator))
        activeHosting.frame = NSRect(x: 0, y: 0, width: 290, height: 500)
        activeHosting.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(activeHosting.fittingSize.width, 0)
        XCTAssertGreaterThan(activeHosting.fittingSize.height, 0)
        XCTAssertFalse(containsVisualEffectView(in: activeHosting))

        XCTAssertEqual(snapshotDefaultConfig(), beforeSnapshot)
    }

    @MainActor
    func testSettingsWindowControllerActivationPolicyRefcountIdempotence() throws {
        let beforeSnapshot = snapshotDefaultConfig()
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tempURL = tempDir.appendingPathComponent("activation-policy.json")
        let coordinator = GrasslookCoordinator(configStore: GrasslookConfigStore(fileURL: tempURL))
        defer { coordinator.stop() }

        let controller = SettingsWindowController()
        XCTAssertFalse(controller.isActivationEntered)

        controller.show(coordinator: coordinator, initialTab: .breaks)
        XCTAssertTrue(controller.isActivationEntered)

        // Calling show(...) a second time must remain idempotent
        controller.show(coordinator: coordinator, initialTab: .friction)
        XCTAssertTrue(controller.isActivationEntered)

        // Closing the window resets isActivationEntered to false
        let settingsWindow = try XCTUnwrap(NSApp.windows.first { $0.delegate === controller })
        settingsWindow.close()
        XCTAssertFalse(controller.isActivationEntered)

        // Extra close notification remains safe and false
        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: settingsWindow))
        XCTAssertFalse(controller.isActivationEntered)

        XCTAssertEqual(snapshotDefaultConfig(), beforeSnapshot)
    }

    @MainActor
    func testBreakOverlayViewHostsCleanlyWithoutTouchingDefaultConfig() throws {
        let beforeSnapshot = snapshotDefaultConfig()
        let scheduler = BreakScheduler(
            microInterval: 1200,
            microDuration: 20,
            longInterval: 3600,
            longDuration: 300,
            smartPauseEnabled: false
        )
        scheduler.triggerBreakNow(type: .micro)

        let daytimeOverlay = BreakOverlayView(
            scheduler: scheduler,
            type: .micro,
            duration: 20,
            strictMode: false,
            isDuskCueActive: false,
            onSkip: {},
            onPostpone: {}
        )
        let daytimeHost = NSHostingView(rootView: daytimeOverlay)
        daytimeHost.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        daytimeHost.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(daytimeHost.fittingSize.width, 0)
        XCTAssertGreaterThan(daytimeHost.fittingSize.height, 0)

        let duskStrictOverlay = BreakOverlayView(
            scheduler: scheduler,
            type: .long,
            duration: 300,
            strictMode: true,
            isDuskCueActive: true,
            onSkip: {},
            onPostpone: {}
        )
        let duskHost = NSHostingView(rootView: duskStrictOverlay)
        duskHost.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        duskHost.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(duskHost.fittingSize.width, 0)
        XCTAssertGreaterThan(duskHost.fittingSize.height, 0)

        XCTAssertEqual(snapshotDefaultConfig(), beforeSnapshot)
    }

    private struct DefaultConfigSnapshot: Equatable {
        let exists: Bool
        let modificationDate: Date?
    }

    @MainActor
    private func snapshotDefaultConfig() -> DefaultConfigSnapshot {
        let url = GrasslookConfigStore.defaultConfigURL()
        let exists = FileManager.default.fileExists(atPath: url.path)
        let modDate = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
        return DefaultConfigSnapshot(exists: exists, modificationDate: modDate)
    }

    private func makeTempDirectory() throws -> URL {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrasslookUITests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        return tempDir
    }

    @MainActor
    private func containsVisualEffectView(in view: NSView) -> Bool {
        if view is NSVisualEffectView {
            return true
        }
        return view.subviews.contains { containsVisualEffectView(in: $0) }
    }
}
