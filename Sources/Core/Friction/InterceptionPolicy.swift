// Consolidated interception policy snapshot, pure rule matching, and shield navigation state.

import Foundation

/// Immutable snapshot of focus, curfew, shield, and wind-down policy evaluated at a point in time.
public struct InterceptionPolicySnapshot: Sendable, Equatable {
    public let shieldPolicy: WebsiteShieldAccessPolicy
    public let isFocusSessionActive: Bool
    public let unlockDate: Date?
    public let isDuskCueActive: Bool
    public let windDownDelayDuration: TimeInterval?

    /// Default daytime policy snapshot with no active focus session, curfew, or wind-down extension.
    public static let daytimeDefault = InterceptionPolicySnapshot()

    /// Creates a policy snapshot.
    public init(
        shieldPolicy: WebsiteShieldAccessPolicy = .allowContinue,
        isFocusSessionActive: Bool = false,
        unlockDate: Date? = nil,
        isDuskCueActive: Bool = false,
        windDownDelayDuration: TimeInterval? = nil
    ) {
        self.shieldPolicy = shieldPolicy
        self.isFocusSessionActive = isFocusSessionActive
        self.unlockDate = unlockDate
        self.isDuskCueActive = isDuskCueActive
        self.windDownDelayDuration = windDownDelayDuration
    }

    /// Returns the breathing delay duration for `rule`, extended during wind-down if longer.
    public func effectiveDelay(for rule: TargetRule) -> TimeInterval {
        max(rule.delayDuration, windDownDelayDuration ?? 0)
    }

    /// Evaluates the effective interception policy for `config` at `date`.
    public static func evaluate(
        config: GrasslookConfig,
        at date: Date,
        calendar: Calendar = .current
    ) -> InterceptionPolicySnapshot {
        let isFocusActive = config.focusSessionEndsAt.map { $0 > date } ?? false
        let isCurfewActive = config.focusSchedule.isCurfewActive(at: date, calendar: calendar)
        let shieldPolicy = WebsiteShieldAccessPolicy.resolve(
            blockWebsiteContinue: config.blockWebsiteContinue || isFocusActive,
            isCurfewActive: isCurfewActive
        )

        let unlockDate: Date?
        if isCurfewActive {
            unlockDate = config.focusSchedule.nextCurfewEnd(after: date, calendar: calendar)
        } else if let endsAt = config.focusSessionEndsAt, endsAt > date {
            unlockDate = endsAt
        } else {
            unlockDate = nil
        }

        let isDuskCueActive = config.focusSchedule.isDuskCueActive(at: date, calendar: calendar)
        let windDownDelay: TimeInterval? =
            config.focusSchedule.phase(at: date, calendar: calendar) == .windDown
            ? config.focusSchedule.windDownBreathingDuration
            : nil

        return InterceptionPolicySnapshot(
            shieldPolicy: shieldPolicy,
            isFocusSessionActive: isFocusActive,
            unlockDate: unlockDate,
            isDuskCueActive: isDuskCueActive,
            windDownDelayDuration: windDownDelay
        )
    }
}

/// Pure rule matching helpers for desktop application switches and active browser URLs.
public enum RuleMatcher {
    /// Returns the matching rule for a launched/activated application, respecting allowlist mode, system exemptions, and cooldowns.
    public static func matchingApplicationRule(
        bundleId: String,
        localizedName: String?,
        mode: BlockingMode,
        blockRules: [TargetRule],
        allowedRules: [TargetRule],
        isFocusActive: Bool,
        cooldownManager: CooldownManager? = nil,
        allowRegularCooldowns: Bool = true
    ) -> TargetRule? {
        guard !AppInterceptionEngine.isSystemExempt(bundleIdentifier: bundleId) else {
            return nil
        }

        if mode == .allowlistDuringFocus && isFocusActive {
            let enabledAllowedApps = allowedRules.filter {
                guard $0.isEnabled, case .application = $0.kind else { return false }
                return true
            }
            if !enabledAllowedApps.isEmpty {
                guard !enabledAllowedApps.contains(where: { $0.matches(bundleIdentifier: bundleId) }) else {
                    return nil
                }
                let syntheticRule = TargetRule(
                    name: localizedName ?? bundleId,
                    kind: .application(bundleIdentifier: bundleId)
                )
                if let cooldownManager,
                   cooldownManager.isUnderCooldown(for: syntheticRule, allowRegularCooldowns: allowRegularCooldowns) {
                    return nil
                }
                return syntheticRule
            }
        }

        return blockRules.first { rule in
            guard rule.isEnabled, case .application = rule.kind else { return false }
            guard rule.matches(bundleIdentifier: bundleId) else { return false }
            if let cooldownManager,
               cooldownManager.isUnderCooldown(for: rule, allowRegularCooldowns: allowRegularCooldowns) {
                return false
            }
            return true
        }
    }

    /// Returns the matching website rule for `url`, honoring website allowlist rules during active focus sessions.
    public static func matchingWebsiteRule(
        url: URL,
        mode: BlockingMode,
        blockRules: [TargetRule],
        allowedRules: [TargetRule],
        isFocusActive: Bool
    ) -> TargetRule? {
        if mode == .allowlistDuringFocus && isFocusActive {
            let enabledAllowedWebsites = allowedRules.filter {
                guard $0.isEnabled, case .website = $0.kind else { return false }
                return true
            }
            if !enabledAllowedWebsites.isEmpty {
                if enabledAllowedWebsites.contains(where: { $0.matches(url: url) }) {
                    return nil
                }
                guard let rawHost = url.host else {
                    return nil
                }
                let host = TargetRule.normalizeHost(rawHost)
                guard !host.isEmpty else {
                    return nil
                }
                return TargetRule(
                    name: "Focus Allowlist (\(host))",
                    kind: .website(domainPattern: host)
                )
            }
        }

        return blockRules.first { rule in
            guard rule.isEnabled, case .website = rule.kind else { return false }
            return rule.matches(url: url)
        }
    }
}

/// Tracks browser shield redirection suppression and pending Continue transitions.
internal enum ShieldNavigationState {
    case idle
    case suppressed(pid: pid_t, host: String, expiresAt: Date)
    case awaitingContinue(pid: pid_t, rule: TargetRule, host: String, shownAt: Date, requiredDelay: TimeInterval, lastSeenAt: Date)
}
