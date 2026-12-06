// Async actor-backed browser URL extraction and distraction enforcement engine.

import AppKit
import ApplicationServices
import Foundation
import os

/// Configures how a distracting browser tab is handled when blocked.
public struct BrowserEnforcementOptions: Sendable, Equatable {
    public let action: BrowserEnforcementAction
    public let sendCmdWToNonScriptable: Bool
    public let ruleName: String?
    public let blockedURL: URL?
    public let shieldPolicy: WebsiteShieldAccessPolicy
    public let unlockAt: Date?
    public let delaySeconds: TimeInterval?
    public let isDuskCueActive: Bool

    /// Creates browser enforcement options for a block event.
    public init(
        action: BrowserEnforcementAction = .redirectToShield,
        sendCmdWToNonScriptable: Bool = false,
        ruleName: String? = nil,
        blockedURL: URL? = nil,
        shieldPolicy: WebsiteShieldAccessPolicy = .allowContinue,
        unlockAt: Date? = nil,
        delaySeconds: TimeInterval? = nil,
        isDuskCueActive: Bool = false
    ) {
        self.action = action
        self.sendCmdWToNonScriptable = sendCmdWToNonScriptable
        self.ruleName = ruleName
        self.blockedURL = blockedURL
        self.shieldPolicy = shieldPolicy
        self.unlockAt = unlockAt
        self.delaySeconds = delaySeconds
        self.isDuskCueActive = isDuskCueActive
    }
}

/// Outcome returned after enforcing a block on a browser application.
public enum BrowserEnforcementResult: Sendable, Equatable {
    case redirectedToShield(URL)
    case closedTabViaAppleScript
    case sentCmdW
    case hidApplication
    case noAction
}

/// Asynchronous interface for inspecting active browser URLs and enforcing blocks.
public protocol BrowserMonitorProtocol: Sendable {
    func isSupportedBrowser(bundleIdentifier: String) async -> Bool
    func registerCustomBrowser(bundleIdentifier: String) async
    func extractActiveURL(from application: NSRunningApplication) async -> URL?
    func enforceBlock(on application: NSRunningApplication, options: BrowserEnforcementOptions) async -> BrowserEnforcementResult
}

/// Universal async browser monitor using AppleScript caching and bounded AXUIElement fallback.
public final class BrowserMonitor: BrowserMonitorProtocol, Sendable {
    private let discovery: BrowserDiscovery
    private let shieldResourceURL: URL?
    private let worker: BrowserMonitorWorker

    /// Creates a browser monitor backed by `BrowserDiscovery` and an internal actor worker.
    public init(
        discovery: BrowserDiscovery = .shared,
        customBrowserBundleIds: Set<String> = [],
        shieldResourceURL: URL? = nil
    ) {
        self.discovery = discovery
        self.shieldResourceURL = shieldResourceURL
        self.worker = BrowserMonitorWorker()
        for bundleID in customBrowserBundleIds {
            discovery.registerCustomBrowser(bundleIdentifier: bundleID)
        }
    }

    /// Returns whether the bundle identifier belongs to a known or custom browser.
    public func isSupportedBrowser(bundleIdentifier: String) async -> Bool {
        discovery.isBrowser(bundleIdentifier: bundleIdentifier)
    }

    /// Registers an additional browser bundle identifier at runtime.
    public func registerCustomBrowser(bundleIdentifier: String) async {
        discovery.registerCustomBrowser(bundleIdentifier: bundleIdentifier)
    }

    /// Extracts the active tab URL from a running browser using AppleScript first, then AX fallback.
    public func extractActiveURL(from application: NSRunningApplication) async -> URL? {
        guard let bundleIdentifier = application.bundleIdentifier,
              let profile = discovery.profile(for: bundleIdentifier) else {
            return nil
        }

        if profile.scriptingDialect.isScriptable {
            if let scriptURL = await worker.extractURL(
                bundleIdentifier: profile.bundleIdentifier,
                dialect: profile.scriptingDialect,
                expectedShieldFileURL: shieldResourceURL
            ) {
                return scriptURL
            }
        }

        return await worker.extractURLViaAccessibility(
            pid: application.processIdentifier,
            requiresManualAccessibility: profile.requiresManualAccessibility,
            requiresEnhancedUserInterface: profile.requiresEnhancedUserInterface,
            expectedShieldFileURL: shieldResourceURL
        )
    }

    /// Enforces a block on the active tab or window of a running browser application.
    public func enforceBlock(
        on application: NSRunningApplication,
        options: BrowserEnforcementOptions
    ) async -> BrowserEnforcementResult {
        guard let bundleIdentifier = application.bundleIdentifier else {
            return .noAction
        }

        let profile = discovery.profile(for: bundleIdentifier)

        if options.action == .redirectToShield,
           let profile,
           profile.supportsInPlaceRedirect,
           let shieldURL = Self.buildShieldURL(
               blockedURL: options.blockedURL,
               ruleName: options.ruleName,
               shieldPolicy: options.shieldPolicy,
               unlockAt: options.unlockAt,
               delaySeconds: options.delaySeconds,
               isDuskCueActive: options.isDuskCueActive,
               shieldFileURL: shieldResourceURL
           ) {
            let redirected = await worker.redirectActiveTab(
                bundleIdentifier: profile.bundleIdentifier,
                dialect: profile.scriptingDialect,
                targetURL: shieldURL
            )
            if redirected {
                return .redirectedToShield(shieldURL)
            }
        }

        if options.action == .closeTab,
           let profile,
           profile.scriptingDialect.isScriptable {
            let closed = await worker.closeActiveTab(
                bundleIdentifier: profile.bundleIdentifier,
                dialect: profile.scriptingDialect
            )
            if closed {
                return .closedTabViaAppleScript
            }
        }

        if options.sendCmdWToNonScriptable && AXIsProcessTrusted() {
            let isFrontmost = await MainActor.run { application.isActive }
            if isFrontmost, await worker.sendCmdWShortcut(to: application.processIdentifier) {
                return .sentCmdW
            }
        }

        await MainActor.run {
            _ = application.hide()
        }
        return .hidApplication
    }

    /// Builds a local `shield.html` URL with validated policy, `from`, `rule`, `until`, `delay`, and `dusk` query parameters.
    public static func buildShieldURL(
        blockedURL: URL?,
        ruleName: String?,
        shieldPolicy: WebsiteShieldAccessPolicy = .allowContinue,
        unlockAt: Date? = nil,
        delaySeconds: TimeInterval? = nil,
        isDuskCueActive: Bool? = nil,
        shieldFileURL: URL? = nil
    ) -> URL? {
        guard let baseURL = shieldFileURL ?? Bundle.main.url(forResource: "shield", withExtension: "html"),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return nil
        }

        var queryItems: [URLQueryItem] = []

        if shieldPolicy.allowsContinue {
            if let blockedURL,
               let safeReturnURL = validatedReturnURL(from: blockedURL.absoluteString) {
                queryItems.append(URLQueryItem(name: "from", value: safeReturnURL.absoluteString))
            }
            if let delaySeconds, delaySeconds > 0 {
                queryItems.append(URLQueryItem(name: "delay", value: String(Int(ceil(delaySeconds)))))
            }
        } else if let lockedValue = shieldPolicy.lockedQueryValue {
            queryItems.append(URLQueryItem(name: "locked", value: lockedValue))
        }

        if let unlockAt {
            let unlockMillis = Int64((unlockAt.timeIntervalSince1970 * 1000.0).rounded())
            queryItems.append(URLQueryItem(name: "until", value: String(unlockMillis)))
        }

        if let isDuskCueActive {
            queryItems.append(URLQueryItem(name: "dusk", value: isDuskCueActive ? "1" : "0"))
        }

        if let ruleName {
            let trimmedRule = ruleName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedRule.isEmpty {
                queryItems.append(URLQueryItem(name: "rule", value: trimmedRule))
            }
        }

        components.queryItems = queryItems.isEmpty ? nil : queryItems
        return components.url
    }

    /// Returns true if `url` points to Grasslook's local `shield.html` resource.
    public static func isShieldURL(
        _ url: URL,
        expectedShieldFileURL: URL? = nil
    ) -> Bool {
        guard url.isFileURL, url.lastPathComponent.lowercased() == "shield.html" else {
            return false
        }
        guard let expected = expectedShieldFileURL ?? Bundle.main.url(forResource: "shield", withExtension: "html") else {
            return true
        }
        return canonicalFilePath(for: url) == canonicalFilePath(for: expected)
    }

    private static func canonicalFilePath(for url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Extracts the validated `from` destination from an unlocked `shield.html` URL.
    public static func shieldReturnURL(
        from shieldURL: URL,
        expectedShieldFileURL: URL? = nil
    ) -> URL? {
        guard isShieldURL(shieldURL, expectedShieldFileURL: expectedShieldFileURL),
              let components = URLComponents(url: shieldURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let items = components.queryItems ?? []
        if items.contains(where: {
            $0.name == "locked" && !($0.value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        }) {
            return nil
        }
        let fromValue = items.first(where: { $0.name == "from" })?.value
        return validatedReturnURL(from: fromValue)
    }

    /// Normalizes a raw browser URL string from AppleScript or Accessibility APIs.
    internal static func normalizeURLString(
        _ raw: String,
        expectedShieldFileURL: URL? = nil
    ) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lowercased = trimmed.lowercased()
        if lowercased.hasPrefix("http://") || lowercased.hasPrefix("https://") {
            return URL(string: trimmed)
        }

        if lowercased.hasPrefix("file://"),
           let fileURL = URL(string: trimmed),
           isShieldURL(fileURL, expectedShieldFileURL: expectedShieldFileURL) {
            return fileURL
        }

        if trimmed.contains(".") && !trimmed.contains(" ") && !trimmed.contains("://") {
            return URL(string: "https://" + trimmed)
        }

        return nil
    }

    /// Validates that a raw return URL uses `http:` or `https:` and includes a non-empty host.
    public static func validatedReturnURL(from rawValue: String?) -> URL? {
        guard let rawValue else { return nil }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }
}

/// Isolated actor executing AppleScript (with compiled caching) and AXUIElement queries off `@MainActor`.
private actor BrowserMonitorWorker {
    private enum ScriptAction: Hashable, Sendable {
        case extractURL(AppleScriptDialect)
        case closeTab(AppleScriptDialect)
    }

    private struct ScriptCacheKey: Hashable, Sendable {
        let bundleIdentifier: String
        let action: ScriptAction
    }

    private var scriptCache: [ScriptCacheKey: NSAppleScript] = [:]
    private let logger = Logger(subsystem: "com.grasslook.app", category: "BrowserMonitor")

    func extractURL(
        bundleIdentifier: String,
        dialect: AppleScriptDialect,
        expectedShieldFileURL: URL? = nil
    ) -> URL? {
        guard dialect.isScriptable else { return nil }
        let key = ScriptCacheKey(
            bundleIdentifier: bundleIdentifier.lowercased(),
            action: .extractURL(dialect)
        )
        let source = extractScriptSource(bundleIdentifier: bundleIdentifier, dialect: dialect)
        guard let script = compiledScript(for: key, source: source) else {
            return nil
        }

        var errorDict: NSDictionary?
        let result = script.executeAndReturnError(&errorDict)
        if let errorDict {
            logAppleScriptError(errorDict, bundleIdentifier: bundleIdentifier, operation: "extractURL")
            return nil
        }

        guard let rawURL = result.stringValue else { return nil }
        return BrowserMonitor.normalizeURLString(rawURL, expectedShieldFileURL: expectedShieldFileURL)
    }

    func redirectActiveTab(
        bundleIdentifier: String,
        dialect: AppleScriptDialect,
        targetURL: URL
    ) -> Bool {
        let escapedBundleID = Self.escapeAppleScriptString(bundleIdentifier)
        let escapedURL = Self.escapeAppleScriptString(targetURL.absoluteString)

        let source: String
        switch dialect {
        case .chromiumActiveTab:
            source = """
            if application id "\(escapedBundleID)" is running then
                tell application id "\(escapedBundleID)"
                    if (count of windows) > 0 then
                        set URL of active tab of front window to "\(escapedURL)"
                        return true
                    end if
                end tell
            end if
            return false
            """
        case .safariCurrentTab:
            source = """
            if application id "\(escapedBundleID)" is running then
                tell application id "\(escapedBundleID)"
                    if (count of windows) > 0 then
                        set URL of current tab of front window to "\(escapedURL)"
                        return true
                    end if
                end tell
            end if
            return false
            """
        case .documentURL, .none:
            return false
        }

        guard let script = NSAppleScript(source: source) else { return false }
        var errorDict: NSDictionary?
        let result = script.executeAndReturnError(&errorDict)
        if let errorDict {
            logAppleScriptError(errorDict, bundleIdentifier: bundleIdentifier, operation: "redirectActiveTab")
            return false
        }
        return result.booleanValue
    }

    func closeActiveTab(bundleIdentifier: String, dialect: AppleScriptDialect) -> Bool {
        guard dialect.isScriptable else { return false }
        let key = ScriptCacheKey(
            bundleIdentifier: bundleIdentifier.lowercased(),
            action: .closeTab(dialect)
        )
        let source = closeTabScriptSource(bundleIdentifier: bundleIdentifier, dialect: dialect)
        guard let script = compiledScript(for: key, source: source) else {
            return false
        }

        var errorDict: NSDictionary?
        let result = script.executeAndReturnError(&errorDict)
        if let errorDict {
            logAppleScriptError(errorDict, bundleIdentifier: bundleIdentifier, operation: "closeActiveTab")
            return false
        }
        return result.booleanValue
    }

    func extractURLViaAccessibility(
        pid: pid_t,
        requiresManualAccessibility: Bool,
        requiresEnhancedUserInterface: Bool,
        expectedShieldFileURL: URL? = nil
    ) -> URL? {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.5)

        if requiresManualAccessibility {
            AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        if requiresEnhancedUserInterface {
            AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }

        guard let windowElement = copyAXUIElementAttribute(kAXFocusedWindowAttribute as CFString, from: appElement) else {
            return nil
        }

        if let docString = copyStringAttribute("AXDocument" as CFString, from: windowElement),
           let url = BrowserMonitor.normalizeURLString(docString, expectedShieldFileURL: expectedShieldFileURL) {
            return url
        }

        if let windowURLString = copyStringAttribute("AXURL" as CFString, from: windowElement),
           let url = BrowserMonitor.normalizeURLString(windowURLString, expectedShieldFileURL: expectedShieldFileURL) {
            return url
        }

        return boundedBFSURL(
            in: windowElement,
            maxDepth: 8,
            maxNodes: 120,
            expectedShieldFileURL: expectedShieldFileURL
        )
    }

    func sendCmdWShortcut(to pid: pid_t) -> Bool {
        guard let source = CGEventSource(stateID: .privateState) else {
            return false
        }
        let wKeyCode: CGKeyCode = 13
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: wKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: wKeyCode, keyDown: false) else {
            return false
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.postToPid(pid)
        keyUp.postToPid(pid)
        return true
    }

    // MARK: - AppleScript Helpers

    private func compiledScript(for key: ScriptCacheKey, source: String) -> NSAppleScript? {
        if let cached = scriptCache[key] {
            return cached
        }
        guard let script = NSAppleScript(source: source) else {
            return nil
        }
        var compileError: NSDictionary?
        if script.compileAndReturnError(&compileError) {
            scriptCache[key] = script
            return script
        }
        return nil
    }

    private func extractScriptSource(bundleIdentifier: String, dialect: AppleScriptDialect) -> String {
        let escapedID = Self.escapeAppleScriptString(bundleIdentifier)
        switch dialect {
        case .safariCurrentTab:
            return """
            if application id "\(escapedID)" is running then
                tell application id "\(escapedID)"
                    if (count of windows) > 0 then
                        return URL of current tab of front window
                    end if
                end tell
            end if
            """
        case .chromiumActiveTab:
            return """
            if application id "\(escapedID)" is running then
                tell application id "\(escapedID)"
                    if (count of windows) > 0 then
                        return URL of active tab of front window
                    end if
                end tell
            end if
            """
        case .documentURL:
            return """
            if application id "\(escapedID)" is running then
                tell application id "\(escapedID)"
                    if (count of documents) > 0 then
                        return URL of document 1
                    else if (count of windows) > 0 then
                        return URL of front window
                    end if
                end tell
            end if
            """
        case .none:
            return ""
        }
    }

    private func closeTabScriptSource(bundleIdentifier: String, dialect: AppleScriptDialect) -> String {
        let escapedID = Self.escapeAppleScriptString(bundleIdentifier)
        switch dialect {
        case .safariCurrentTab:
            return """
            if application id "\(escapedID)" is running then
                tell application id "\(escapedID)"
                    if (count of windows) > 0 then
                        tell front window
                            set targetTab to current tab
                            make new tab with properties {URL:"about:blank"}
                            close targetTab
                            return true
                        end tell
                    end if
                end tell
            end if
            return false
            """
        case .chromiumActiveTab:
            return """
            if application id "\(escapedID)" is running then
                tell application id "\(escapedID)"
                    if (count of windows) > 0 then
                        tell front window
                            set targetTab to active tab
                            make new tab at end of tabs with properties {URL:"about:blank"}
                            close targetTab
                            return true
                        end tell
                    end if
                end tell
            end if
            return false
            """
        case .documentURL:
            return """
            if application id "\(escapedID)" is running then
                tell application id "\(escapedID)"
                    if (count of documents) > 0 then
                        set URL of document 1 to "about:blank"
                        return true
                    end if
                end tell
            end if
            return false
            """
        case .none:
            return ""
        }
    }

    private func logAppleScriptError(_ errorDict: NSDictionary, bundleIdentifier: String, operation: String) {
        let errorCode = (errorDict[NSAppleScript.errorNumber] as? Int) ?? 0
        if errorCode == -1743 {
            logger.debug("AppleEvents permission denied (-1743) for \(bundleIdentifier, privacy: .public) during \(operation, privacy: .public); falling back")
        } else {
            let message = (errorDict[NSAppleScript.errorMessage] as? String) ?? "unknown error"
            logger.debug("AppleScript error \(errorCode) for \(bundleIdentifier, privacy: .public) during \(operation, privacy: .public): \(message, privacy: .public)")
        }
    }

    private static func escapeAppleScriptString(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    // MARK: - Accessibility BFS Helpers

    private func boundedBFSURL(
        in rootWindow: AXUIElement,
        maxDepth: Int,
        maxNodes: Int,
        expectedShieldFileURL: URL? = nil
    ) -> URL? {
        var queue: [(element: AXUIElement, depth: Int)] = [(rootWindow, 0)]
        var head = 0
        var visited = 0
        var addressFieldCandidate: URL?

        while head < queue.count, visited < maxNodes {
            let (element, depth) = queue[head]
            head += 1
            visited += 1

            let role = copyStringAttribute(kAXRoleAttribute as CFString, from: element)

            if role == "AXWebArea",
               let webAreaURL = copyStringAttribute("AXURL" as CFString, from: element),
               let url = BrowserMonitor.normalizeURLString(webAreaURL, expectedShieldFileURL: expectedShieldFileURL) {
                return url
            }

            let domID = copyStringAttribute("AXDOMIdentifier" as CFString, from: element)
            if domID == "urlbar-input",
               let rawValue = copyStringAttribute(kAXValueAttribute as CFString, from: element),
               let url = BrowserMonitor.normalizeURLString(rawValue, expectedShieldFileURL: expectedShieldFileURL) {
                return url
            }

            if addressFieldCandidate == nil,
               role == (kAXTextFieldRole as String) || role == (kAXComboBoxRole as String),
               let rawValue = copyStringAttribute(kAXValueAttribute as CFString, from: element),
               let url = BrowserMonitor.normalizeURLString(rawValue, expectedShieldFileURL: expectedShieldFileURL) {
                addressFieldCandidate = url
            }

            guard depth < maxDepth else { continue }

            var childrenValue: AnyObject?
            if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenValue) == .success,
               let children = childrenValue as? [AnyObject] {
                for childRef in children {
                    guard CFGetTypeID(childRef) == AXUIElementGetTypeID() else { continue }
                    let childElement = unsafeDowncast(childRef, to: AXUIElement.self)
                    queue.append((childElement, depth + 1))
                }
            }
        }

        return addressFieldCandidate
    }

    private func copyAXUIElementAttribute(_ attribute: CFString, from element: AXUIElement) -> AXUIElement? {
        var rawValue: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute, &rawValue) == .success,
              let value = rawValue,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private func copyStringAttribute(_ attribute: CFString, from element: AXUIElement) -> String? {
        var rawValue: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute, &rawValue) == .success,
              let value = rawValue else {
            return nil
        }
        if let stringValue = value as? String {
            return stringValue
        }
        if let urlValue = value as? URL {
            return urlValue.absoluteString
        }
        return nil
    }
}
