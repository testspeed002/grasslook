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
        XCTAssertEqual(window.title, SettingsTab.breaks.title)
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

        controller.selectTab(.friction, animated: false)
        let newFrame = window.frame

        XCTAssertEqual(window.title, SettingsTab.friction.title)
        XCTAssertEqual(window.toolbar?.selectedItemIdentifier, SettingsTab.friction.toolbarItemIdentifier)
        XCTAssertLessThanOrEqual(abs(newFrame.maxY - oldFrame.maxY), 1.0)
        XCTAssertEqual(newFrame.height, oldFrame.height, accuracy: 1.0)
    }

    @MainActor
    func testMenuBarTitleVisibilityStates() throws {
        let now = try XCTUnwrap(
            Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 14, minute: 0))
        )
        var shownConfig = GrasslookConfig()
        shownConfig.showMenuBarCountdown = true
        shownConfig.focusSchedule = FocusScheduleConfig(isEnabled: false)

        let countingDown = GrasslookStatus.resolve(
            breakState: .countingDown(secondsRemaining: 250, nextType: .micro),
            config: shownConfig,
            focusEndsAt: nil,
            now: now,
            health: .healthy
        )
        XCTAssertEqual(countingDown.menuBarTitle, "5m")

        let paused = GrasslookStatus.resolve(
            breakState: .paused(reason: .userManuallyPaused(until: nil)),
            config: shownConfig,
            focusEndsAt: nil,
            now: now,
            health: .healthy
        )
        XCTAssertEqual(paused.menuBarTitle, "Paused")

        let inBreak = GrasslookStatus.resolve(
            breakState: .inBreak(type: .micro, secondsRemaining: 20),
            config: shownConfig,
            focusEndsAt: nil,
            now: now,
            health: .healthy
        )
        XCTAssertEqual(inBreak.menuBarTitle, "Break")

        let idle = GrasslookStatus.resolve(
            breakState: .idle,
            config: shownConfig,
            focusEndsAt: nil,
            now: now,
            health: .healthy
        )
        XCTAssertNil(idle.menuBarTitle)

        let focus = GrasslookStatus.resolve(
            breakState: .countingDown(secondsRemaining: 250, nextType: .micro),
            config: shownConfig,
            focusEndsAt: now.addingTimeInterval(1500),
            now: now,
            health: .healthy
        )
        XCTAssertEqual(focus.menuBarTitle, "Focus 25m")

        var curfewConfig = shownConfig
        curfewConfig.focusSchedule = FocusScheduleConfig(isEnabled: true, strictness: .curfewStrict)
        let curfewNow = try XCTUnwrap(
            Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 23, minute: 45))
        )
        let curfew = GrasslookStatus.resolve(
            breakState: .countingDown(secondsRemaining: 250, nextType: .micro),
            config: curfewConfig,
            focusEndsAt: nil,
            now: curfewNow,
            health: .healthy
        )
        XCTAssertEqual(curfew.menuBarTitle, "5m")

        var hiddenConfig = shownConfig
        hiddenConfig.showMenuBarCountdown = false
        for (state, focusEndsAt) in [
            (BreakState.countingDown(secondsRemaining: 250, nextType: .micro), nil as Date?),
            (.paused(reason: .idleAwayFromKeyboard), nil),
            (.inBreak(type: .micro, secondsRemaining: 20), nil),
            (.idle, nil),
            (.countingDown(secondsRemaining: 250, nextType: .micro), now.addingTimeInterval(1500))
        ] {
            let hidden = GrasslookStatus.resolve(
                breakState: state,
                config: hiddenConfig,
                focusEndsAt: focusEndsAt,
                now: now,
                health: .healthy
            )
            XCTAssertNil(hidden.menuBarTitle)
        }
    }

    @MainActor
    func testSettingsWindowSwitchesAllThreeTabsWithoutTouchingDefaultConfig() throws {
        XCTAssertEqual(SettingsTab.allCases, [.breaks, .friction, .system])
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
            XCTAssertEqual(contentView.fittingSize.width, SettingsWindowController.paneWidth, accuracy: 1.0)
            XCTAssertEqual(contentView.fittingSize.height, SettingsWindowController.paneHeight, accuracy: 1.0)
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
            XCTAssertEqual(fittingSize.width, SettingsWindowController.paneWidth, accuracy: 1.0)
            XCTAssertEqual(fittingSize.height, SettingsWindowController.paneHeight, accuracy: 1.0)
            heights[mode] = fittingSize.height
        }

        if let blocklistHeight = heights[.blocklist], let allowlistHeight = heights[.allowlistDuringFocus] {
            XCTAssertEqual(allowlistHeight, blocklistHeight, accuracy: 1.0)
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
            rootView: GrasslookMenuView(coordinator: idleCoordinator, isSignedInOverride: false)
        )
        lockedHosting.frame = NSRect(x: 0, y: 0, width: 290, height: 500)
        lockedHosting.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(lockedHosting.fittingSize.width, 0)
        XCTAssertGreaterThan(lockedHosting.fittingSize.height, 0)

        // Signed-in idle focus session (mounts activeMenuContent)
        let idleHosting = NSHostingView(
            rootView: GrasslookMenuView(coordinator: idleCoordinator, isSignedInOverride: true)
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
            rootView: GrasslookMenuView(coordinator: activeCoordinator, isSignedInOverride: true)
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

    func testSettingsTabCLIAliases() {
        XCTAssertEqual(SettingsTab(cliName: "breaks"), .breaks)
        XCTAssertEqual(SettingsTab(cliName: "sound"), .breaks)
        XCTAssertEqual(SettingsTab(cliName: "sensory"), .breaks)
        XCTAssertEqual(SettingsTab(cliName: "delays"), .friction)
        XCTAssertEqual(SettingsTab(cliName: "friction"), .friction)
        XCTAssertEqual(SettingsTab(cliName: "stats"), .system)
        XCTAssertEqual(SettingsTab(cliName: "statistics"), .system)
        XCTAssertEqual(SettingsTab(cliName: "permissions"), .system)
        XCTAssertEqual(SettingsTab(cliName: "system"), .system)
        XCTAssertNil(SettingsTab(cliName: "unknown"))
    }

    @MainActor
    func testOverlayBreakAndFrictionPanelConfiguration() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "Requires at least one display")

        let controller = OverlayWindowController()
        defer { controller.dismissOverlays() }

        let scheduler = BreakScheduler(smartPauseEnabled: false)
        scheduler.triggerBreakNow(type: .micro)
        controller.presentBreakOverlay(
            scheduler: scheduler,
            type: .micro,
            duration: 20,
            onSkip: {},
            onPostpone: {}
        )

        XCTAssertEqual(controller.currentOverlayPanels.count, NSScreen.screens.count)
        XCTAssertEqual(OverlayWindowController.breakFadeInDuration, 1.1, accuracy: 0.01)
        let primaryPanel = try XCTUnwrap(controller.currentOverlayPanels.first)
        XCTAssertEqual(primaryPanel.level, .screenSaver)
        XCTAssertEqual(primaryPanel.alphaValue, 1.0, accuracy: 0.01)
        XCTAssertFalse(primaryPanel.isOpaque)
        XCTAssertEqual(primaryPanel.backgroundColor, .clear)
        let primaryContent = try XCTUnwrap(primaryPanel.contentView)
        primaryContent.layoutSubtreeIfNeeded()
        XCTAssertEqual(
            containsVisualEffectView(in: primaryContent),
            !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        )
        for panel in controller.currentOverlayPanels.dropFirst() {
            XCTAssertEqual(panel.level, .screenSaver)
            XCTAssertTrue(panel.isOpaque)
            if let contentView = panel.contentView {
                XCTAssertFalse(containsVisualEffectView(in: contentView))
            }
        }

        controller.dismissBreakOverlay()

        let presented = controller.presentFrictionOverlay(
            appName: "Distraction",
            domainName: nil,
            duration: 5.0,
            onProceed: {},
            onCloseApp: {}
        )
        XCTAssertTrue(presented)
        XCTAssertEqual(controller.currentOverlayPanels.count, 1)
        let frictionPanel = try XCTUnwrap(controller.currentOverlayPanels.first)
        XCTAssertEqual(frictionPanel.level, .floating)
        XCTAssertFalse(frictionPanel.isOpaque)
        XCTAssertLessThanOrEqual(frictionPanel.frame.width, 480)
        XCTAssertLessThanOrEqual(frictionPanel.frame.height, 560)
    }

    @MainActor
    func testOnboardingViewWrapsTextWithoutTruncation() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tempURL = tempDir.appendingPathComponent("onboarding-test.json")
        let coordinator = GrasslookCoordinator(configStore: GrasslookConfigStore(fileURL: tempURL))
        defer { coordinator.stop() }

        let controller = OnboardingWindowController()
        let window = controller.makeOnboardingWindow(coordinator: coordinator)
        window.layoutIfNeeded()

        let contentView = try XCTUnwrap(window.contentView)
        XCTAssertEqual(contentView.frame.width, 480, accuracy: 1.0)
        XCTAssertGreaterThanOrEqual(contentView.frame.height, 225)
        XCTAssertEqual(contentView.frame.height, contentView.fittingSize.height, accuracy: 1.0)

        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: window))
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
