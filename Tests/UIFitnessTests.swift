import AppKit
import XCTest
@testable import Grasslook

final class UIFitnessTests: XCTestCase {
    func testStatusResolveTruthMatrixAcrossStatesContextsAndHealth() throws {
        let calendar = Calendar.current
        let baseDate = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 14, minute: 0)))
        let windDownDate = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 23, minute: 10)))
        let curfewDate = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 23, minute: 45)))

        let breakStates: [BreakState] = [
            .idle,
            .countingDown(secondsRemaining: 420, nextType: .micro),
            .countingDown(secondsRemaining: 900, nextType: .long),
            .breakDue(type: .micro),
            .inBreak(type: .micro, secondsRemaining: 15),
            .inBreak(type: .long, secondsRemaining: 180),
            .paused(reason: .userManuallyPaused(until: nil)),
            .paused(reason: .idleAwayFromKeyboard),
            .paused(reason: .presentationOrVideoCall)
        ]

        let contexts: [(name: String, schedule: FocusScheduleConfig, focusEndsAt: Date?, now: Date)] = [
            ("daytime", FocusScheduleConfig(isEnabled: false), nil, baseDate),
            ("windDown", FocusScheduleConfig(isEnabled: true, strictness: .gentle), nil, windDownDate),
            ("curfew", FocusScheduleConfig(isEnabled: true, strictness: .gentle), nil, curfewDate),
            ("strictCurfew", FocusScheduleConfig(isEnabled: true, strictness: .curfewStrict), nil, curfewDate),
            ("focus", FocusScheduleConfig(isEnabled: false), baseDate.addingTimeInterval(1500), baseDate)
        ]

        let healthStates: [GrasslookStatus.CapabilityHealth] = [
            .healthy,
            GrasslookStatus.CapabilityHealth(
                accessibilityTrusted: false,
                automationBlockedBrowsers: ["Safari"],
                notificationsAuthorized: false
            )
        ]

        for state in breakStates {
            for context in contexts {
                for health in healthStates {
                    var config = GrasslookConfig()
                    config.focusSchedule = context.schedule
                    let status = GrasslookStatus.resolve(
                        breakState: state,
                        config: config,
                        focusEndsAt: context.focusEndsAt,
                        now: context.now,
                        health: health
                    )

                    let isCurfew = config.focusSchedule.isCurfewActive(at: context.now)
                    let isStrict = config.focusSchedule.isStrictCurfewActive(at: context.now)
                    if isCurfew || isStrict {
                        XCTAssertNotEqual(status.menuBarTitle, "Active", "Context \(context.name) rendered Active menuBarTitle")
                        XCTAssertNotEqual(status.statusHeadline, "Active", "Context \(context.name) rendered Active headline")
                    }

                    if case .paused = state {
                        XCTAssertNil(status.nextBreakMinutes)
                        XCTAssertEqual(status.menuBarTitle, "Paused")
                    }

                    if health.needsAttention, case .inBreak = status.mode {
                        XCTAssertNotEqual(status.menuBarSymbol, "exclamationmark.triangle")
                    } else if health.needsAttention {
                        XCTAssertEqual(status.menuBarSymbol, "exclamationmark.triangle")
                    }
                }
            }
        }
    }

    func testGrasslookAppMenuBarExtraHasNoTimelineView() throws {
        let appURL = repoRootURL().appendingPathComponent("Sources/GrasslookApp/GrasslookApp.swift")
        let source = try String(contentsOf: appURL, encoding: .utf8)
        XCTAssertTrue(source.contains("MenuBarExtra"))
        XCTAssertFalse(source.contains("TimelineView"))
    }

    func testUIAndAppSourceFilesStayUnder500Lines() throws {
        let root = repoRootURL()
        let paths = [
            "Sources/GrasslookApp/GrasslookStatus.swift",
            "Sources/GrasslookApp/GrasslookMenuView.swift",
            "Sources/GrasslookApp/GrasslookCoordinator.swift",
            "Sources/GrasslookApp/GrasslookApp.swift",
            "Sources/UI/Onboarding/OnboardingView.swift",
            "Sources/UI/Publik/PublikGateWindowController.swift",
            "Sources/UI/Settings/SettingsTab.swift",
            "Sources/UI/Settings/SettingsWindowController.swift",
            "Sources/UI/Settings/BreaksSettingsPane.swift",
            "Sources/UI/Settings/DelaysSettingsPane.swift",
            "Sources/UI/Settings/TargetRuleListBox.swift",
            "Sources/UI/Settings/StatsAndPermissionsPane.swift",
            "Sources/UI/Overlays/OverlayWindowController.swift",
            "Sources/UI/Overlays/OverlaySession.swift",
            "Sources/UI/Overlays/BreakOverlayView.swift",
            "Sources/UI/Overlays/BreathingBubbleView.swift",
            "Sources/UI/Overlays/BreakGlassSection.swift",
            "Sources/UI/Theme/ForestTheme.swift",
            "Sources/UI/Theme/GlassSurface.swift",
            "Sources/UI/Sensory/AudioFeedbackManager.swift"
        ]

        for relativePath in paths {
            let fileURL = root.appendingPathComponent(relativePath)
            let contents = try String(contentsOf: fileURL, encoding: .utf8)
            let lineCount = contents.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count - (contents.hasSuffix("\n") ? 1 : 0)
            XCTAssertLessThanOrEqual(lineCount, 500, "\(relativePath) exceeded 500 LOC (\(lineCount))")
        }
    }

    @MainActor
    func testStatusStoreCoalescesSubMinuteTicksWhenPopoverClosed() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = GrasslookConfigStore(fileURL: tempDir.appendingPathComponent("coalesce.json"))
        let scheduler = BreakScheduler(
            microInterval: 1200,
            microDuration: 20,
            longInterval: 3600,
            longDuration: 300,
            smartPauseEnabled: false
        )
        let coordinator = GrasslookCoordinator(configStore: store, scheduler: scheduler)
        defer { coordinator.stop() }

        coordinator.statusStore.isPopoverVisible = false
        let initialCount = coordinator.statusStore.menuSummaryUpdateCount

        for _ in 0..<120 {
            scheduler.tick(delta: 1.0)
            coordinator.refreshStatus()
        }

        let deltaUpdates = coordinator.statusStore.menuSummaryUpdateCount - initialCount
        XCTAssertLessThanOrEqual(deltaUpdates, 3)
    }

    @MainActor
    func testAppInterceptionEngineDoesNotStartBrowserPollingForNonBrowser() async {
        let stubApp = FitnessStubApplication(
            bundleIdentifier: "com.apple.TextEdit",
            localizedName: "TextEdit",
            processIdentifier: 7373
        )
        let engine = AppInterceptionEngine(
            rules: [],
            browserMonitor: MockBrowserMonitor(),
            frontmostPIDProvider: { 7373 }
        )
        defer { engine.stopMonitoring() }

        engine.startMonitoring()
        await engine.handleActivatedApplication(stubApp)

        XCTAssertFalse(engine.isBrowserPollingActive)
    }

    @MainActor
    func testPermissionHealthMonitorRefreshesOnlyOnExplicitDemand() async throws {
        let monitor = PermissionHealthMonitor(
            initialHealth: .healthy,
            trustChecker: { true },
            automationChecker: { _ in [] },
            notificationChecker: { true }
        )

        XCTAssertEqual(monitor.refreshCount, 0)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(monitor.refreshCount, 0)

        await monitor.refreshNow()
        XCTAssertEqual(monitor.refreshCount, 1)
    }

    @MainActor
    func testOverlayLifecycleAndScreenHotPlugPreservesFrictionSession() async throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "Requires at least one display")

        let controller = OverlayWindowController()
        defer { controller.dismissOverlays() }

        let presented = controller.presentFrictionOverlay(
            appName: "Distraction",
            domainName: nil,
            duration: 12.0,
            canUseBreakGlass: true,
            onProceed: {},
            onBreakGlass: { _ in true },
            onCloseApp: {}
        )
        XCTAssertTrue(presented)
        XCTAssertEqual(controller.currentOverlayPanels.count, 1)
        let panel = try XCTUnwrap(controller.currentOverlayPanels.first)
        XCTAssertEqual(panel.level, .floating)

        let session = try XCTUnwrap(controller.activeSession)
        session.breakGlassNote = "urgent deploy"
        let remainingBeforeHotPlug = session.timeRemaining

        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertTrue(controller.activeSession === session)
        XCTAssertEqual(session.timeRemaining, remainingBeforeHotPlug, accuracy: 0.01)
        XCTAssertEqual(session.breakGlassNote, "urgent deploy")

        controller.dismissOverlays()
        XCTAssertNil(controller.activeSession)
        XCTAssertNil(panel.contentView)
        XCTAssertTrue(controller.currentOverlayPanels.isEmpty)
    }

    @MainActor
    func testSettingsWindowWillCloseReleasesRetainedWindow() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = GrasslookConfigStore(fileURL: tempDir.appendingPathComponent("settings-ram.json"))
        let coordinator = GrasslookCoordinator(configStore: store)
        defer { coordinator.stop() }

        let controller = SettingsWindowController()
        let window = controller.makeSettingsWindow(coordinator: coordinator, initialTab: .breaks)
        XCTAssertTrue(controller.hasRetainedWindow)

        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: window))
        XCTAssertFalse(controller.hasRetainedWindow)
    }

    private func repoRootURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func makeTempDirectory() throws -> URL {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrasslookFitnessTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        return tempDir
    }
}

private final class FitnessStubApplication: NSRunningApplication, @unchecked Sendable {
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
