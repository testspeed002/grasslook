// Immutable menu-bar/status snapshot, coalesced status store, and event-driven permission monitor.

import ApplicationServices
import Foundation
import Observation
import UserNotifications

/// Immutable snapshot of Grasslook's current mode, break countdown, menu-bar presentation, and permission health.
public struct GrasslookStatus: Sendable, Equatable {
    public enum Mode: Sendable, Equatable {
        case daytime
        case windDown(curfewAt: Date)
        case curfew(endsAt: Date, isStrict: Bool)
        case focus(endsAt: Date, summary: String)
        case paused(reason: PauseReason)
        case inBreak(type: BreakType, isStrict: Bool)
    }

    public struct CapabilityHealth: Sendable, Equatable {
        public let accessibilityTrusted: Bool
        public let automationBlockedBrowsers: [String]
        public let notificationsAuthorized: Bool

        public var needsAttention: Bool {
            !accessibilityTrusted || !automationBlockedBrowsers.isEmpty
        }

        public static let healthy = CapabilityHealth(
            accessibilityTrusted: true,
            automationBlockedBrowsers: [],
            notificationsAuthorized: true
        )

        public init(
            accessibilityTrusted: Bool = true,
            automationBlockedBrowsers: [String] = [],
            notificationsAuthorized: Bool = true
        ) {
            self.accessibilityTrusted = accessibilityTrusted
            self.automationBlockedBrowsers = automationBlockedBrowsers
            self.notificationsAuthorized = notificationsAuthorized
        }
    }

    public let mode: Mode
    public let nextBreakType: BreakType?
    public let nextBreakSeconds: TimeInterval?
    public let nextBreakMinutes: Int?
    public let nextBreakProgress: Double
    public let menuBarSymbol: String
    public let menuBarTitle: String?
    public let statusHeadline: String
    public let statusDetail: String?
    public let strictBreakWarning: Bool
    public let health: CapabilityHealth

    public static func resolve(
        breakState: BreakState,
        config: GrasslookConfig,
        focusEndsAt: Date?,
        now: Date,
        health: CapabilityHealth
    ) -> GrasslookStatus {
        let isCurfew = config.focusSchedule.isCurfewActive(at: now)
        let isStrictCurfew = config.focusSchedule.isStrictCurfewActive(at: now)
        let phase = config.focusSchedule.phase(at: now)
        let activeFocusEnd = focusEndsAt.flatMap { $0 > now ? $0 : nil }
        let isFocusOrCurfew = isCurfew || activeFocusEnd != nil
        let ruleSummary = summarizeBlockingMode(config, isFocusOrCurfew: isFocusOrCurfew)

        let baseMode: Mode = {
            if isCurfew {
                return .curfew(
                    endsAt: config.focusSchedule.nextCurfewEnd(after: now) ?? now,
                    isStrict: isStrictCurfew
                )
            }
            if let activeFocusEnd {
                return .focus(endsAt: activeFocusEnd, summary: ruleSummary)
            }
            if phase == .windDown {
                return .windDown(curfewAt: nextCurfewStart(for: config.focusSchedule, after: now) ?? now)
            }
            return .daytime
        }()

        let mode: Mode
        let nextBreakType: BreakType?
        let nextBreakSeconds: TimeInterval?
        let nextBreakMinutes: Int?
        let nextBreakProgress: Double
        let statusHeadline: String
        let statusDetail: String?
        let strictBreakWarning: Bool

        switch breakState {
        case .inBreak(let type, _), .breakDue(let type):
            mode = .inBreak(type: type, isStrict: isStrictCurfew)
            nextBreakType = type
            nextBreakSeconds = nil
            nextBreakMinutes = nil
            nextBreakProgress = 1.0
            statusHeadline = type.title
            statusDetail = isStrictCurfew ? "Strict curfew break in progress" : type.guidance
            strictBreakWarning = isStrictCurfew

        case .paused(let reason):
            mode = .paused(reason: reason)
            nextBreakType = nil
            nextBreakSeconds = nil
            nextBreakMinutes = nil
            nextBreakProgress = 0
            statusHeadline = reason.displayTitle
            statusDetail = isCurfew ? "Curfew remains active" : nil
            strictBreakWarning = false

        case .idle:
            mode = baseMode
            nextBreakType = nil
            nextBreakSeconds = nil
            nextBreakMinutes = nil
            nextBreakProgress = 0
            statusHeadline = "Breaks paused"
            statusDetail = ruleSummary
            strictBreakWarning = false

        case .countingDown(let remaining, let nextType):
            mode = baseMode
            nextBreakType = nextType
            let clampedRemaining = max(0, remaining)
            nextBreakSeconds = clampedRemaining
            let minutes = clampedRemaining > 0 ? max(1, Int(ceil(clampedRemaining / 60.0))) : 0
            nextBreakMinutes = minutes
            let interval = nextType == .long ? config.longInterval : config.microInterval
            nextBreakProgress = interval > 0 ? min(1, max(0, 1.0 - (clampedRemaining / interval))) : 0
            strictBreakWarning = isStrictCurfew

            switch baseMode {
            case .curfew(_, let isStrict):
                statusHeadline = isStrict ? "Strict curfew active" : "Curfew active"
                statusDetail = ruleSummary
            case .focus(_, let summary):
                statusHeadline = "Focus session active"
                statusDetail = summary
            case .windDown:
                statusHeadline = "Wind-down active"
                statusDetail = ruleSummary
            case .daytime, .paused, .inBreak:
                let label = nextType == .long ? "long" : "eye"
                statusHeadline = "Next \(label) break in \(minutes)m"
                statusDetail = ruleSummary
            }
        }

        let symbol = menuBarSymbol(for: mode, health: health)
        let title = menuBarTitle(
            for: mode,
            nextBreakMinutes: nextBreakMinutes,
            showCountdown: config.showMenuBarCountdown,
            now: now
        )

        return GrasslookStatus(
            mode: mode,
            nextBreakType: nextBreakType,
            nextBreakSeconds: nextBreakSeconds,
            nextBreakMinutes: nextBreakMinutes,
            nextBreakProgress: nextBreakProgress,
            menuBarSymbol: symbol,
            menuBarTitle: title,
            statusHeadline: statusHeadline,
            statusDetail: statusDetail,
            strictBreakWarning: strictBreakWarning,
            health: health
        )
    }

    private static func summarizeBlockingMode(_ config: GrasslookConfig, isFocusOrCurfew: Bool) -> String {
        switch config.blockingMode {
        case .allowlistDuringFocus:
            if isFocusOrCurfew {
                return "Blocks everything except \(config.allowedRules.count) allowed"
            }
            return "Allowlist ready for focus (\(config.allowedRules.count) allowed)"
        case .blocklist:
            return "Delays \(config.targetRules.filter(\.isEnabled).count) distracting targets"
        }
    }

    private static func nextCurfewStart(for schedule: FocusScheduleConfig, after now: Date) -> Date? {
        Calendar.current.nextDate(
            after: now,
            matching: DateComponents(hour: schedule.curfewStart.hour, minute: schedule.curfewStart.minute, second: 0),
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first
        )
    }

    private static func menuBarSymbol(for mode: Mode, health: CapabilityHealth) -> String {
        if health.needsAttention, case .inBreak = mode {
            // Keep active break symbol during break.
        } else if health.needsAttention {
            return "exclamationmark.triangle"
        }

        switch mode {
        case .daytime:
            return "leaf.fill"
        case .windDown:
            return "sunset.fill"
        case .curfew:
            return "moon.stars.fill"
        case .focus:
            return "scope"
        case .paused:
            return "pause.circle.fill"
        case .inBreak(let type, _):
            return type.sfSymbol
        }
    }

    private static func menuBarTitle(
        for mode: Mode,
        nextBreakMinutes: Int?,
        showCountdown: Bool,
        now: Date
    ) -> String? {
        guard showCountdown else { return nil }
        switch mode {
        case .inBreak:
            return "Break"
        case .paused:
            return "Paused"
        case .focus(let endsAt, _):
            let minutes = max(1, Int(ceil(endsAt.timeIntervalSince(now) / 60.0)))
            return "Focus \(minutes)m"
        case .curfew, .windDown, .daytime:
            return nextBreakMinutes.map { "\($0)m" }
        }
    }
}

/// Observable store that coalesces sub-minute updates while the popover is closed.
@Observable
@MainActor
public final class GrasslookStatusStore {
    public private(set) var status: GrasslookStatus
    public private(set) var menuSummaryUpdateCount: Int = 0
    public var isPopoverVisible: Bool = false

    public init(initialStatus: GrasslookStatus) {
        self.status = initialStatus
    }

    public func update(with newStatus: GrasslookStatus) {
        if newStatus == status {
            return
        }
        if !isPopoverVisible && isOnlySubMinuteDelta(from: status, to: newStatus) {
            return
        }
        status = newStatus
        menuSummaryUpdateCount += 1
    }

    private func isOnlySubMinuteDelta(from old: GrasslookStatus, to new: GrasslookStatus) -> Bool {
        old.mode == new.mode
            && old.nextBreakType == new.nextBreakType
            && old.nextBreakMinutes == new.nextBreakMinutes
            && old.menuBarSymbol == new.menuBarSymbol
            && old.menuBarTitle == new.menuBarTitle
            && old.statusHeadline == new.statusHeadline
            && old.statusDetail == new.statusDetail
            && old.strictBreakWarning == new.strictBreakWarning
            && old.health == new.health
    }
}

/// Event-driven monitor for Accessibility, browser Automation, and Notification permissions.
@Observable
@MainActor
public final class PermissionHealthMonitor {
    public private(set) var health: GrasslookStatus.CapabilityHealth
    public private(set) var refreshCount: Int = 0

    private let trustChecker: @Sendable () -> Bool
    private let automationChecker: @Sendable (_ forceDiscovery: Bool) async -> [String]
    private let notificationChecker: @Sendable () async -> Bool

    public init(
        initialHealth: GrasslookStatus.CapabilityHealth = .healthy,
        trustChecker: @escaping @Sendable () -> Bool = { AXIsProcessTrusted() },
        automationChecker: @escaping @Sendable (_ forceDiscovery: Bool) async -> [String] = PermissionHealthMonitor.defaultAutomationChecker,
        notificationChecker: @escaping @Sendable () async -> Bool = PermissionHealthMonitor.defaultNotificationChecker
    ) {
        self.health = initialHealth
        self.trustChecker = trustChecker
        self.automationChecker = automationChecker
        self.notificationChecker = notificationChecker
    }

    public func refreshNow(forceDiscovery: Bool = false) async {
        let trusted = trustChecker()
        async let blocked = automationChecker(forceDiscovery)
        async let notifAuthorized = notificationChecker()

        let updated = GrasslookStatus.CapabilityHealth(
            accessibilityTrusted: trusted,
            automationBlockedBrowsers: await blocked,
            notificationsAuthorized: await notifAuthorized
        )
        health = updated
        refreshCount += 1
    }

    public static func defaultAutomationChecker(forceDiscovery: Bool) async -> [String] {
        let profiles = BrowserDiscovery.shared.discoverInstalledBrowsers(forceRefresh: forceDiscovery)
        let snapshots = await BrowserPermissionChecker().checkStatuses(for: profiles)
        return snapshots
            .filter { $0.automationStatus == .denied }
            .map(\.profile.displayName)
    }

    public static func defaultNotificationChecker() async -> Bool {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              Bundle.main.bundleURL.pathExtension == "app",
              Bundle.main.bundleIdentifier != nil else {
            return false
        }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional:
            return true
        default:
            return false
        }
    }
}
