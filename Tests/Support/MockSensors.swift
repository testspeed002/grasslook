// Lock-protected mock sensors for deterministic unit tests.

import Foundation
@testable import Grasslook

/// Mock idle sensor for deterministic unit tests.
public final class MockIdleSensor: IdleSensorProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var _currentIdleSeconds: TimeInterval

    public var currentIdleSeconds: TimeInterval {
        get { lock.withLock { _currentIdleSeconds } }
        set { lock.withLock { _currentIdleSeconds = newValue } }
    }

    public init(currentIdleSeconds: TimeInterval = 0) {
        self._currentIdleSeconds = currentIdleSeconds
    }

    public func secondsSinceLastActivity() -> TimeInterval {
        currentIdleSeconds
    }
}

/// Mock presentation sensor for deterministic unit tests.
public final class MockPresentationSensor: PresentationSensorProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var _isMeetingActive: Bool

    public var isMeetingActive: Bool {
        get { lock.withLock { _isMeetingActive } }
        set { lock.withLock { _isMeetingActive = newValue } }
    }

    public init(isMeetingActive: Bool = false) {
        self._isMeetingActive = isMeetingActive
    }

    public func isPresentationOrMeetingActive() -> Bool {
        isMeetingActive
    }
}
