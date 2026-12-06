// Unit tests for TargetRule matching, CooldownManager, BrowserMonitor, and AppInterceptionEngine.

import XCTest
@testable import Grasslook

final class MockTimeProvider: @unchecked Sendable {
    private var now: Date
    private let lock = NSLock()

    init(initialDate: Date = Date(timeIntervalSince1970: 1000)) {
        self.now = initialDate
    }

    func currentDate() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return now
    }

    func advance(by seconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        now = now.addingTimeInterval(seconds)
    }
}

@MainActor
final class InterceptionTests: XCTestCase {

    func testTargetRuleAppMatching() {
        let rule = TargetRule(
            name: "Discord",
            kind: .application(bundleIdentifier: "com.hnc.Discord")
        )

        XCTAssertTrue(rule.matches(bundleIdentifier: "com.hnc.Discord"))
        XCTAssertTrue(rule.matches(bundleIdentifier: "COM.HNC.DISCORD"))
        XCTAssertFalse(rule.matches(bundleIdentifier: "com.tinyspeck.slackmacgap"))
    }

    func testTargetRuleDomainMatching() {
        let rule = TargetRule(
            name: "Twitter / X",
            kind: .website(domainPattern: "x.com")
        )

        XCTAssertTrue(rule.matches(host: "x.com"))
        XCTAssertTrue(rule.matches(host: "mobile.x.com"))
        XCTAssertTrue(rule.matches(url: URL(string: "https://x.com/home")!))
        XCTAssertTrue(rule.matches(url: URL(string: "https://sub.x.com/user/123")!))

        XCTAssertFalse(rule.matches(host: "notx.com"))
        XCTAssertFalse(rule.matches(host: "google.com"))
    }

    func testTargetRuleWildcardMatching() {
        let rule = TargetRule(
            name: "Reddit",
            kind: .website(domainPattern: "*.reddit.com")
        )

        XCTAssertTrue(rule.matches(host: "reddit.com"))
        XCTAssertTrue(rule.matches(host: "old.reddit.com"))
        XCTAssertTrue(rule.matches(host: "www.reddit.com"))
        XCTAssertFalse(rule.matches(host: "fakereddit.com"))
    }

    func testCooldownManagerExpiry() {
        let timeProvider = MockTimeProvider(initialDate: Date(timeIntervalSince1970: 1000))
        let cooldownManager = CooldownManager(dateProvider: { timeProvider.currentDate() })

        let rule = TargetRule(
            name: "Test Site",
            kind: .website(domainPattern: "distracting.com"),
            cooldownDuration: 60.0
        )

        XCTAssertFalse(cooldownManager.isUnderCooldown(for: rule))

        cooldownManager.recordMindfulPass(for: rule)
        XCTAssertTrue(cooldownManager.isUnderCooldown(for: rule))
        XCTAssertEqual(cooldownManager.remainingCooldown(for: rule), 60.0)

        timeProvider.advance(by: 30.0)
        XCTAssertTrue(cooldownManager.isUnderCooldown(for: rule))
        XCTAssertEqual(cooldownManager.remainingCooldown(for: rule), 30.0)

        timeProvider.advance(by: 31.0)
        XCTAssertFalse(cooldownManager.isUnderCooldown(for: rule))
        XCTAssertNil(cooldownManager.remainingCooldown(for: rule))
    }

    func testUniversalBrowserBundleIdentifiers() async {
        let monitor = BrowserMonitor()

        let safari = await monitor.isSupportedBrowser(bundleIdentifier: "com.apple.Safari")
        let chrome = await monitor.isSupportedBrowser(bundleIdentifier: "com.google.Chrome")
        let arc = await monitor.isSupportedBrowser(bundleIdentifier: "company.thebrowser.Browser")
        let helium = await monitor.isSupportedBrowser(bundleIdentifier: "com.koush.helium")
        let dia = await monitor.isSupportedBrowser(bundleIdentifier: "com.dia.browser")
        let blanc = await monitor.isSupportedBrowser(bundleIdentifier: "com.blanc.browser")
        let orion = await monitor.isSupportedBrowser(bundleIdentifier: "com.kagi.kagimacOS")
        let zen = await monitor.isSupportedBrowser(bundleIdentifier: "app.zen-browser.zen")
        let vivaldi = await monitor.isSupportedBrowser(bundleIdentifier: "com.vivaldi.Vivaldi")
        let firefox = await monitor.isSupportedBrowser(bundleIdentifier: "org.mozilla.firefox")

        XCTAssertTrue(safari)
        XCTAssertTrue(chrome)
        XCTAssertTrue(arc)
        XCTAssertTrue(helium)
        XCTAssertTrue(dia)
        XCTAssertTrue(blanc)
        XCTAssertTrue(orion)
        XCTAssertTrue(zen)
        XCTAssertTrue(vivaldi)
        XCTAssertTrue(firefox)

        let customBefore = await monitor.isSupportedBrowser(bundleIdentifier: "com.custom.nicheapp")
        XCTAssertFalse(customBefore)
        await monitor.registerCustomBrowser(bundleIdentifier: "com.custom.nicheapp")
        let customAfter = await monitor.isSupportedBrowser(bundleIdentifier: "com.custom.nicheapp")
        XCTAssertTrue(customAfter)
    }

    func testCooldownManagerClearAll() {
        let cooldownManager = CooldownManager()
        let rule = TargetRule(
            name: "Test Site",
            kind: .website(domainPattern: "distracting.com"),
            cooldownDuration: 600.0
        )

        cooldownManager.recordMindfulPass(for: rule)
        XCTAssertTrue(cooldownManager.isUnderCooldown(for: rule))

        cooldownManager.clearAll()
        XCTAssertFalse(cooldownManager.isUnderCooldown(for: rule))
        XCTAssertNil(cooldownManager.remainingCooldown(for: rule))
    }

    func testTargetRuleMatchesVariousURLFormats() {
        let rule = TargetRule(
            name: "YouTube",
            kind: .website(domainPattern: "youtube.com")
        )

        XCTAssertTrue(rule.matches(url: URL(string: "https://www.youtube.com/watch?v=123")!))
        XCTAssertTrue(rule.matches(url: URL(string: "http://youtube.com/feed")!))
        XCTAssertTrue(rule.matches(url: URL(string: "https://m.youtube.com/")!))
        XCTAssertFalse(rule.matches(url: URL(string: "https://notyoutube.com")!))
    }

    func testDismissInterventionWebsiteRoutesThroughEnforceBlock() async {
        let mockBrowser = MockBrowserMonitor(mockResult: .closedTabViaAppleScript)
        let engine = AppInterceptionEngine(
            rules: [TargetRule(name: "X", kind: .website(domainPattern: "x.com"))],
            browserMonitor: mockBrowser
        )
        engine.browserEnforcementAction = .closeTab
        engine.sendCmdWToNonScriptableBrowsers = true

        let app = NSRunningApplication.current
        let targetURL = URL(string: "https://x.com/home")!
        let intervention = AppInterceptionEngine.ActiveIntervention(
            rule: TargetRule(name: "X", kind: .website(domainPattern: "x.com")),
            application: app,
            targetURL: targetURL
        )

        XCTAssertFalse(mockBrowser.didCallEnforceBlock)
        let result = await engine.enforceDismissal(for: intervention)
        XCTAssertTrue(mockBrowser.didCallEnforceBlock)
        XCTAssertEqual(result, .closedTabViaAppleScript)
        XCTAssertEqual(mockBrowser.lastEnforcedOptions?.action, .closeTab)
        XCTAssertEqual(mockBrowser.lastEnforcedOptions?.sendCmdWToNonScriptable, true)
        XCTAssertEqual(mockBrowser.lastEnforcedOptions?.blockedURL, targetURL)
    }

    func testPollActiveBrowserOnceRedirectsWebsiteDirectlyWithoutOverlay() async {
        let app = NSRunningApplication.current
        let bundleId = app.bundleIdentifier ?? "com.apple.dt.xctest"
        let blockedURL = URL(string: "https://x.com/home")!
        let shieldURL = URL(fileURLWithPath: "/tmp/shield.html")
        let mockBrowser = MockBrowserMonitor(
            mockURL: blockedURL,
            supportedBundleIds: [bundleId],
            mockResult: .redirectedToShield(shieldURL)
        )

        var recordedEvents: [WebsiteBlockEvent] = []
        var triggeredOverlay = false

        let engine = AppInterceptionEngine(
            rules: [TargetRule(name: "X", kind: .website(domainPattern: "x.com"))],
            browserMonitor: mockBrowser,
            frontmostPIDProvider: { app.processIdentifier }
        )
        engine.onInterventionTriggered = { _ in triggeredOverlay = true }
        engine.onWebsiteEvent = { recordedEvents.append($0) }
        engine.startMonitoring()
        defer { engine.stopMonitoring() }

        await engine.pollActiveBrowserOnce(for: app)

        XCTAssertNil(engine.activeIntervention)
        XCTAssertFalse(triggeredOverlay)
        XCTAssertTrue(mockBrowser.didCallEnforceBlock)
        XCTAssertEqual(mockBrowser.lastEnforcedOptions?.blockedURL, blockedURL)
        XCTAssertEqual(mockBrowser.lastEnforcedOptions?.shieldPolicy, .allowContinue)
        XCTAssertEqual(recordedEvents.count, 1)
    }

    func testDesktopAppRuleStillTriggersOverlayIntervention() async {
        let app = StubRunningApplication(
            bundleIdentifier: "com.example.testapp",
            localizedName: "TestApp",
            processIdentifier: 41_999
        )
        var triggeredOverlay = false

        let engine = AppInterceptionEngine(
            rules: [TargetRule(name: "TestApp", kind: .application(bundleIdentifier: "com.example.testapp"))],
            frontmostPIDProvider: { app.processIdentifier }
        )
        engine.onInterventionTriggered = { _ in triggeredOverlay = true }
        engine.startMonitoring()
        defer { engine.stopMonitoring() }

        await engine.evaluateApplication(app)

        XCTAssertTrue(triggeredOverlay)
        XCTAssertEqual(engine.activeIntervention?.rule.name, "TestApp")
        XCTAssertNil(engine.activeIntervention?.targetURL)
    }

    func testBlockRulesExemptGrasslookAndSystemPreferences() async {
        let grasslookApp = StubRunningApplication(
            bundleIdentifier: "com.grasslook.app",
            localizedName: "Grasslook",
            processIdentifier: 41_997
        )
        let systemPrefsApp = StubRunningApplication(
            bundleIdentifier: "com.apple.systempreferences",
            localizedName: "System Settings",
            processIdentifier: 41_998
        )
        let blockRules = [
            TargetRule(name: "Grasslook", kind: .application(bundleIdentifier: "com.grasslook.app")),
            TargetRule(name: "System Settings", kind: .application(bundleIdentifier: "com.apple.systempreferences"))
        ]

        XCTAssertNil(
            RuleMatcher.matchingApplicationRule(
                bundleId: "com.grasslook.app",
                localizedName: "Grasslook",
                mode: .blocklist,
                blockRules: blockRules,
                allowedRules: [],
                isFocusActive: false
            )
        )
        XCTAssertNil(
            RuleMatcher.matchingApplicationRule(
                bundleId: "com.apple.systempreferences",
                localizedName: "System Settings",
                mode: .blocklist,
                blockRules: blockRules,
                allowedRules: [],
                isFocusActive: false
            )
        )

        let frontmostPID = MainActorBox<pid_t>(grasslookApp.processIdentifier)
        let engine = AppInterceptionEngine(
            rules: blockRules,
            frontmostPIDProvider: { frontmostPID.value }
        )
        engine.startMonitoring()
        defer { engine.stopMonitoring() }

        await engine.evaluateApplication(grasslookApp)
        XCTAssertNil(engine.activeIntervention)

        frontmostPID.value = systemPrefsApp.processIdentifier
        await engine.evaluateApplication(systemPrefsApp)
        XCTAssertNil(engine.activeIntervention)
    }

    func testPollActiveBrowserOnceAbortsWhenFrontmostPIDMismatches() async {
        let app = NSRunningApplication.current
        let bundleId = app.bundleIdentifier ?? "com.apple.dt.xctest"
        let mockBrowser = MockBrowserMonitor(
            mockURL: URL(string: "https://x.com/home"),
            supportedBundleIds: [bundleId]
        )

        let mismatchedPID = app.processIdentifier + 999
        let engine = AppInterceptionEngine(
            rules: [TargetRule(name: "X", kind: .website(domainPattern: "x.com"))],
            browserMonitor: mockBrowser,
            frontmostPIDProvider: { mismatchedPID }
        )
        engine.startMonitoring()
        defer { engine.stopMonitoring() }

        await engine.pollActiveBrowserOnce(for: app)
        XCTAssertNil(engine.activeIntervention)
        XCTAssertFalse(mockBrowser.didCallEnforceBlock)
    }

    func testDeduplicationSuppressesRepeatedHostDuringWindowAndClearsOnHostChange() async throws {
        let app = NSRunningApplication.current
        let bundleId = app.bundleIdentifier ?? "com.apple.dt.xctest"
        let timeProvider = MockTimeProvider()
        let shieldURL = URL(fileURLWithPath: "/tmp/shield.html")
        let mockBrowser = MockBrowserMonitor(
            mockURL: URL(string: "https://x.com/home"),
            supportedBundleIds: [bundleId],
            mockResult: .redirectedToShield(shieldURL)
        )

        let xRule = TargetRule(name: "X", kind: .website(domainPattern: "x.com"))
        let engine = AppInterceptionEngine(
            rules: [
                xRule,
                TargetRule(name: "Reddit", kind: .website(domainPattern: "reddit.com"))
            ],
            browserMonitor: mockBrowser,
            frontmostPIDProvider: { app.processIdentifier },
            dateProvider: { timeProvider.currentDate() }
        )
        engine.startMonitoring()
        defer { engine.stopMonitoring() }

        await engine.pollActiveBrowserOnce(for: app)
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 1)

        // Within 2.5s suppression window on same (pid, host) -> suppressed without granting cooldown
        timeProvider.advance(by: 1.0)
        await engine.pollActiveBrowserOnce(for: app)
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 1)
        XCTAssertFalse(engine.cooldownManager.isUnderCooldown(for: xRule))

        // Host changes -> suppression cleared and new host enforces immediately
        mockBrowser.mockURL = URL(string: "https://reddit.com/r/swift")
        await engine.pollActiveBrowserOnce(for: app)
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 2)
        XCTAssertEqual(mockBrowser.lastEnforcedOptions?.blockedURL?.host, "reddit.com")
    }

    func testShieldContinueGrantsCooldownAndAvoidanceReshieldsOnReturn() async throws {
        let app = NSRunningApplication.current
        let bundleId = app.bundleIdentifier ?? "com.apple.dt.xctest"
        let timeProvider = MockTimeProvider()
        let blockedURL = try XCTUnwrap(URL(string: "https://x.com/home"))
        let shieldFile = Bundle.main.url(forResource: "shield", withExtension: "html")
            ?? URL(fileURLWithPath: "/tmp/Resources/shield.html")
        let unlockedShield = try XCTUnwrap(
            BrowserMonitor.buildShieldURL(blockedURL: blockedURL, ruleName: "X", shieldFileURL: shieldFile)
        )
        let rule = TargetRule(name: "X", kind: .website(domainPattern: "x.com"), delayDuration: 5.0, cooldownDuration: 300)

        let mockBrowser = MockBrowserMonitor(
            mockURL: blockedURL,
            supportedBundleIds: [bundleId],
            mockResult: .redirectedToShield(unlockedShield)
        )

        var events: [WebsiteBlockEvent] = []
        let engine = AppInterceptionEngine(
            rules: [rule],
            browserMonitor: mockBrowser,
            frontmostPIDProvider: { app.processIdentifier },
            dateProvider: { timeProvider.currentDate() }
        )
        engine.onWebsiteEvent = { events.append($0) }
        engine.startMonitoring()
        defer { engine.stopMonitoring() }

        // First visit redirects to shield
        await engine.pollActiveBrowserOnce(for: app)
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 1)
        XCTAssertFalse(engine.cooldownManager.isUnderCooldown(for: rule))

        // Browser renders shield.html -> user returns early at 1.0s (< 5.0s required delay) -> re-blocks, no cooldown, no avoided event
        mockBrowser.mockURL = unlockedShield
        await engine.pollActiveBrowserOnce(for: app)
        timeProvider.advance(by: 1.0)
        mockBrowser.mockURL = blockedURL
        await engine.pollActiveBrowserOnce(for: app)

        XCTAssertFalse(engine.cooldownManager.isUnderCooldown(for: rule))
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 2)
        guard case .redirected = events.last else {
            return XCTFail("Expected .redirected event when returning before required delay")
        }

        // Browser renders shield.html again -> user waits >= 5.0s -> clicks Continue -> returns to x.com
        mockBrowser.mockURL = unlockedShield
        await engine.pollActiveBrowserOnce(for: app)
        timeProvider.advance(by: 2.5)
        await engine.pollActiveBrowserOnce(for: app)
        timeProvider.advance(by: 2.5)
        mockBrowser.mockURL = blockedURL
        await engine.pollActiveBrowserOnce(for: app)

        XCTAssertTrue(engine.cooldownManager.isUnderCooldown(for: rule))
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 2)
        guard case .continuedFromShield = events.last else {
            return XCTFail("Expected .continuedFromShield event")
        }

        // After cooldown expires: redirect -> navigate away -> emits .avoidedFromShield & re-triggers on return
        timeProvider.advance(by: 301)
        mockBrowser.mockURL = blockedURL
        await engine.pollActiveBrowserOnce(for: app)
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 3)

        mockBrowser.mockURL = unlockedShield
        await engine.pollActiveBrowserOnce(for: app)
        timeProvider.advance(by: 1.0)
        mockBrowser.mockURL = try XCTUnwrap(URL(string: "https://example.com"))
        await engine.pollActiveBrowserOnce(for: app)

        guard case .avoidedFromShield = events.last else {
            return XCTFail("Expected .avoidedFromShield event")
        }
        XCTAssertFalse(engine.cooldownManager.isUnderCooldown(for: rule))

        mockBrowser.mockURL = blockedURL
        await engine.pollActiveBrowserOnce(for: app)
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 4)
    }

    func testLockedPoliciesBypassCooldownAndPreventContinuing() async throws {
        let app = NSRunningApplication.current
        let bundleId = app.bundleIdentifier ?? "com.apple.dt.xctest"
        let timeProvider = MockTimeProvider()
        let blockedURL = try XCTUnwrap(URL(string: "https://x.com/home"))
        let shieldFile = Bundle.main.url(forResource: "shield", withExtension: "html")
            ?? URL(fileURLWithPath: "/tmp/Resources/shield.html")
        let unlockedShield = try XCTUnwrap(
            BrowserMonitor.buildShieldURL(blockedURL: blockedURL, ruleName: "X", shieldFileURL: shieldFile)
        )
        let rule = TargetRule(name: "X", kind: .website(domainPattern: "x.com"), cooldownDuration: 600)

        let mockBrowser = MockBrowserMonitor(
            mockURL: blockedURL,
            supportedBundleIds: [bundleId],
            mockResult: .redirectedToShield(unlockedShield)
        )

        let activePolicy = MainActorBox<WebsiteShieldAccessPolicy>(.lockedByFocus)
        let engine = AppInterceptionEngine(
            rules: [rule],
            browserMonitor: mockBrowser,
            frontmostPIDProvider: { app.processIdentifier },
            dateProvider: { timeProvider.currentDate() }
        )
        engine.policyProvider = {
            InterceptionPolicySnapshot(shieldPolicy: activePolicy.value)
        }
        engine.cooldownManager.recordMindfulPass(for: rule)
        engine.startMonitoring()
        defer { engine.stopMonitoring() }

        // Even with active cooldown, lockedByFocus enforces redirect with locked policy
        await engine.pollActiveBrowserOnce(for: app)
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 1)
        XCTAssertEqual(mockBrowser.lastEnforcedOptions?.shieldPolicy, .lockedByFocus)

        // Even if browser somehow lands back on shield.html?from=... and returns after curfew starts, never grant Continue
        timeProvider.advance(by: 5.0)
        mockBrowser.mockURL = unlockedShield
        await engine.pollActiveBrowserOnce(for: app)

        activePolicy.value = .lockedByCurfew
        mockBrowser.mockURL = blockedURL
        await engine.pollActiveBrowserOnce(for: app)
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 2)
        XCTAssertEqual(mockBrowser.lastEnforcedOptions?.shieldPolicy, .lockedByCurfew)
    }

    // MARK: - Allowlist Focus Mode

    func testAllowlistModeBlocksNonAllowedAppAllowsListedAppAndExemptsSystemApps() async {
        let disallowedApp = StubRunningApplication(
            bundleIdentifier: "com.example.distraction",
            localizedName: "Distraction",
            processIdentifier: 42_001
        )
        let allowedApp = StubRunningApplication(
            bundleIdentifier: "com.apple.dt.Xcode",
            localizedName: "Xcode",
            processIdentifier: 42_002
        )
        let finderApp = StubRunningApplication(
            bundleIdentifier: "com.apple.finder",
            localizedName: "Finder",
            processIdentifier: 42_003
        )
        let systemSettingsApp = StubRunningApplication(
            bundleIdentifier: "com.apple.systempreferences",
            localizedName: "System Settings",
            processIdentifier: 42_004
        )

        let frontmostPID = MainActorBox<pid_t>(disallowedApp.processIdentifier)
        var triggeredRules: [TargetRule] = []
        let engine = AppInterceptionEngine(
            rules: [],
            frontmostPIDProvider: { frontmostPID.value }
        )
        engine.blockingMode = .allowlistDuringFocus
        engine.policyProvider = {
            InterceptionPolicySnapshot(isFocusSessionActive: true)
        }
        engine.allowedRules = [
            TargetRule(name: "Xcode", kind: .application(bundleIdentifier: "com.apple.dt.Xcode"))
        ]
        engine.onInterventionTriggered = { intervention in
            triggeredRules.append(intervention.rule)
        }
        engine.startMonitoring()
        defer { engine.stopMonitoring() }

        XCTAssertTrue(engine.isAllowlistActiveNow)

        // 1. Exempt system apps (including Finder and System Settings) are never blocked
        for exemptId in AppInterceptionEngine.systemExemptBundleIdentifiers {
            XCTAssertTrue(AppInterceptionEngine.isSystemExempt(bundleIdentifier: exemptId))
        }
        XCTAssertTrue(AppInterceptionEngine.isSystemExempt(bundleIdentifier: "COM.APPLE.FINDER"))
        XCTAssertTrue(AppInterceptionEngine.isSystemExempt(bundleIdentifier: "com.apple.systempreferences"))
        XCTAssertFalse(AppInterceptionEngine.isSystemExempt(bundleIdentifier: "com.example.distraction"))

        frontmostPID.value = finderApp.processIdentifier
        await engine.evaluateApplication(finderApp)
        XCTAssertNil(engine.activeIntervention)

        frontmostPID.value = systemSettingsApp.processIdentifier
        await engine.evaluateApplication(systemSettingsApp)
        XCTAssertNil(engine.activeIntervention)

        // 2. Listed .application rule is allowed
        frontmostPID.value = allowedApp.processIdentifier
        await engine.evaluateApplication(allowedApp)
        XCTAssertNil(engine.activeIntervention)
        XCTAssertTrue(triggeredRules.isEmpty)

        // 3. Non-allowed .application rule is blocked with synthesized rule
        frontmostPID.value = disallowedApp.processIdentifier
        await engine.evaluateApplication(disallowedApp)
        XCTAssertEqual(triggeredRules.count, 1)
        XCTAssertEqual(engine.activeIntervention?.rule.name, "Distraction")
        XCTAssertEqual(
            engine.activeIntervention?.rule.kind,
            .application(bundleIdentifier: "com.example.distraction")
        )
        XCTAssertNil(engine.activeIntervention?.targetURL)
    }

    func testAllowlistEmptyOrDisabledGuardBlocksNothing() async {
        let candidateApp = StubRunningApplication(
            bundleIdentifier: "com.example.unlisted",
            localizedName: "Unlisted",
            processIdentifier: 43_001
        )
        let mockBrowser = MockBrowserMonitor(
            mockURL: URL(string: "https://news.ycombinator.com"),
            supportedBundleIds: ["com.example.unlisted"]
        )

        let engine = AppInterceptionEngine(
            rules: [],
            browserMonitor: mockBrowser,
            frontmostPIDProvider: { candidateApp.processIdentifier }
        )
        engine.blockingMode = .allowlistDuringFocus
        engine.policyProvider = {
            InterceptionPolicySnapshot(isFocusSessionActive: true)
        }
        engine.allowedRules = []
        engine.startMonitoring()
        defer { engine.stopMonitoring() }

        XCTAssertFalse(engine.isAllowlistActiveNow)
        await engine.evaluateApplication(candidateApp)
        XCTAssertNil(engine.activeIntervention)
        XCTAssertFalse(mockBrowser.didCallEnforceBlock)

        // All disabled allowedRules also keep allowlist inactive and block nothing
        engine.allowedRules = [
            TargetRule(
                name: "Disabled App",
                kind: .application(bundleIdentifier: "com.apple.dt.Xcode"),
                isEnabled: false
            ),
            TargetRule(
                name: "Disabled Site",
                kind: .website(domainPattern: "apple.com"),
                isEnabled: false
            )
        ]
        XCTAssertFalse(engine.isAllowlistActiveNow)
        await engine.evaluateApplication(candidateApp)
        XCTAssertNil(engine.activeIntervention)
        XCTAssertFalse(mockBrowser.didCallEnforceBlock)
    }

    func testAllowlistModeBlocksNonAllowedWebsiteWithUnlockAndPolicyAndAllowsListedWebsite() async throws {
        let browserApp = StubRunningApplication(
            bundleIdentifier: "com.apple.Safari",
            localizedName: "Safari",
            processIdentifier: 44_001
        )
        let allowedURL = try XCTUnwrap(URL(string: "https://developer.apple.com/documentation"))
        let blockedURL = try XCTUnwrap(URL(string: "https://news.ycombinator.com/news"))
        let expectedUnlockAt = Date(timeIntervalSince1970: 1_795_420_000)
        let shieldURL = URL(fileURLWithPath: "/tmp/shield.html")

        let mockBrowser = MockBrowserMonitor(
            mockURL: allowedURL,
            supportedBundleIds: ["com.apple.Safari"],
            mockResult: .redirectedToShield(shieldURL)
        )

        var recordedEvents: [WebsiteBlockEvent] = []
        let engine = AppInterceptionEngine(
            rules: [],
            browserMonitor: mockBrowser,
            frontmostPIDProvider: { browserApp.processIdentifier }
        )
        engine.blockingMode = .allowlistDuringFocus
        engine.policyProvider = {
            InterceptionPolicySnapshot(
                shieldPolicy: .lockedByFocus,
                isFocusSessionActive: true,
                unlockDate: expectedUnlockAt
            )
        }
        engine.allowedRules = [
            TargetRule(name: "Apple", kind: .website(domainPattern: "apple.com"))
        ]
        engine.onWebsiteEvent = { recordedEvents.append($0) }
        engine.startMonitoring()
        defer { engine.stopMonitoring() }

        // Listed website is allowed without enforcement
        await engine.pollActiveBrowserOnce(for: browserApp)
        XCTAssertFalse(mockBrowser.didCallEnforceBlock)
        XCTAssertTrue(recordedEvents.isEmpty)

        // Non-allowed website is blocked with unlockAt & shieldPolicy
        mockBrowser.mockURL = blockedURL
        await engine.pollActiveBrowserOnce(for: browserApp)
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 1)
        XCTAssertEqual(mockBrowser.lastEnforcedOptions?.blockedURL, blockedURL)
        XCTAssertEqual(mockBrowser.lastEnforcedOptions?.shieldPolicy, .lockedByFocus)
        XCTAssertEqual(mockBrowser.lastEnforcedOptions?.unlockAt, expectedUnlockAt)
        XCTAssertEqual(mockBrowser.lastEnforcedOptions?.ruleName, "Focus Allowlist (news.ycombinator.com)")
        XCTAssertEqual(recordedEvents.count, 1)
    }

    func testRuleMatcherEmptyHostGuardAndAllowlistAndSystemExemptions() throws {
        let allowedRules = [
            TargetRule(name: "Xcode", kind: .application(bundleIdentifier: "com.apple.dt.Xcode")),
            TargetRule(name: "Apple Docs", kind: .website(domainPattern: "apple.com"))
        ]
        let blockRules = [
            TargetRule(name: "X", kind: .website(domainPattern: "x.com")),
            TargetRule(name: "Discord", kind: .application(bundleIdentifier: "com.hnc.Discord"))
        ]

        // Empty-host URLs during active allowlist must return nil rather than "Focus Allowlist ()"
        let emptyHostURLs = [
            try XCTUnwrap(URL(string: "https://")),
            try XCTUnwrap(URL(string: "about:blank")),
            URL(fileURLWithPath: "/tmp/local.html")
        ]
        for url in emptyHostURLs {
            let matched = RuleMatcher.matchingWebsiteRule(
                url: url,
                mode: .allowlistDuringFocus,
                blockRules: blockRules,
                allowedRules: allowedRules,
                isFocusActive: true
            )
            XCTAssertNil(matched, "Expected nil for empty-host URL \(url.absoluteString)")
        }

        // Allowlist website matching: allowed site -> nil; unlisted host -> synthesized Focus Allowlist rule
        XCTAssertNil(
            RuleMatcher.matchingWebsiteRule(
                url: try XCTUnwrap(URL(string: "https://developer.apple.com/swift")),
                mode: .allowlistDuringFocus,
                blockRules: blockRules,
                allowedRules: allowedRules,
                isFocusActive: true
            )
        )
        let unlistedSiteRule = RuleMatcher.matchingWebsiteRule(
            url: try XCTUnwrap(URL(string: "https://NEWS.YCOMBINATOR.COM/top")),
            mode: .allowlistDuringFocus,
            blockRules: blockRules,
            allowedRules: allowedRules,
            isFocusActive: true
        )
        XCTAssertEqual(unlistedSiteRule?.name, "Focus Allowlist (news.ycombinator.com)")
        XCTAssertEqual(unlistedSiteRule?.kind, .website(domainPattern: "news.ycombinator.com"))

        // When focus is inactive, allowlist falls back to blockRules
        let blockFallbackSite = RuleMatcher.matchingWebsiteRule(
            url: try XCTUnwrap(URL(string: "https://x.com/home")),
            mode: .allowlistDuringFocus,
            blockRules: blockRules,
            allowedRules: allowedRules,
            isFocusActive: false
        )
        XCTAssertEqual(blockFallbackSite?.name, "X")

        // Allowlist app matching: system exemptions and allowed apps return nil; unlisted returns synthesized rule
        XCTAssertNil(
            RuleMatcher.matchingApplicationRule(
                bundleId: "com.apple.finder",
                localizedName: "Finder",
                mode: .allowlistDuringFocus,
                blockRules: blockRules,
                allowedRules: allowedRules,
                isFocusActive: true
            )
        )
        XCTAssertNil(
            RuleMatcher.matchingApplicationRule(
                bundleId: "com.grasslook.app",
                localizedName: "Grasslook",
                mode: .allowlistDuringFocus,
                blockRules: blockRules,
                allowedRules: allowedRules,
                isFocusActive: true
            )
        )
        XCTAssertNil(
            RuleMatcher.matchingApplicationRule(
                bundleId: "com.apple.dt.Xcode",
                localizedName: "Xcode",
                mode: .allowlistDuringFocus,
                blockRules: blockRules,
                allowedRules: allowedRules,
                isFocusActive: true
            )
        )
        let unlistedAppRule = RuleMatcher.matchingApplicationRule(
            bundleId: "com.example.chat",
            localizedName: "ChatApp",
            mode: .allowlistDuringFocus,
            blockRules: blockRules,
            allowedRules: allowedRules,
            isFocusActive: true
        )
        XCTAssertEqual(unlistedAppRule?.name, "ChatApp")
        XCTAssertEqual(unlistedAppRule?.kind, .application(bundleIdentifier: "com.example.chat"))
    }

    func testDismissInterventionBrowserAsDesktopAppHidesWithoutCallingEnforceBlock() async {
        let safariApp = StubRunningApplication(
            bundleIdentifier: "com.apple.Safari",
            localizedName: "Safari",
            processIdentifier: 45_001
        )
        let mockBrowser = MockBrowserMonitor(
            mockURL: URL(string: "https://example.com"),
            supportedBundleIds: ["com.apple.Safari"],
            mockResult: .redirectedToShield(URL(fileURLWithPath: "/tmp/shield.html"))
        )
        let engine = AppInterceptionEngine(
            rules: [],
            browserMonitor: mockBrowser,
            frontmostPIDProvider: { safariApp.processIdentifier }
        )

        let intervention = AppInterceptionEngine.ActiveIntervention(
            rule: TargetRule(name: "Safari", kind: .application(bundleIdentifier: "com.apple.Safari")),
            application: safariApp,
            targetURL: nil
        )

        let result = await engine.enforceDismissal(for: intervention)
        XCTAssertEqual(result, .hidApplication)
        XCTAssertTrue(safariApp.didHide)
        XCTAssertFalse(mockBrowser.didCallEnforceBlock)
    }

    func testTrailingDotAndNormalizedWebsitePatternsBlockAndRejectBareTLDs() async throws {
        let xRule = TargetRule(name: "X", kind: .website(domainPattern: "x.com"))
        let trailingDotURL = try XCTUnwrap(URL(string: "https://x.com./home"))
        XCTAssertTrue(xRule.matches(url: trailingDotURL))
        XCTAssertTrue(xRule.matches(host: "sub.x.com."))

        let pastedURLRule = TargetRule(name: "Docs", kind: .website(domainPattern: "  https://DOCS.GOOGLE.COM./document/d/123  "))
        XCTAssertTrue(pastedURLRule.matches(url: try XCTUnwrap(URL(string: "https://docs.google.com/spreadsheets"))))

        let bareTLDRule = TargetRule(name: "Bad", kind: .website(domainPattern: "com"))
        XCTAssertFalse(bareTLDRule.matches(host: "google.com"))

        let bareWildcardTLDRule = TargetRule(name: "BadWildcard", kind: .website(domainPattern: "*.com"))
        XCTAssertFalse(bareWildcardTLDRule.matches(host: "google.com"))

        let emptyRule = TargetRule(name: "Empty", kind: .website(domainPattern: "   "))
        XCTAssertFalse(emptyRule.matches(host: "google.com"))

        let localhostRule = TargetRule(name: "Local", kind: .website(domainPattern: "localhost"))
        XCTAssertTrue(localhostRule.matches(url: try XCTUnwrap(URL(string: "http://localhost:3000/"))))

        // End-to-end interception catches trailing-dot FQDN
        let browserApp = StubRunningApplication(
            bundleIdentifier: "com.apple.Safari",
            localizedName: "Safari",
            processIdentifier: 45_002
        )
        let mockBrowser = MockBrowserMonitor(
            mockURL: trailingDotURL,
            supportedBundleIds: ["com.apple.Safari"],
            mockResult: .redirectedToShield(URL(fileURLWithPath: "/tmp/shield.html"))
        )
        let engine = AppInterceptionEngine(
            rules: [xRule],
            browserMonitor: mockBrowser,
            frontmostPIDProvider: { browserApp.processIdentifier }
        )
        engine.startMonitoring()
        defer { engine.stopMonitoring() }

        await engine.pollActiveBrowserOnce(for: browserApp)
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 1)
        XCTAssertEqual(mockBrowser.lastEnforcedOptions?.blockedURL, trailingDotURL)
    }

    func testPreexistingDesktopCooldownCannotBypassCurfewOrFocusAllowlistWhileBreakGlassWorks() async {
        let discordApp = StubRunningApplication(
            bundleIdentifier: "com.hnc.Discord",
            localizedName: "Discord",
            processIdentifier: 46_001
        )
        let slackApp = StubRunningApplication(
            bundleIdentifier: "com.tinyspeck.slackmacgap",
            localizedName: "Slack",
            processIdentifier: 46_002
        )
        let authAgentApp = StubRunningApplication(
            bundleIdentifier: "com.apple.LocalAuthentication.UIAgent",
            localizedName: "LocalAuthentication",
            processIdentifier: 46_003
        )

        let discordRule = TargetRule(
            name: "Discord",
            kind: .application(bundleIdentifier: "com.hnc.Discord"),
            cooldownDuration: 600
        )
        let slackRule = TargetRule(
            name: "Slack",
            kind: .application(bundleIdentifier: "com.tinyspeck.slackmacgap"),
            cooldownDuration: 600
        )
        let authAgentRule = TargetRule(
            name: "AuthAgent",
            kind: .application(bundleIdentifier: "com.apple.LocalAuthentication.UIAgent")
        )

        let frontmostPID = MainActorBox<pid_t>(discordApp.processIdentifier)
        let policyBox = MainActorBox<InterceptionPolicySnapshot>(.daytimeDefault)
        let engine = AppInterceptionEngine(
            rules: [discordRule, slackRule, authAgentRule],
            frontmostPIDProvider: { frontmostPID.value }
        )
        engine.policyProvider = { policyBox.value }
        engine.startMonitoring()
        defer { engine.stopMonitoring() }

        // System auth agents are exempt even when present in blockRules
        frontmostPID.value = authAgentApp.processIdentifier
        await engine.evaluateApplication(authAgentApp)
        XCTAssertNil(engine.activeIntervention)
        XCTAssertTrue(AppInterceptionEngine.isSystemExempt(bundleIdentifier: "com.apple.LocalAuthentication.UIAgent"))
        XCTAssertTrue(AppInterceptionEngine.isSystemExempt(bundleIdentifier: "com.apple.CoreServices.UIAgent"))
        XCTAssertTrue(AppInterceptionEngine.isSystemExempt(bundleIdentifier: "com.apple.AuthKitUI"))

        // Regular daytime cooldown is honored during daytime
        engine.cooldownManager.recordMindfulPass(for: discordRule)
        frontmostPID.value = discordApp.processIdentifier
        await engine.evaluateApplication(discordApp)
        XCTAssertNil(engine.activeIntervention)

        // Under Strict Curfew, pre-existing regular cooldown MUST NOT bypass blocking
        policyBox.value = InterceptionPolicySnapshot(shieldPolicy: .lockedByCurfew)
        await engine.evaluateApplication(discordApp)
        XCTAssertEqual(engine.activeIntervention?.rule.name, "Discord")

        // Break-glass pass IS honored under Strict Curfew
        if let intervention = engine.activeIntervention {
            engine.proceedPastIntervention(for: intervention, isBreakGlass: true)
        }
        XCTAssertNil(engine.activeIntervention)
        await engine.evaluateApplication(discordApp)
        XCTAssertNil(engine.activeIntervention)

        // Under Focus Allowlist, pre-existing regular cooldown MUST NOT bypass blocking
        engine.cooldownManager.recordMindfulPass(for: slackRule)
        engine.blockingMode = .allowlistDuringFocus
        engine.allowedRules = [
            TargetRule(name: "Xcode", kind: .application(bundleIdentifier: "com.apple.dt.Xcode"))
        ]
        policyBox.value = InterceptionPolicySnapshot(shieldPolicy: .allowContinue, isFocusSessionActive: true)
        frontmostPID.value = slackApp.processIdentifier
        await engine.evaluateApplication(slackApp)
        XCTAssertEqual(engine.activeIntervention?.rule.name, "Slack")

        // Break-glass pass IS honored under Focus Allowlist
        if let intervention = engine.activeIntervention {
            engine.proceedPastIntervention(for: intervention, isBreakGlass: true)
        }
        await engine.evaluateApplication(slackApp)
        XCTAssertNil(engine.activeIntervention)
    }
}

@MainActor
private final class MainActorBox<Value> {
    var value: Value

    init(_ value: Value) {
        self.value = value
    }
}

private final class StubRunningApplication: NSRunningApplication, @unchecked Sendable {
    private let stubBundleIdentifier: String
    private let stubLocalizedName: String
    private let stubProcessIdentifier: pid_t
    private let lock = NSLock()
    private var _didHide = false

    var didHide: Bool {
        lock.withLock { _didHide }
    }

    init(bundleIdentifier: String, localizedName: String, processIdentifier: pid_t) {
        self.stubBundleIdentifier = bundleIdentifier
        self.stubLocalizedName = localizedName
        self.stubProcessIdentifier = processIdentifier
        super.init()
    }

    override var bundleIdentifier: String? { stubBundleIdentifier }
    override var localizedName: String? { stubLocalizedName }
    override var processIdentifier: pid_t { stubProcessIdentifier }

    @discardableResult
    override func hide() -> Bool {
        lock.withLock { _didHide = true }
        return true
    }
}
