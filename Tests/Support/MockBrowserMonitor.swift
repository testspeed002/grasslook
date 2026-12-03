// Lock-protected mock browser monitor for deterministic unit testing.

import AppKit
import Foundation
@testable import Grasslook

/// Lock-protected mock browser monitor for deterministic unit testing.
public final class MockBrowserMonitor: BrowserMonitorProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var _mockURL: URL?
    private var _supportedBundleIds: Set<String>
    private var _mockProfiles: [String: BrowserProfile] = [:]
    private var _mockResult: BrowserEnforcementResult
    private var _enforcedCalls: [(bundleIdentifier: String, options: BrowserEnforcementOptions)] = []

    /// Simulated active URL returned by `extractActiveURL(from:)`.
    public var mockURL: URL? {
        get { lock.withLock { _mockURL } }
        set { lock.withLock { _mockURL = newValue } }
    }

    /// Bundle identifiers treated as supported browsers by this mock.
    public var supportedBundleIds: Set<String> {
        get { lock.withLock { _supportedBundleIds } }
        set { lock.withLock { _supportedBundleIds = newValue } }
    }

    /// Optional custom browser profiles keyed by bundle identifier.
    public var mockProfiles: [String: BrowserProfile] {
        get { lock.withLock { _mockProfiles } }
        set { lock.withLock { _mockProfiles = newValue } }
    }

    /// Result returned by `enforceBlock(on:options:)`.
    public var mockResult: BrowserEnforcementResult {
        get { lock.withLock { _mockResult } }
        set { lock.withLock { _mockResult = newValue } }
    }

    /// Recorded enforcement invocations in call order.
    public var enforcedCalls: [(bundleIdentifier: String, options: BrowserEnforcementOptions)] {
        lock.withLock { _enforcedCalls }
    }

    /// Whether `enforceBlock(on:options:)` has been called at least once.
    public var didCallEnforceBlock: Bool {
        lock.withLock { !_enforcedCalls.isEmpty }
    }

    /// Options passed to the most recent `enforceBlock(on:options:)` call, if any.
    public var lastEnforcedOptions: BrowserEnforcementOptions? {
        lock.withLock { _enforcedCalls.last?.options }
    }

    /// Creates a mock browser monitor with configurable URL, supported IDs, and enforcement result.
    public init(
        mockURL: URL? = nil,
        supportedBundleIds: Set<String> = BrowserDiscovery.seedBundleIdentifiers,
        mockResult: BrowserEnforcementResult = .closedTabViaAppleScript
    ) {
        self._mockURL = mockURL
        self._supportedBundleIds = supportedBundleIds
        self._mockResult = mockResult
    }

    public func isSupportedBrowser(bundleIdentifier: String) async -> Bool {
        let lower = bundleIdentifier.lowercased()
        return lock.withLock {
            _supportedBundleIds.contains { $0.lowercased() == lower }
        }
    }

    public func browserProfile(for bundleIdentifier: String) async -> BrowserProfile? {
        let lower = bundleIdentifier.lowercased()
        return lock.withLock {
            if let exact = _mockProfiles[bundleIdentifier] {
                return exact
            }
            if let matched = _mockProfiles.first(where: { $0.key.lowercased() == lower })?.value {
                return matched
            }
            guard _supportedBundleIds.contains(where: { $0.lowercased() == lower }) else {
                return nil
            }
            return BrowserProfile(
                bundleIdentifier: bundleIdentifier,
                displayName: bundleIdentifier,
                engine: .chromium,
                scriptingDialect: .chromiumActiveTab
            )
        }
    }

    public func registerCustomBrowser(bundleIdentifier: String) async {
        _ = lock.withLock {
            _supportedBundleIds.insert(bundleIdentifier)
        }
    }

    public func extractActiveURL(from application: NSRunningApplication) async -> URL? {
        lock.withLock { _mockURL }
    }

    public func enforceBlock(
        on application: NSRunningApplication,
        options: BrowserEnforcementOptions
    ) async -> BrowserEnforcementResult {
        let bundleIdentifier = application.bundleIdentifier ?? ""
        return lock.withLock {
            _enforcedCalls.append((bundleIdentifier: bundleIdentifier, options: options))
            return _mockResult
        }
    }
}
