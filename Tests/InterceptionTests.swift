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
        let app = NSRunningApplication.current
        let bundleId = app.bundleIdentifier ?? "com.apple.dt.xctest"
        var triggeredOverlay = false

        let engine = AppInterceptionEngine(
            rules: [TargetRule(name: "TestApp", kind: .application(bundleIdentifier: bundleId))],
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

        let engine = AppInterceptionEngine(
            rules: [
                TargetRule(name: "X", kind: .website(domainPattern: "x.com")),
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

        // Within 2.5s suppression window on same (pid, host) -> suppressed
        timeProvider.advance(by: 1.0)
        await engine.pollActiveBrowserOnce(for: app)
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 1)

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
        let shieldFile = URL(fileURLWithPath: "/tmp/Resources/shield.html")
        let unlockedShield = try XCTUnwrap(
            BrowserMonitor.buildShieldURL(blockedURL: blockedURL, ruleName: "X", shieldFileURL: shieldFile)
        )
        let rule = TargetRule(name: "X", kind: .website(domainPattern: "x.com"), cooldownDuration: 300)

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

        // Browser renders shield.html -> user waits 1s -> clicks Continue -> returns to x.com
        mockBrowser.mockURL = unlockedShield
        await engine.pollActiveBrowserOnce(for: app)
        timeProvider.advance(by: 1.0)
        mockBrowser.mockURL = blockedURL
        await engine.pollActiveBrowserOnce(for: app)

        XCTAssertTrue(engine.cooldownManager.isUnderCooldown(for: rule))
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 1)
        guard case .continuedFromShield = events.last else {
            return XCTFail("Expected .continuedFromShield event")
        }

        // After cooldown expires: redirect -> navigate away -> emits .avoidedFromShield & re-triggers on return
        timeProvider.advance(by: 301)
        mockBrowser.mockURL = blockedURL
        await engine.pollActiveBrowserOnce(for: app)
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 2)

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
        XCTAssertEqual(mockBrowser.enforcedCalls.count, 3)
    }

    func testLockedPoliciesBypassCooldownAndPreventContinuing() async throws {
        let app = NSRunningApplication.current
        let bundleId = app.bundleIdentifier ?? "com.apple.dt.xctest"
        let timeProvider = MockTimeProvider()
        let blockedURL = try XCTUnwrap(URL(string: "https://x.com/home"))
        let shieldFile = URL(fileURLWithPath: "/tmp/Resources/shield.html")
        let unlockedShield = try XCTUnwrap(
            BrowserMonitor.buildShieldURL(blockedURL: blockedURL, ruleName: "X", shieldFileURL: shieldFile)
        )
        let rule = TargetRule(name: "X", kind: .website(domainPattern: "x.com"), cooldownDuration: 600)

        let mockBrowser = MockBrowserMonitor(
            mockURL: blockedURL,
            supportedBundleIds: [bundleId],
            mockResult: .redirectedToShield(unlockedShield)
        )

        var activePolicy: WebsiteShieldAccessPolicy = .lockedByFocus
        let engine = AppInterceptionEngine(
            rules: [rule],
            browserMonitor: mockBrowser,
            frontmostPIDProvider: { app.processIdentifier },
            dateProvider: { timeProvider.currentDate() }
        )
        engine.policyProvider = {
            InterceptionPolicySnapshot(shieldPolicy: activePolicy)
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

        activePolicy = .lockedByCurfew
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

        var frontmostPID: pid_t = disallowedApp.processIdentifier
        var triggeredRules: [TargetRule] = []
        let engine = AppInterceptionEngine(
            rules: [],
            frontmostPIDProvider: { frontmostPID }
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

        frontmostPID = finderApp.processIdentifier
        await engine.evaluateApplication(finderApp)
        XCTAssertNil(engine.activeIntervention)

        frontmostPID = systemSettingsApp.processIdentifier
        await engine.evaluateApplication(systemSettingsApp)
        XCTAssertNil(engine.activeIntervention)

        // 2. Listed .application rule is allowed
        frontmostPID = allowedApp.processIdentifier
        await engine.evaluateApplication(allowedApp)
        XCTAssertNil(engine.activeIntervention)
        XCTAssertTrue(triggeredRules.isEmpty)

        // 3. Non-allowed .application rule is blocked with synthesized rule
        frontmostPID = disallowedApp.processIdentifier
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
}

private final class StubRunningApplication: NSRunningApplication, @unchecked Sendable {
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
}
