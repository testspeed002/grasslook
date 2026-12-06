// Unit tests for shield URL validation, zero-blur shield HTML, MockBrowserMonitor, and BrowserPermissionChecker.

import AppKit
import XCTest
@testable import Grasslook

final class BrowserEnforcementTests: XCTestCase {
    // MARK: - Return URL & Shield URL Validation

    func testValidatedReturnURLAllowsHTTPAndHTTPS() {
        let httpURL = BrowserMonitor.validatedReturnURL(from: "http://example.com/path?a=1")
        let httpsURL = BrowserMonitor.validatedReturnURL(from: "  https://news.ycombinator.com/item?id=42  ")

        XCTAssertEqual(httpURL?.absoluteString, "http://example.com/path?a=1")
        XCTAssertEqual(httpsURL?.absoluteString, "https://news.ycombinator.com/item?id=42")
    }

    func testValidatedReturnURLRejectsUnsafeAndMalformedSchemes() {
        let rejectedInputs: [String?] = [
            nil,
            "",
            "   ",
            "javascript:alert(1)",
            "JAVASCRIPT:void(0)",
            "data:text/html,<script>alert(1)</script>",
            "file:///etc/passwd",
            "ftp://example.com/file",
            "https://",
            "not a url at all"
        ]

        for rawInput in rejectedInputs {
            XCTAssertNil(
                BrowserMonitor.validatedReturnURL(from: rawInput),
                "Expected unsafe or malformed input to be rejected: \(String(describing: rawInput))"
            )
        }
    }

    func testBuildShieldURLIncludesValidatedFromAndRuleParameters() throws {
        let shieldFile = URL(fileURLWithPath: "/tmp/shield.html")
        let blocked = try XCTUnwrap(URL(string: "https://x.com/home"))

        let built = try XCTUnwrap(
            BrowserMonitor.buildShieldURL(
                blockedURL: blocked,
                ruleName: "Social Media",
                shieldFileURL: shieldFile
            )
        )

        let queryMap = queryDictionary(for: built)

        XCTAssertEqual(built.path, "/tmp/shield.html")
        XCTAssertEqual(queryMap["from"], "https://x.com/home")
        XCTAssertEqual(queryMap["rule"], "Social Media")
        XCTAssertNil(queryMap["locked"])
    }

    func testBuildShieldURLForLockedFocusAndCurfewOmitsFrom() throws {
        let shieldFile = URL(fileURLWithPath: "/tmp/shield.html")
        let blocked = try XCTUnwrap(URL(string: "https://x.com/home"))

        let focusURL = try XCTUnwrap(
            BrowserMonitor.buildShieldURL(
                blockedURL: blocked,
                ruleName: "Social Media",
                shieldPolicy: .lockedByFocus,
                shieldFileURL: shieldFile
            )
        )
        let focusItems = try XCTUnwrap(URLComponents(url: focusURL, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertNil(focusItems.first(where: { $0.name == "from" }))
        XCTAssertEqual(focusItems.first(where: { $0.name == "locked" })?.value, "focus")
        XCTAssertEqual(focusItems.first(where: { $0.name == "rule" })?.value, "Social Media")
        XCTAssertNil(BrowserMonitor.shieldReturnURL(from: focusURL, expectedShieldFileURL: shieldFile))

        let curfewURL = try XCTUnwrap(
            BrowserMonitor.buildShieldURL(
                blockedURL: blocked,
                ruleName: "Social Media",
                shieldPolicy: .lockedByCurfew,
                shieldFileURL: shieldFile
            )
        )
        let curfewItems = try XCTUnwrap(URLComponents(url: curfewURL, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertNil(curfewItems.first(where: { $0.name == "from" }))
        XCTAssertEqual(curfewItems.first(where: { $0.name == "locked" })?.value, "curfew")
        XCTAssertNil(BrowserMonitor.shieldReturnURL(from: curfewURL, expectedShieldFileURL: shieldFile))
    }

    func testIsShieldURLAndShieldReturnURLValidation() throws {
        let expectedShield = URL(fileURLWithPath: "/tmp/Resources/shield.html")
        let unlocked = try XCTUnwrap(URL(string: "file:///tmp/Resources/shield.html?from=https%3A%2F%2Fx.com%2Fhome&rule=X"))
        let spoofed = try XCTUnwrap(URL(string: "file:///tmp/spoofed/shield.html?from=https%3A%2F%2Fx.com%2Fhome&rule=X"))
        let focusLocked = try XCTUnwrap(URL(string: "file:///tmp/Resources/shield.html?from=https%3A%2F%2Fx.com%2Fhome&locked=focus"))
        let unsafeFrom = try XCTUnwrap(URL(string: "file:///tmp/Resources/shield.html?from=javascript:alert(1)"))
        let otherFile = URL(fileURLWithPath: "/tmp/index.html")
        let webURL = try XCTUnwrap(URL(string: "https://x.com/home"))

        XCTAssertTrue(BrowserMonitor.isShieldURL(unlocked, expectedShieldFileURL: expectedShield))
        XCTAssertEqual(
            BrowserMonitor.shieldReturnURL(from: unlocked, expectedShieldFileURL: expectedShield)?.absoluteString,
            "https://x.com/home"
        )
        XCTAssertFalse(BrowserMonitor.isShieldURL(spoofed, expectedShieldFileURL: expectedShield))
        XCTAssertNil(BrowserMonitor.shieldReturnURL(from: spoofed, expectedShieldFileURL: expectedShield))
        XCTAssertNil(BrowserMonitor.shieldReturnURL(from: focusLocked, expectedShieldFileURL: expectedShield))
        XCTAssertNil(BrowserMonitor.shieldReturnURL(from: unsafeFrom, expectedShieldFileURL: expectedShield))
        XCTAssertFalse(BrowserMonitor.isShieldURL(otherFile, expectedShieldFileURL: expectedShield))
        XCTAssertNil(BrowserMonitor.shieldReturnURL(from: otherFile, expectedShieldFileURL: expectedShield))
        XCTAssertFalse(BrowserMonitor.isShieldURL(webURL, expectedShieldFileURL: expectedShield))

        if let bundleShield = Bundle.main.url(forResource: "shield", withExtension: "html") {
            XCTAssertTrue(BrowserMonitor.isShieldURL(bundleShield))
            XCTAssertFalse(BrowserMonitor.isShieldURL(spoofed))
        }
    }

    func testNormalizeURLStringHandlesUppercaseSchemes() {
        let upperHTTP = BrowserMonitor.normalizeURLString("HTTP://EXAMPLE.COM")
        XCTAssertEqual(upperHTTP?.scheme?.lowercased(), "http")
        XCTAssertEqual(upperHTTP?.host?.lowercased(), "example.com")

        let upperHTTPS = BrowserMonitor.normalizeURLString("HTTPS://X.COM/home")
        XCTAssertEqual(upperHTTPS?.scheme?.lowercased(), "https")
        XCTAssertEqual(upperHTTPS?.host?.lowercased(), "x.com")

        let bareHost = BrowserMonitor.normalizeURLString("example.com/path")
        XCTAssertEqual(bareHost?.absoluteString, "https://example.com/path")
    }

    func testBuildShieldURLOmitsUnsafeBlockedURLScheme() throws {
        let shieldFile = URL(fileURLWithPath: "/tmp/shield.html")
        let unsafeBlocked = try XCTUnwrap(URL(string: "javascript:alert(1)"))

        let built = try XCTUnwrap(
            BrowserMonitor.buildShieldURL(
                blockedURL: unsafeBlocked,
                ruleName: "Focus",
                shieldFileURL: shieldFile
            )
        )

        let components = try XCTUnwrap(URLComponents(url: built, resolvingAgainstBaseURL: false))
        let queryNames = Set((components.queryItems ?? []).map { $0.name })
        XCTAssertFalse(queryNames.contains("from"))
        XCTAssertTrue(queryNames.contains("rule"))
    }

    func testBuildShieldURLIncludesUntilEpochMillisAndConditionalDelay() throws {
        let shieldFile = URL(fileURLWithPath: "/tmp/shield.html")
        let blocked = try XCTUnwrap(URL(string: "https://x.com/home"))
        let unlockAt = Date(timeIntervalSince1970: 1_795_420_000.25)
        let expectedUntil = String(Int64((unlockAt.timeIntervalSince1970 * 1000.0).rounded()))

        // Unlocked with positive fractional delay -> includes from, delay (ceil), and until
        let unlockedDelayed = try XCTUnwrap(
            BrowserMonitor.buildShieldURL(
                blockedURL: blocked,
                ruleName: "Social Media",
                shieldPolicy: .allowContinue,
                unlockAt: unlockAt,
                delaySeconds: 4.2,
                shieldFileURL: shieldFile
            )
        )
        let unlockedDelayedMap = queryDictionary(for: unlockedDelayed)
        XCTAssertEqual(unlockedDelayedMap["from"], "https://x.com/home")
        XCTAssertEqual(unlockedDelayedMap["delay"], "5")
        XCTAssertEqual(unlockedDelayedMap["until"], expectedUntil)
        XCTAssertNil(unlockedDelayedMap["locked"])

        // Unlocked with zero or negative delay -> omits delay
        for nonPositiveDelay in [0.0, -2.5] {
            let url = try XCTUnwrap(
                BrowserMonitor.buildShieldURL(
                    blockedURL: blocked,
                    ruleName: "Social Media",
                    shieldPolicy: .allowContinue,
                    unlockAt: unlockAt,
                    delaySeconds: nonPositiveDelay,
                    shieldFileURL: shieldFile
                )
            )
            let map = queryDictionary(for: url)
            XCTAssertNil(map["delay"], "Expected delay to be omitted for \(nonPositiveDelay)")
            XCTAssertEqual(map["until"], expectedUntil)
            XCTAssertEqual(map["from"], "https://x.com/home")
        }

        // Locked by focus or curfew -> omits delay and from even when delaySeconds > 0, preserves until
        for (policy, expectedLockedValue) in [
            (WebsiteShieldAccessPolicy.lockedByFocus, "focus"),
            (WebsiteShieldAccessPolicy.lockedByCurfew, "curfew")
        ] {
            let lockedURL = try XCTUnwrap(
                BrowserMonitor.buildShieldURL(
                    blockedURL: blocked,
                    ruleName: "Social Media",
                    shieldPolicy: policy,
                    unlockAt: unlockAt,
                    delaySeconds: 15.0,
                    shieldFileURL: shieldFile
                )
            )
            let lockedMap = queryDictionary(for: lockedURL)
            XCTAssertEqual(lockedMap["locked"], expectedLockedValue)
            XCTAssertEqual(lockedMap["until"], expectedUntil)
            XCTAssertNil(lockedMap["delay"])
            XCTAssertNil(lockedMap["from"])
        }
    }

    func testBuildShieldURLIncludesDuskQueryParameterWhenSpecified() throws {
        let shieldFile = URL(fileURLWithPath: "/tmp/shield.html")
        let blocked = try XCTUnwrap(URL(string: "https://x.com/home"))

        let duskOnURL = try XCTUnwrap(
            BrowserMonitor.buildShieldURL(
                blockedURL: blocked,
                ruleName: "Social Media",
                isDuskCueActive: true,
                shieldFileURL: shieldFile
            )
        )
        XCTAssertEqual(queryDictionary(for: duskOnURL)["dusk"], "1")

        let duskOffURL = try XCTUnwrap(
            BrowserMonitor.buildShieldURL(
                blockedURL: blocked,
                ruleName: "Social Media",
                isDuskCueActive: false,
                shieldFileURL: shieldFile
            )
        )
        XCTAssertEqual(queryDictionary(for: duskOffURL)["dusk"], "0")

        let duskNilURL = try XCTUnwrap(
            BrowserMonitor.buildShieldURL(
                blockedURL: blocked,
                ruleName: "Social Media",
                isDuskCueActive: nil,
                shieldFileURL: shieldFile
            )
        )
        XCTAssertNil(queryDictionary(for: duskNilURL)["dusk"])
    }

    private func queryDictionary(for url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.compactMap { item in
            item.value.map { (item.name, $0) }
        })
    }

    // MARK: - Zero-CSS-Blur Static Assertion

    func testShieldHTMLHasZeroCSSBlurFiltersAndStrictSchemeValidation() throws {
        let testsFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testsFileURL.deletingLastPathComponent().deletingLastPathComponent()
        let shieldHTMLURL = repoRoot
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("shield.html", isDirectory: false)

        let html = try String(contentsOf: shieldHTMLURL, encoding: .utf8)

        XCTAssertFalse(html.contains("filter:"), "Resources/shield.html must not contain CSS filter:")
        XCTAssertFalse(html.contains("backdrop-filter:"), "Resources/shield.html must not contain CSS backdrop-filter:")
        XCTAssertFalse(html.contains("innerHTML"), "Resources/shield.html must not use innerHTML")
        XCTAssertTrue(html.contains("shield-bg.jpg"), "Resources/shield.html should reference relative shield-bg.jpg")
        XCTAssertTrue(html.contains("http:") && html.contains("https:"), "Resources/shield.html must validate http/https schemes")
        XCTAssertTrue(html.contains("locked") && html.contains("\"curfew\"") && html.contains("\"focus\""), "Resources/shield.html must handle focus and curfew lock modes")
        XCTAssertFalse(html.contains("Math.min(30"), "Resources/shield.html must not silently cap delay at 30s")
        XCTAssertTrue(html.contains("Session ended. Close this tab and open the site again."), "Resources/shield.html must not advise reloading a locked shield tab")
        XCTAssertFalse(html.contains("id=\"unlock-status\" class=\"unlock-status\" aria-live=\"polite\""), "Resources/shield.html must not spam VoiceOver every second on #unlock-status")
    }

    // MARK: - MockBrowserMonitor Async Extraction & Enforcement

    func testMockBrowserMonitorExtractionAndEnforcementRecording() async throws {
        let targetURL = try XCTUnwrap(URL(string: "https://reddit.com/r/swift"))
        let shieldURL = URL(fileURLWithPath: "/tmp/shield.html")
        let mock = MockBrowserMonitor(
            mockURL: targetURL,
            supportedBundleIds: ["com.google.Chrome"],
            mockResult: .redirectedToShield(shieldURL)
        )

        let isChromeSupported = await mock.isSupportedBrowser(bundleIdentifier: "com.google.Chrome")
        XCTAssertTrue(isChromeSupported)

        await mock.registerCustomBrowser(bundleIdentifier: "com.custom.browser")
        let isCustomSupported = await mock.isSupportedBrowser(bundleIdentifier: "com.custom.browser")
        XCTAssertTrue(isCustomSupported)

        let extracted = await mock.extractActiveURL(from: NSRunningApplication.current)
        XCTAssertEqual(extracted, targetURL)

        let options = BrowserEnforcementOptions(
            action: .redirectToShield,
            sendCmdWToNonScriptable: false,
            ruleName: "Reddit",
            blockedURL: targetURL
        )
        let result = await mock.enforceBlock(on: NSRunningApplication.current, options: options)

        XCTAssertEqual(result, .redirectedToShield(shieldURL))
        XCTAssertTrue(mock.didCallEnforceBlock)
        XCTAssertEqual(mock.lastEnforcedOptions, options)
        XCTAssertEqual(mock.enforcedCalls.count, 1)
    }

    // MARK: - BrowserPermissionChecker

    func testPermissionCheckerReturnsNotApplicableForNonScriptableEngines() async {
        let checker = BrowserPermissionChecker()
        let firefox = BrowserProfile(
            bundleIdentifier: "org.mozilla.firefox",
            displayName: "Firefox",
            engine: .gecko,
            scriptingDialect: .none
        )
        let electronApp = BrowserProfile(
            bundleIdentifier: "com.electron.sample",
            displayName: "Electron Browser",
            engine: .electron,
            scriptingDialect: .none
        )

        let firefoxStatus = await checker.checkStatus(for: firefox)
        let electronStatus = await checker.checkStatus(for: electronApp)

        XCTAssertEqual(firefoxStatus, .notApplicable)
        XCTAssertEqual(firefoxStatus.displayName, "AX Only")
        XCTAssertEqual(electronStatus, .notApplicable)

        let snapshots = await checker.checkStatuses(for: [firefox, electronApp])
        XCTAssertEqual(snapshots.count, 2)
        XCTAssertEqual(snapshots[0].profile.bundleIdentifier, "org.mozilla.firefox")
        XCTAssertEqual(snapshots[0].automationStatus, .notApplicable)
        XCTAssertEqual(snapshots[1].profile.bundleIdentifier, "com.electron.sample")
        XCTAssertEqual(snapshots[1].automationStatus, .notApplicable)
    }
}
