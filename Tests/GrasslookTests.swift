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
        XCTAssertFalse(NSScreen.screens.isEmpty)
        let controller = OverlayWindowController()
        for screen in NSScreen.screens {
            let panel = controller.createOverlayPanel(for: screen, rootView: AnyView(EmptyView()))
            XCTAssertTrue(panel.canBecomeKey)
            XCTAssertTrue(panel.canBecomeMain)
            XCTAssertEqual(panel.frame, screen.frame)
            XCTAssertTrue(panel.collectionBehavior.contains(.stationary))
            XCTAssertTrue(panel.collectionBehavior.contains(.ignoresCycle))
        }
    }

    @MainActor
    func testSettingsWindowUsesNativePreferenceToolbarAndNoVisualEffectBlur() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrasslookSettingsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tempURL = tempDir.appendingPathComponent("config.json")
        let coordinator = GrasslookCoordinator(configStore: GrasslookConfigStore(fileURL: tempURL))
        defer { coordinator.stop() }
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
        defer { coordinator.stop() }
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

        // Signed-out locked menu baseline
        let idleStore = GrasslookConfigStore(fileURL: tempDir.appendingPathComponent("menu-idle.json"))
        let idleCoordinator = GrasslookCoordinator(configStore: idleStore)
        defer { idleCoordinator.stop() }
        XCTAssertFalse(idleCoordinator.isFocusSessionActive)

        let lockedHosting = NSHostingView(
            rootView: GrasslookMenuContent(coordinator: idleCoordinator, isSignedInOverride: false)
        )
        lockedHosting.frame = NSRect(x: 0, y: 0, width: 290, height: 500)
        lockedHosting.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(lockedHosting.fittingSize.width, 0)
        XCTAssertGreaterThan(lockedHosting.fittingSize.height, 0)

        // Signed-in idle focus session (mounts activeMenuContent)
        let idleHosting = NSHostingView(
            rootView: GrasslookMenuContent(coordinator: idleCoordinator, isSignedInOverride: true)
        )
        idleHosting.frame = NSRect(x: 0, y: 0, width: 290, height: 500)
        idleHosting.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(idleHosting.fittingSize.width, 0)
        XCTAssertGreaterThan(idleHosting.fittingSize.height, lockedHosting.fittingSize.height)
        XCTAssertFalse(containsVisualEffectView(in: idleHosting))

        // Signed-in active focus session (mounts activeMenuContent + active focusSessionSection)
        let activeStore = GrasslookConfigStore(fileURL: tempDir.appendingPathComponent("menu-active.json"))
        let activeCoordinator = GrasslookCoordinator(configStore: activeStore)
        defer { activeCoordinator.stop() }
        activeCoordinator.startFocusSession(duration: 1500)
        XCTAssertTrue(activeCoordinator.isFocusSessionActive)

        let activeHosting = NSHostingView(
            rootView: GrasslookMenuContent(coordinator: activeCoordinator, isSignedInOverride: true)
        )
        activeHosting.frame = NSRect(x: 0, y: 0, width: 290, height: 500)
        activeHosting.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(activeHosting.fittingSize.width, 0)
        XCTAssertGreaterThan(activeHosting.fittingSize.height, lockedHosting.fittingSize.height)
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

    @MainActor
    func testOverlayBreakGlassFailureDoesNotDismissAndBreakSuppressesFriction() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "Requires at least one display")

        let controller = OverlayWindowController()
        defer { controller.dismissOverlays() }

        var allowBreakGlass = false
        let frictionPresented = controller.presentFrictionOverlay(
            appName: "Distraction",
            domainName: nil,
            duration: 5.0,
            isStrictCurfew: true,
            canUseBreakGlass: true,
            onProceed: {},
            onBreakGlass: { _ in allowBreakGlass },
            onCloseApp: {}
        )
        XCTAssertTrue(frictionPresented)
        XCTAssertEqual(controller.activeOverlayKind, .friction)
        XCTAssertTrue(controller.isShowingOverlay)

        // Failed break-glass must NOT dismiss overlays
        XCTAssertEqual(controller.activeBreakGlassHandler?("nope"), false)
        XCTAssertEqual(controller.activeOverlayKind, .friction)
        XCTAssertTrue(controller.isShowingOverlay)

        // dismissBreakOverlay() must NOT dismiss an active friction overlay
        controller.dismissBreakOverlay()
        XCTAssertEqual(controller.activeOverlayKind, .friction)
        XCTAssertTrue(controller.isShowingOverlay)

        // Successful break-glass DOES dismiss overlays
        allowBreakGlass = true
        XCTAssertEqual(controller.activeBreakGlassHandler?("deploy hotfix"), true)
        XCTAssertEqual(controller.activeOverlayKind, .none)
        XCTAssertFalse(controller.isShowingOverlay)

        // Active break overlay suppresses friction overlays without dismissing the break
        let scheduler = BreakScheduler(smartPauseEnabled: false)
        scheduler.triggerBreakNow(type: .micro)
        controller.presentBreakOverlay(
            scheduler: scheduler,
            type: .micro,
            duration: 20,
            onSkip: {},
            onPostpone: {}
        )
        XCTAssertEqual(controller.activeOverlayKind, .breakOverlay)

        let suppressed = controller.presentFrictionOverlay(
            appName: "Distraction",
            domainName: nil,
            duration: 5.0,
            onProceed: {},
            onCloseApp: {}
        )
        XCTAssertFalse(suppressed)
        XCTAssertEqual(controller.activeOverlayKind, .breakOverlay)
        XCTAssertTrue(controller.isShowingOverlay)

        controller.dismissBreakOverlay()
        XCTAssertEqual(controller.activeOverlayKind, .none)
        XCTAssertFalse(controller.isShowingOverlay)
    }

    @MainActor
    func testCoordinatorBreakPreemptsFrictionAndSuppressesDuringBreak() async throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "Requires at least one display")

        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let rule = TargetRule(
            name: "Distraction",
            kind: .application(bundleIdentifier: "com.example.distraction"),
            delayDuration: 5.0
        )
        let store = GrasslookConfigStore(fileURL: tempDir.appendingPathComponent("collision.json"))
        var config = GrasslookConfig()
        config.targetRules = [rule]
        config.isSoundEnabled = false
        try store.save(config)

        let stubApp = OverlayTestStubApplication(
            bundleIdentifier: "com.example.distraction",
            localizedName: "Distraction",
            processIdentifier: 4242
        )
        let engine = AppInterceptionEngine(
            rules: [rule],
            frontmostPIDProvider: { 4242 }
        )
        let scheduler = BreakScheduler(smartPauseEnabled: false)
        let coordinator = GrasslookCoordinator(
            configStore: store,
            scheduler: scheduler,
            interception: engine
        )
        defer { coordinator.stop() }

        engine.startMonitoring()

        // 1. Friction triggers and displays friction overlay
        await engine.evaluateApplication(stubApp)
        XCTAssertNotNil(engine.activeIntervention)
        XCTAssertEqual(coordinator.overlays.activeOverlayKind, .friction)

        // 2. Break preempts friction and clears activeIntervention
        scheduler.triggerBreakNow(type: .micro)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(coordinator.overlays.activeOverlayKind, .breakOverlay)
        XCTAssertNil(engine.activeIntervention)

        // 3. New friction triggered during active break is suppressed and clears activeIntervention
        await engine.evaluateApplication(stubApp)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(coordinator.overlays.activeOverlayKind, .breakOverlay)
        XCTAssertNil(engine.activeIntervention)

        // 4. Skipping break dismisses the break overlay
        scheduler.skipCurrentBreak()
        XCTAssertEqual(coordinator.overlays.activeOverlayKind, .none)
    }

    @MainActor
    func testDelaysSettingsPaneNormalizesWebsitePatterns() {
        XCTAssertEqual(
            DelaysSettingsPane.normalizedWebsitePattern("https://docs.google.com/document/d/123?tab=t.0"),
            "docs.google.com"
        )
        XCTAssertEqual(
            DelaysSettingsPane.normalizedWebsitePattern("  HTTP://X.COM./home  "),
            "x.com"
        )
        XCTAssertEqual(
            DelaysSettingsPane.normalizedWebsitePattern("*.Sub.Example.COM."),
            "*.sub.example.com"
        )
        XCTAssertNil(DelaysSettingsPane.normalizedWebsitePattern("   "))
        XCTAssertNil(DelaysSettingsPane.normalizedWebsitePattern("https://"))
        XCTAssertNil(DelaysSettingsPane.normalizedWebsitePattern("..."))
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

private final class OverlayTestStubApplication: NSRunningApplication, @unchecked Sendable {
    private let stubBundleIdentifier: String
    private let stubLocalizedName: String
    private let stubProcessIdentifier: pid_t

    init(bundleIdentifier: String, localizedName: String, processIdentifier: pid_t) {
        self.stubBundleIdentifier = bundleIdentifier
        self.stubLocalizedName = localizedName
        self.stubProcessIdentifier = processIdentifier
        super.init()
    }

    override var bundleIdentifier: String? { stubBundleIdentifier }
    override var localizedName: String? { stubLocalizedName }
    override var processIdentifier: pid_t { stubProcessIdentifier }
    override func hide() -> Bool { true }
}
