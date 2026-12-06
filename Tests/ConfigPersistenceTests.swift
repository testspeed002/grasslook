// Unit tests for BrowserProfile, FocusSchedule, GrasslookConfigStore, and CooldownManager persistence.

import XCTest
@testable import Grasslook

final class ConfigPersistenceTests: XCTestCase {
    private var tempDirectory: URL!
    private var fixedCalendar: Calendar!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrasslookConfigTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        fixedCalendar = calendar
    }

    override func tearDownWithError() throws {
        if let tempDirectory {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        try super.tearDownWithError()
    }

    // MARK: - BrowserProfile

    func testBrowserProfileCapabilityFlagsAcrossAllEngines() throws {
        let profiles: [(BrowserEngine, AppleScriptDialect, Bool, Bool, Bool)] = [
            (.webkit, .safariCurrentTab, true, false, false),
            (.chromium, .chromiumActiveTab, true, true, false),
            (.electron, .none, false, true, false),
            (.dualCEFWebKit, .documentURL, false, true, false),
            (.cefNative, .none, false, true, false),
            (.gecko, .none, false, false, true),
            (.ladybird, .none, false, false, false),
            (.unknown, .none, false, false, false)
        ]

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        for (engine, dialect, expectedRedirect, expectedManualAX, expectedEnhancedUI) in profiles {
            let profile = BrowserProfile(
                bundleIdentifier: "com.Example.\(engine.rawValue)",
                displayName: engine.displayName,
                bundleURL: URL(fileURLWithPath: "/Applications/\(engine.rawValue).app"),
                engine: engine,
                scriptingDialect: dialect,
                sdefFilename: dialect.isScriptable ? "App.sdef" : nil
            )

            XCTAssertEqual(profile.id, "com.example.\(engine.rawValue.lowercased())")
            XCTAssertEqual(profile.supportsInPlaceRedirect, expectedRedirect)
            XCTAssertEqual(profile.requiresManualAccessibility, expectedManualAX)
            XCTAssertEqual(profile.requiresEnhancedUserInterface, expectedEnhancedUI)
            XCTAssertEqual(profile.scriptingDialect.isScriptable, dialect != .none)

            let encoded = try encoder.encode(profile)
            let decoded = try decoder.decode(BrowserProfile.self, from: encoded)
            XCTAssertEqual(decoded, profile)
        }

        XCTAssertEqual(BrowserAutomationStatus.notApplicable.displayName, "AX Only")
    }

    // MARK: - FocusSchedule & BreakGlassBudget

    func testFocusScheduleBoundaryMinutes() {
        XCTAssertFalse(FocusScheduleConfig.default.isEnabled)
        let config = FocusScheduleConfig(isEnabled: true)

        let cases: [(Int, Int, Int, FocusPhase, Bool, Bool, TimeInterval)] = [
            // day, hour, minute, phase, duskCue, strictCurfew, effectiveDelay (base 5s)
            (10, 21, 59, .daytime, false, false, 5.0),
            (10, 22, 00, .daytime, true, false, 5.0),
            (10, 22, 59, .daytime, true, false, 5.0),
            (10, 23, 00, .windDown, true, false, 20.0),
            (10, 23, 29, .windDown, true, false, 20.0),
            (10, 23, 30, .curfew, true, true, 5.0),
            (11, 00, 00, .curfew, true, true, 5.0),
            (11, 05, 59, .curfew, true, true, 5.0),
            (11, 06, 00, .daytime, false, false, 5.0)
        ]

        for (day, hour, minute, expectedPhase, expectedDusk, expectedStrict, expectedDelay) in cases {
            let date = makeUTCDate(year: 2026, month: 11, day: day, hour: hour, minute: minute)
            XCTAssertEqual(
                config.phase(at: date, calendar: fixedCalendar),
                expectedPhase,
                "Phase mismatch at day \(day) \(hour):\(minute)"
            )
            XCTAssertEqual(
                config.isDuskCueActive(at: date, calendar: fixedCalendar),
                expectedDusk,
                "Dusk cue mismatch at day \(day) \(hour):\(minute)"
            )
            XCTAssertEqual(
                config.isStrictCurfewActive(at: date, calendar: fixedCalendar),
                expectedStrict,
                "Strict curfew mismatch at day \(day) \(hour):\(minute)"
            )
            XCTAssertEqual(
                config.effectiveDelayDuration(baseDuration: 5.0, at: date, calendar: fixedCalendar),
                expectedDelay,
                "Delay mismatch at day \(day) \(hour):\(minute)"
            )
        }
    }

    func testMidnightWrappingWindDownAndDisabledSchedule() {
        var config = FocusScheduleConfig(
            isEnabled: true,
            curfewStart: TimeOfDay(hour: 0, minute: 15),
            curfewEnd: TimeOfDay(hour: 6, minute: 0),
            windDownMinutes: 30,
            windDownBreathingDuration: 25.0,
            strictness: .gentle
        )

        let beforeWindDown = makeUTCDate(year: 2026, month: 11, day: 10, hour: 23, minute: 44)
        let windDownStart = makeUTCDate(year: 2026, month: 11, day: 10, hour: 23, minute: 45)
        let windDownAfterMidnight = makeUTCDate(year: 2026, month: 11, day: 11, hour: 0, minute: 14)
        let curfewStart = makeUTCDate(year: 2026, month: 11, day: 11, hour: 0, minute: 15)

        XCTAssertEqual(config.phase(at: beforeWindDown, calendar: fixedCalendar), .daytime)
        XCTAssertEqual(config.phase(at: windDownStart, calendar: fixedCalendar), .windDown)
        XCTAssertEqual(config.phase(at: windDownAfterMidnight, calendar: fixedCalendar), .windDown)
        XCTAssertEqual(config.phase(at: curfewStart, calendar: fixedCalendar), .curfew)
        XCTAssertFalse(config.isStrictCurfewActive(at: curfewStart, calendar: fixedCalendar))
        XCTAssertEqual(config.effectiveDelayDuration(baseDuration: 5.0, at: windDownAfterMidnight, calendar: fixedCalendar), 25.0)

        config.windDownMinutes = 0
        XCTAssertEqual(config.phase(at: windDownStart, calendar: fixedCalendar), .daytime)

        XCTAssertTrue(config.isCurfewActive(at: curfewStart, calendar: fixedCalendar))

        config.isEnabled = false
        XCTAssertEqual(config.phase(at: curfewStart, calendar: fixedCalendar), .daytime)
        XCTAssertFalse(config.isDuskCueActive(at: curfewStart, calendar: fixedCalendar))
        XCTAssertFalse(config.isCurfewActive(at: curfewStart, calendar: fixedCalendar))
        XCTAssertFalse(config.isStrictCurfewActive(at: curfewStart, calendar: fixedCalendar))

        let clamped = TimeOfDay(hour: 29, minute: -5)
        XCTAssertEqual(clamped.hour, 23)
        XCTAssertEqual(clamped.minute, 0)
    }

    func testWebsiteShieldAccessPolicyResolution() {
        XCTAssertEqual(
            WebsiteShieldAccessPolicy.resolve(blockWebsiteContinue: false, isCurfewActive: false),
            .allowContinue
        )
        XCTAssertEqual(
            WebsiteShieldAccessPolicy.resolve(blockWebsiteContinue: true, isCurfewActive: false),
            .lockedByFocus
        )
        XCTAssertEqual(
            WebsiteShieldAccessPolicy.resolve(blockWebsiteContinue: false, isCurfewActive: true),
            .lockedByCurfew
        )
        XCTAssertEqual(
            WebsiteShieldAccessPolicy.resolve(blockWebsiteContinue: true, isCurfewActive: true),
            .lockedByCurfew
        )
    }

    func testNextCurfewEndBeforeMidnightAfterMidnightAndDaytime() {
        let config = FocusScheduleConfig(isEnabled: true) // 23:30 to 06:00

        let beforeMidnight = makeUTCDate(year: 2026, month: 11, day: 10, hour: 23, minute: 45)
        let afterMidnight = makeUTCDate(year: 2026, month: 11, day: 11, hour: 2, minute: 15)
        let daytime = makeUTCDate(year: 2026, month: 11, day: 11, hour: 14, minute: 0)
        let windDown = makeUTCDate(year: 2026, month: 11, day: 10, hour: 23, minute: 10)
        let atCurfewEnd = makeUTCDate(year: 2026, month: 11, day: 11, hour: 6, minute: 0)
        let expectedEnd = makeUTCDate(year: 2026, month: 11, day: 11, hour: 6, minute: 0)

        XCTAssertEqual(config.nextCurfewEnd(after: beforeMidnight, calendar: fixedCalendar), expectedEnd)
        XCTAssertEqual(config.nextCurfewEnd(after: afterMidnight, calendar: fixedCalendar), expectedEnd)
        XCTAssertNil(config.nextCurfewEnd(after: daytime, calendar: fixedCalendar))
        XCTAssertNil(config.nextCurfewEnd(after: windDown, calendar: fixedCalendar))
        XCTAssertNil(config.nextCurfewEnd(after: atCurfewEnd, calendar: fixedCalendar))

        var disabledConfig = config
        disabledConfig.isEnabled = false
        XCTAssertNil(disabledConfig.nextCurfewEnd(after: beforeMidnight, calendar: fixedCalendar))
    }

    func testBreakGlassBudgetConsumptionAndRollover() {
        let config = FocusScheduleConfig.default
        var budget = BreakGlassBudget()

        let nightStart = makeUTCDate(year: 2026, month: 11, day: 10, hour: 23, minute: 45)
        let afterMidnight = makeUTCDate(year: 2026, month: 11, day: 11, hour: 1, minute: 30)
        let morningReset = makeUTCDate(year: 2026, month: 11, day: 11, hour: 6, minute: 0)

        XCTAssertEqual(config.rollingNightKey(for: nightStart, calendar: fixedCalendar), "2026-11-10")
        XCTAssertEqual(config.rollingNightKey(for: afterMidnight, calendar: fixedCalendar), "2026-11-10")
        XCTAssertEqual(config.rollingNightKey(for: morningReset, calendar: fixedCalendar), "2026-11-11")

        // Reject notes shorter than 4 non-whitespace characters
        XCTAssertFalse(budget.isValidIntentionNote("   ", config: config))
        XCTAssertFalse(budget.isValidIntentionNote(" ab ", config: config))
        XCTAssertFalse(budget.consumePass(at: nightStart, intentionNote: "no", config: config, calendar: fixedCalendar))
        XCTAssertEqual(budget.remainingPasses(at: nightStart, config: config, calendar: fixedCalendar), 1)

        // Consume the 1 allowed pass for the night
        XCTAssertTrue(budget.consumePass(at: nightStart, intentionNote: "Deploy hotfix", ruleName: "GitHub", config: config, calendar: fixedCalendar))
        XCTAssertEqual(budget.remainingPasses(at: nightStart, config: config, calendar: fixedCalendar), 0)
        XCTAssertFalse(budget.canUseBreakGlass(at: afterMidnight, config: config, calendar: fixedCalendar))
        XCTAssertFalse(budget.consumePass(at: afterMidnight, intentionNote: "Another try", config: config, calendar: fixedCalendar))

        // At 06:00 AM next day, rolling night key advances and budget resets
        XCTAssertTrue(budget.canUseBreakGlass(at: morningReset, config: config, calendar: fixedCalendar))
        XCTAssertEqual(budget.remainingPasses(at: morningReset, config: config, calendar: fixedCalendar), 1)

        budget.pruneExpired(before: morningReset, config: config, calendar: fixedCalendar)
        XCTAssertTrue(budget.records.isEmpty)
    }

    // MARK: - GrasslookConfigStore & CooldownManager Persistence

    func testConfigStoreRoundTripAndPruningAcrossReload() throws {
        let configURL = tempDirectory.appendingPathComponent("nested/config.json")
        let initialNow = makeUTCDate(year: 2026, month: 11, day: 10, hour: 23, minute: 45)
        let reloadNow = initialNow.addingTimeInterval(600) // +10 minutes

        let storeWriter = GrasslookConfigStore(fileURL: configURL, dateProvider: { initialNow }, calendar: fixedCalendar)

        var config = GrasslookConfig()
        config.microInterval = 1500
        config.customBrowserBundleIds = ["com.example.custom"]
        config.browserEnforcementAction = .closeTab
        config.sendCmdWToNonScriptableBrowsers = true
        config.blockWebsiteContinue = true
        config.showMenuBarCountdown = false
        config.activeCooldowns = [
            "web:expired.com": initialNow.addingTimeInterval(300), // expires at +5m
            "web:active.com": initialNow.addingTimeInterval(1200)  // expires at +20m
        ]
        _ = config.breakGlassBudget.consumePass(
            at: initialNow,
            intentionNote: "Check CI",
            ruleName: "GitHub",
            config: config.focusSchedule,
            calendar: fixedCalendar
        )

        try storeWriter.save(config)
        XCTAssertTrue(FileManager.default.fileExists(atPath: configURL.path))

        // Simulate process restart 10 minutes later (same rolling night)
        let storeReader = GrasslookConfigStore(fileURL: configURL, dateProvider: { reloadNow }, calendar: fixedCalendar)
        let loaded = try storeReader.loadThrowing()

        XCTAssertEqual(loaded.microInterval, 1500)
        XCTAssertEqual(loaded.customBrowserBundleIds, ["com.example.custom"])
        XCTAssertEqual(loaded.browserEnforcementAction, .closeTab)
        XCTAssertTrue(loaded.sendCmdWToNonScriptableBrowsers)
        XCTAssertTrue(loaded.blockWebsiteContinue)
        XCTAssertFalse(loaded.showMenuBarCountdown)
        XCTAssertNil(loaded.activeCooldowns["web:expired.com"])
        XCTAssertEqual(loaded.activeCooldowns["web:active.com"], initialNow.addingTimeInterval(1200))
        XCTAssertEqual(loaded.breakGlassBudget.records.count, 1)

        // Simulate process restart after 06:00 AM rolling-night rollover
        let morningNow = makeUTCDate(year: 2026, month: 11, day: 11, hour: 6, minute: 0)
        let morningReader = GrasslookConfigStore(fileURL: configURL, dateProvider: { morningNow }, calendar: fixedCalendar)
        let loadedAfterMorning = try morningReader.loadThrowing()
        XCTAssertTrue(loadedAfterMorning.breakGlassBudget.records.isEmpty)
        XCTAssertTrue(loadedAfterMorning.activeCooldowns.isEmpty)
    }

    func testCooldownManagerPersistenceCallbackAndRehydration() throws {
        let configURL = tempDirectory.appendingPathComponent("cooldown-config.json")
        let timeProvider = MockTimeProvider(
            initialDate: makeUTCDate(year: 2026, month: 11, day: 10, hour: 14, minute: 0)
        )
        let store = GrasslookConfigStore(fileURL: configURL, dateProvider: { timeProvider.currentDate() })

        let rule = TargetRule(
            name: "Reddit",
            kind: .website(domainPattern: "reddit.com"),
            cooldownDuration: 300.0
        )

        final class CallbackRecorder: @unchecked Sendable {
            private let lock = NSLock()
            var count = 0
            var lastSnapshot: [String: Date] = [:]

            func record(_ snapshot: [String: Date]) {
                lock.lock()
                count += 1
                lastSnapshot = snapshot
                lock.unlock()
            }
        }

        let recorder = CallbackRecorder()

        let manager = CooldownManager(
            initialCooldowns: ["web:stale.com": timeProvider.currentDate().addingTimeInterval(-10)],
            dateProvider: { timeProvider.currentDate() }
        )
        XCTAssertTrue(manager.activeCooldownsSnapshot().isEmpty)

        manager.setOnChange { snapshot in
            // Calling activeCooldownsSnapshot() inside onChange verifies lock is NOT held during callback.
            _ = manager.activeCooldownsSnapshot()
            recorder.record(snapshot)

            var updated = store.load()
            updated.activeCooldowns = snapshot
            try? store.save(updated)
        }

        manager.recordMindfulPass(for: rule)
        XCTAssertEqual(recorder.count, 1)
        XCTAssertNotNil(recorder.lastSnapshot[CooldownManager.cacheKey(for: rule)])

        // Rehydrate in a fresh CooldownManager from disk
        let reloadedConfig = store.load()
        let rehydrated = CooldownManager(
            initialCooldowns: reloadedConfig.activeCooldowns,
            dateProvider: { timeProvider.currentDate() }
        )
        XCTAssertTrue(rehydrated.isUnderCooldown(for: rule))

        // Replace cooldowns should not trigger onChange
        rehydrated.setOnChange { _ in
            XCTFail("replaceCooldowns must not invoke onChange")
        }
        rehydrated.replaceCooldowns([:])
        XCTAssertFalse(rehydrated.isUnderCooldown(for: rule))

        // Expiry purge on check invokes onChange outside lock
        timeProvider.advance(by: 400)
        XCTAssertFalse(manager.isUnderCooldown(for: rule))
        XCTAssertEqual(recorder.count, 2)
        XCTAssertTrue(recorder.lastSnapshot.isEmpty)

        // clearAll invokes onChange when non-empty and skips when already empty
        manager.clearAll()
        XCTAssertEqual(recorder.count, 2)
        manager.recordMindfulPass(for: rule)
        XCTAssertEqual(recorder.count, 3)
        manager.clearAll()
        XCTAssertEqual(recorder.count, 4)
        XCTAssertTrue(recorder.lastSnapshot.isEmpty)
    }

    func testConfigStoreCorruptJSONRecoveryAndPartialSchemaDefaults() throws {
        let configURL = tempDirectory.appendingPathComponent("corrupt.json")
        try Data("{ not valid json".utf8).write(to: configURL)

        let store = GrasslookConfigStore(fileURL: configURL)
        let recovered = store.load()
        XCTAssertEqual(recovered.schemaVersion, 1)
        XCTAssertEqual(recovered.microInterval, BreakType.micro.defaultInterval)
        XCTAssertEqual(recovered.focusSchedule, FocusScheduleConfig.default)
        XCTAssertEqual(recovered.targetRules.map(\.name), TargetRule.defaults.map(\.name))
        XCTAssertThrowsError(try store.loadThrowing())

        let partialURL = tempDirectory.appendingPathComponent("partial.json")
        try Data("{\"schemaVersion\": 1, \"audioVolume\": 0.25}".utf8).write(to: partialURL)
        let partialStore = GrasslookConfigStore(fileURL: partialURL)
        let partialLoaded = try partialStore.loadThrowing()
        XCTAssertEqual(partialLoaded.audioVolume, 0.25, accuracy: 0.0001)
        XCTAssertEqual(partialLoaded.microInterval, BreakType.micro.defaultInterval)
        XCTAssertEqual(partialLoaded.focusSchedule, FocusScheduleConfig.default)
        XCTAssertFalse(partialLoaded.blockWebsiteContinue)
        XCTAssertTrue(partialLoaded.showMenuBarCountdown)
        XCTAssertEqual(partialLoaded.blockingMode, .blocklist)
        XCTAssertTrue(partialLoaded.allowedRules.isEmpty)
        XCTAssertNil(partialLoaded.focusSessionEndsAt)
    }

    func testConfigRoundTripAndExpiryPruningForBlockingModeAllowedRulesAndFocusSession() throws {
        let configURL = tempDirectory.appendingPathComponent("focus-allowlist-config.json")
        let initialNow = makeUTCDate(year: 2026, month: 11, day: 10, hour: 14, minute: 0)
        let focusEndsAt = initialNow.addingTimeInterval(1800) // +30 minutes

        let allowedRules = [
            TargetRule(name: "Xcode", kind: .application(bundleIdentifier: "com.apple.dt.Xcode")),
            TargetRule(name: "Apple Docs", kind: .website(domainPattern: "developer.apple.com"))
        ]

        var config = GrasslookConfig()
        config.blockingMode = .allowlistDuringFocus
        config.allowedRules = allowedRules
        config.focusSessionEndsAt = focusEndsAt

        let writer = GrasslookConfigStore(fileURL: configURL, dateProvider: { initialNow }, calendar: fixedCalendar)
        try writer.save(config)

        // Reload before focus session expiry -> preserves blockingMode, allowedRules, and focusSessionEndsAt
        let activeReader = GrasslookConfigStore(
            fileURL: configURL,
            dateProvider: { initialNow.addingTimeInterval(900) },
            calendar: fixedCalendar
        )
        let loadedActive = try activeReader.loadThrowing()
        XCTAssertEqual(loadedActive.blockingMode, .allowlistDuringFocus)
        XCTAssertEqual(loadedActive.allowedRules, allowedRules)
        XCTAssertEqual(loadedActive.focusSessionEndsAt, focusEndsAt)

        // Reload at exact expiry -> prunes focusSessionEndsAt to nil while preserving mode & allowedRules
        let exactExpiryReader = GrasslookConfigStore(
            fileURL: configURL,
            dateProvider: { focusEndsAt },
            calendar: fixedCalendar
        )
        let loadedExpired = try exactExpiryReader.loadThrowing()
        XCTAssertEqual(loadedExpired.blockingMode, .allowlistDuringFocus)
        XCTAssertEqual(loadedExpired.allowedRules, allowedRules)
        XCTAssertNil(loadedExpired.focusSessionEndsAt)

        // Reload after expiry -> focusSessionEndsAt remains pruned
        let pastExpiryReader = GrasslookConfigStore(
            fileURL: configURL,
            dateProvider: { focusEndsAt.addingTimeInterval(120) },
            calendar: fixedCalendar
        )
        let loadedPastExpiry = try pastExpiryReader.loadThrowing()
        XCTAssertNil(loadedPastExpiry.focusSessionEndsAt)
    }

    @MainActor
    func testCoordinatorResolvedConfigStoreParsesConfigPathArguments() {
        let eqPath = tempDirectory.appendingPathComponent("eq-config.json").path
        let spacePath = tempDirectory.appendingPathComponent("space-config.json").path

        let eqStore = GrasslookCoordinator.resolvedConfigStore(from: [
            "Grasslook",
            "--config-path=\(eqPath)"
        ])
        XCTAssertEqual(eqStore.fileURL.path, eqPath)

        let spaceStore = GrasslookCoordinator.resolvedConfigStore(from: [
            "Grasslook",
            "--open-settings",
            "--config-path",
            spacePath
        ])
        XCTAssertEqual(spaceStore.fileURL.path, spacePath)

        let defaultStore = GrasslookCoordinator.resolvedConfigStore(from: ["Grasslook", "--config-path="])
        XCTAssertEqual(defaultStore.fileURL, GrasslookConfigStore.defaultConfigURL())
    }

    @MainActor
    func testCoordinatorFocusSessionAndCurfewPrecedence() throws {
        let configURL = tempDirectory.appendingPathComponent("coordinator-focus.json")
        let daytime = makeLocalDate(year: 2026, month: 11, day: 10, hour: 14, minute: 0)
        let timeProvider = MockTimeProvider(initialDate: daytime)
        let store = GrasslookConfigStore(fileURL: configURL, dateProvider: { timeProvider.currentDate() })

        var initialConfig = GrasslookConfig()
        initialConfig.blockWebsiteContinue = false
        initialConfig.focusSchedule = FocusScheduleConfig(isEnabled: true) // 23:30 - 06:00 local
        try store.save(initialConfig)

        let coordinator = GrasslookCoordinator(
            configStore: store,
            dateProvider: { timeProvider.currentDate() }
        )
        defer { coordinator.stop() }

        XCTAssertFalse(coordinator.isFocusSessionActive)
        XCTAssertEqual(coordinator.focusSessionRemaining, 0)
        XCTAssertEqual(coordinator.websiteShieldPolicy, .allowContinue)
        XCTAssertNil(coordinator.websiteShieldUnlockDate)

        // Start a 25-minute focus session during daytime
        coordinator.startFocusSession(duration: 1500)
        let expectedFocusEnd = daytime.addingTimeInterval(1500)
        XCTAssertTrue(coordinator.isFocusSessionActive)
        XCTAssertEqual(coordinator.focusSessionRemaining, 1500, accuracy: 0.01)
        XCTAssertEqual(coordinator.websiteShieldPolicy, .lockedByFocus)
        XCTAssertEqual(coordinator.websiteShieldUnlockDate, expectedFocusEnd)
        XCTAssertEqual(try store.loadThrowing().focusSessionEndsAt, expectedFocusEnd)

        // End focus session clears active state and unlocks website shield
        coordinator.endFocusSession()
        XCTAssertFalse(coordinator.isFocusSessionActive)
        XCTAssertEqual(coordinator.focusSessionRemaining, 0)
        XCTAssertEqual(coordinator.websiteShieldPolicy, .allowContinue)
        XCTAssertNil(coordinator.websiteShieldUnlockDate)
        XCTAssertNil(try store.loadThrowing().focusSessionEndsAt)

        // During curfew with an active focus session, curfew takes precedence for policy and unlock date
        let curfewNight = makeLocalDate(year: 2026, month: 11, day: 10, hour: 23, minute: 45)
        let advanceSeconds = curfewNight.timeIntervalSince(timeProvider.currentDate())
        timeProvider.advance(by: advanceSeconds)
        coordinator.startFocusSession(duration: 1800) // ends 00:15, before curfew ends at 06:00

        let expectedCurfewEnd = try XCTUnwrap(
            coordinator.config.focusSchedule.nextCurfewEnd(after: curfewNight)
        )
        XCTAssertTrue(coordinator.isFocusSessionActive)
        XCTAssertTrue(coordinator.isCurfewActive)
        XCTAssertEqual(coordinator.websiteShieldPolicy, .lockedByCurfew)
        XCTAssertEqual(coordinator.websiteShieldUnlockDate, expectedCurfewEnd)
        XCTAssertNotEqual(coordinator.websiteShieldUnlockDate, coordinator.config.focusSessionEndsAt)
    }

    func testCLIArgumentsValueParsing() {
        XCTAssertEqual(
            CLIArguments.value(for: "--config-path", in: ["Grasslook", "--config-path=/tmp/a.json"]),
            "/tmp/a.json"
        )
        XCTAssertEqual(
            CLIArguments.value(for: "settings-tab", in: ["Grasslook", "--settings-tab", "  delays  "]),
            "delays"
        )
        XCTAssertEqual(
            CLIArguments.value(for: "--config-path", in: ["Grasslook", "--config-path=  /tmp/b.json  "]),
            "/tmp/b.json"
        )
        XCTAssertNil(CLIArguments.value(for: "--config-path", in: ["Grasslook", "--open-settings"]))
        XCTAssertNil(CLIArguments.value(for: "--config-path", in: ["Grasslook", "--config-path"]))
        XCTAssertNil(CLIArguments.value(for: "--config-path", in: ["Grasslook", "--config-path="]))
        XCTAssertNil(CLIArguments.value(for: "--config-path", in: ["Grasslook", "--config-path=   "]))
        XCTAssertNil(CLIArguments.value(for: "--config-path", in: ["Grasslook", "--config-path", "   "]))
    }

    func testInterceptionPolicySnapshotEvaluateAcrossAllPhases() throws {
        var config = GrasslookConfig()
        config.focusSchedule = FocusScheduleConfig(isEnabled: true) // dusk 22:00, windDown 23:00-23:30 (20s), curfew 23:30-06:00
        config.blockWebsiteContinue = false
        let shortRule = TargetRule(name: "X", kind: .website(domainPattern: "x.com"), delayDuration: 5.0)
        let longRule = TargetRule(name: "YT", kind: .website(domainPattern: "youtube.com"), delayDuration: 25.0)

        // 1. Daytime (14:00)
        let daytime = makeUTCDate(year: 2026, month: 11, day: 10, hour: 14, minute: 0)
        let daytimeSnapshot = InterceptionPolicySnapshot.evaluate(config: config, at: daytime, calendar: fixedCalendar)
        XCTAssertEqual(daytimeSnapshot.shieldPolicy, .allowContinue)
        XCTAssertFalse(daytimeSnapshot.isFocusSessionActive)
        XCTAssertNil(daytimeSnapshot.unlockDate)
        XCTAssertFalse(daytimeSnapshot.isDuskCueActive)
        XCTAssertNil(daytimeSnapshot.windDownDelayDuration)
        XCTAssertEqual(daytimeSnapshot.effectiveDelay(for: shortRule), 5.0)

        // 2. Dusk cue before wind-down (22:15)
        let dusk = makeUTCDate(year: 2026, month: 11, day: 10, hour: 22, minute: 15)
        let duskSnapshot = InterceptionPolicySnapshot.evaluate(config: config, at: dusk, calendar: fixedCalendar)
        XCTAssertEqual(duskSnapshot.shieldPolicy, .allowContinue)
        XCTAssertFalse(duskSnapshot.isFocusSessionActive)
        XCTAssertNil(duskSnapshot.unlockDate)
        XCTAssertTrue(duskSnapshot.isDuskCueActive)
        XCTAssertNil(duskSnapshot.windDownDelayDuration)
        XCTAssertEqual(duskSnapshot.effectiveDelay(for: shortRule), 5.0)

        // 3. Wind-down (23:10) -> extends short delay to 20s, preserves longer 25s delay
        let windDown = makeUTCDate(year: 2026, month: 11, day: 10, hour: 23, minute: 10)
        let windDownSnapshot = InterceptionPolicySnapshot.evaluate(config: config, at: windDown, calendar: fixedCalendar)
        XCTAssertEqual(windDownSnapshot.shieldPolicy, .allowContinue)
        XCTAssertFalse(windDownSnapshot.isFocusSessionActive)
        XCTAssertNil(windDownSnapshot.unlockDate)
        XCTAssertTrue(windDownSnapshot.isDuskCueActive)
        XCTAssertEqual(windDownSnapshot.windDownDelayDuration, 20.0)
        XCTAssertEqual(windDownSnapshot.effectiveDelay(for: shortRule), 20.0)
        XCTAssertEqual(windDownSnapshot.effectiveDelay(for: longRule), 25.0)

        // 4. Focus session during daytime (14:00, ends 14:30)
        let focusEnd = daytime.addingTimeInterval(1800)
        config.focusSessionEndsAt = focusEnd
        let focusSnapshot = InterceptionPolicySnapshot.evaluate(config: config, at: daytime, calendar: fixedCalendar)
        XCTAssertEqual(focusSnapshot.shieldPolicy, .lockedByFocus)
        XCTAssertTrue(focusSnapshot.isFocusSessionActive)
        XCTAssertEqual(focusSnapshot.unlockDate, focusEnd)
        XCTAssertFalse(focusSnapshot.isDuskCueActive)
        XCTAssertNil(focusSnapshot.windDownDelayDuration)

        // 5. Curfew overrides focus session unlock date and shield policy (23:45)
        let curfew = makeUTCDate(year: 2026, month: 11, day: 10, hour: 23, minute: 45)
        config.focusSessionEndsAt = curfew.addingTimeInterval(1800) // 00:15, earlier than 06:00 curfew end
        let expectedCurfewEnd = try XCTUnwrap(config.focusSchedule.nextCurfewEnd(after: curfew, calendar: fixedCalendar))
        let curfewSnapshot = InterceptionPolicySnapshot.evaluate(config: config, at: curfew, calendar: fixedCalendar)
        XCTAssertEqual(curfewSnapshot.shieldPolicy, .lockedByCurfew)
        XCTAssertTrue(curfewSnapshot.isFocusSessionActive)
        XCTAssertEqual(curfewSnapshot.unlockDate, expectedCurfewEnd)
        XCTAssertTrue(curfewSnapshot.isDuskCueActive)
        XCTAssertNil(curfewSnapshot.windDownDelayDuration)
    }

    @MainActor
    func testCoordinatorUpdateConfigAtomicallyUpdatesServicesAndPersists() throws {
        let configURL = tempDirectory.appendingPathComponent("update-config.json")
        let store = GrasslookConfigStore(fileURL: configURL)
        let coordinator = GrasslookCoordinator(configStore: store)
        defer { coordinator.stop() }

        let customAppRule = TargetRule(name: "Xcode", kind: .application(bundleIdentifier: "com.apple.dt.Xcode"))
        let customBlockRule = TargetRule(name: "HN", kind: .website(domainPattern: "news.ycombinator.com"))

        coordinator.updateConfig { cfg in
            cfg.microInterval = 900
            cfg.microDuration = 30
            cfg.longInterval = 2400
            cfg.longDuration = 240
            cfg.idleThreshold = 120
            cfg.smartPauseEnabled = false
            cfg.preBreakWarningEnabled = false
            cfg.preBreakWarningLeadSeconds = 45
            cfg.targetRules = [customBlockRule]
            cfg.blockingMode = .allowlistDuringFocus
            cfg.allowedRules = [customAppRule]
            cfg.browserEnforcementAction = .closeTab
            cfg.sendCmdWToNonScriptableBrowsers = true
            cfg.isSoundEnabled = false
            cfg.audioVolume = 0.25
        }

        // Live child services reflect updated config
        XCTAssertEqual(coordinator.scheduler.microInterval, 900)
        XCTAssertEqual(coordinator.scheduler.microDuration, 30)
        XCTAssertEqual(coordinator.scheduler.longInterval, 2400)
        XCTAssertEqual(coordinator.scheduler.longDuration, 240)
        XCTAssertEqual(coordinator.scheduler.idleThreshold, 120)
        XCTAssertFalse(coordinator.scheduler.smartPauseEnabled)
        XCTAssertFalse(coordinator.scheduler.preBreakWarningEnabled)
        XCTAssertEqual(coordinator.scheduler.preBreakWarningLeadSeconds, 45)

        XCTAssertEqual(coordinator.interception.rules, [customBlockRule])
        XCTAssertEqual(coordinator.interception.blockingMode, .allowlistDuringFocus)
        XCTAssertEqual(coordinator.interception.allowedRules, [customAppRule])
        XCTAssertEqual(coordinator.interception.browserEnforcementAction, .closeTab)
        XCTAssertTrue(coordinator.interception.sendCmdWToNonScriptableBrowsers)

        XCTAssertFalse(coordinator.audio.isSoundEnabled)
        XCTAssertEqual(coordinator.audio.volume, 0.25, accuracy: 0.0001)

        // Persisted JSON matches updated config
        let reloaded = try store.loadThrowing()
        XCTAssertEqual(reloaded.microInterval, 900)
        XCTAssertEqual(reloaded.blockingMode, .allowlistDuringFocus)
        XCTAssertEqual(reloaded.allowedRules, [customAppRule])
        XCTAssertEqual(reloaded.browserEnforcementAction, .closeTab)
        XCTAssertFalse(reloaded.isSoundEnabled)
        XCTAssertEqual(reloaded.audioVolume, 0.25, accuracy: 0.0001)
    }

    @MainActor
    func testCoordinatorFocusMinutesRemainingAccurateWhenPausedOrIdle() throws {
        let configURL = tempDirectory.appendingPathComponent("focus-minutes.json")
        let now = makeLocalDate(year: 2026, month: 11, day: 10, hour: 14, minute: 0)
        let timeProvider = MockTimeProvider(initialDate: now)
        let store = GrasslookConfigStore(fileURL: configURL, dateProvider: { timeProvider.currentDate() })

        // Pre-seed an active 15m focus session on disk and verify hydration while scheduler is .idle
        var initialConfig = GrasslookConfig()
        initialConfig.focusSessionEndsAt = now.addingTimeInterval(900)
        try store.save(initialConfig)

        let coordinator = GrasslookCoordinator(
            configStore: store,
            dateProvider: { timeProvider.currentDate() }
        )
        defer { coordinator.stop() }

        XCTAssertEqual(coordinator.focusMinutesRemaining, 15)
        coordinator.scheduler.stop()
        XCTAssertEqual(coordinator.scheduler.state, .idle)
        XCTAssertEqual(coordinator.focusMinutesRemaining, 15)

        // Start a 25m focus session, then pause and stop scheduler — focusMinutesRemaining must stay accurate
        coordinator.startFocusSession(duration: 1500)
        XCTAssertEqual(coordinator.focusMinutesRemaining, 25)

        coordinator.scheduler.pause(for: 3600)
        XCTAssertTrue(coordinator.scheduler.state.isPaused)
        XCTAssertEqual(coordinator.focusMinutesRemaining, 25)

        coordinator.scheduler.stop()
        XCTAssertEqual(coordinator.scheduler.state, .idle)
        XCTAssertEqual(coordinator.focusMinutesRemaining, 25)

        coordinator.endFocusSession()
        XCTAssertNil(coordinator.focusMinutesRemaining)
    }

    // MARK: - Helpers

    private func makeUTCDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = 0
        components.timeZone = TimeZone(secondsFromGMT: 0)
        return fixedCalendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }

    private func makeLocalDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = 0
        return Calendar.current.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }
}
