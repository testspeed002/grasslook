// Tracks mindful-pass cooldown windows for target rules with optional persistence callbacks.

import Foundation

/// Manages cooldowns after a user passes a delay.
public final class CooldownManager: @unchecked Sendable {
    private let lock = NSLock()
    private var cooldowns: [String: Date]
    private var breakGlassCooldowns: [String: Date] = [:]
    private let dateProvider: @Sendable () -> Date
    private var onChange: (@Sendable ([String: Date]) -> Void)?

    /// Creates a cooldown manager pre-populated with any persisted active cooldowns.
    public init(
        initialCooldowns: [String: Date] = [:],
        dateProvider: @escaping @Sendable () -> Date = { Date() },
        onChange: (@Sendable ([String: Date]) -> Void)? = nil
    ) {
        let now = dateProvider()
        self.cooldowns = initialCooldowns.filter { $0.value > now }
        self.dateProvider = dateProvider
        self.onChange = onChange
    }

    /// Registers or replaces the callback invoked outside the lock whenever cooldowns mutate.
    public func setOnChange(_ handler: (@Sendable ([String: Date]) -> Void)?) {
        lock.withLock {
            onChange = handler
        }
    }

    /// Returns a snapshot of currently non-expired cooldown expiration dates keyed by rule cache key.
    public func activeCooldownsSnapshot() -> [String: Date] {
        let now = dateProvider()
        return lock.withLock {
            cooldowns.filter { $0.value > now }
        }
    }

    /// Replaces the in-memory cooldowns without triggering `onChange`.
    public func replaceCooldowns(_ newCooldowns: [String: Date]) {
        let now = dateProvider()
        let filtered = newCooldowns.filter { $0.value > now }
        lock.withLock {
            cooldowns = filtered
            breakGlassCooldowns = breakGlassCooldowns.filter { $0.value > now && filtered[$0.key] != nil }
        }
    }

    /// Records that the user continued past the delay.
    public func recordMindfulPass(for rule: TargetRule, isBreakGlass: Bool = false) {
        let key = Self.cacheKey(for: rule)
        let expiration = dateProvider().addingTimeInterval(rule.cooldownDuration)

        let (snapshot, handler) = lock.withLock {
            cooldowns[key] = expiration
            if isBreakGlass {
                breakGlassCooldowns[key] = expiration
            }
            return (cooldowns, onChange)
        }

        handler?(snapshot)
    }

    /// Checks if a rule is currently within its cooldown grace window.
    public func isUnderCooldown(for rule: TargetRule, allowRegularCooldowns: Bool = true) -> Bool {
        let key = Self.cacheKey(for: rule)
        let now = dateProvider()

        let outcome: (isUnder: Bool, snapshot: [String: Date], handler: (@Sendable ([String: Date]) -> Void)?) = lock.withLock {
            if let breakGlassExpiration = breakGlassCooldowns[key] {
                if now < breakGlassExpiration {
                    return (true, [:], nil)
                }
                breakGlassCooldowns.removeValue(forKey: key)
            }

            guard allowRegularCooldowns else {
                if let expiration = cooldowns[key], now >= expiration {
                    cooldowns.removeValue(forKey: key)
                    return (false, cooldowns, onChange)
                }
                return (false, [:], nil)
            }

            guard let expiration = cooldowns[key] else {
                return (false, [:], nil)
            }
            if now < expiration {
                return (true, [:], nil)
            }
            cooldowns.removeValue(forKey: key)
            return (false, cooldowns, onChange)
        }

        outcome.handler?(outcome.snapshot)
        return outcome.isUnder
    }

    /// Returns the remaining seconds in the cooldown window, or nil if inactive.
    public func remainingCooldown(for rule: TargetRule) -> TimeInterval? {
        let key = Self.cacheKey(for: rule)
        let now = dateProvider()

        let outcome: (remaining: TimeInterval?, snapshot: [String: Date], handler: (@Sendable ([String: Date]) -> Void)?) = lock.withLock {
            guard let expiration = cooldowns[key] else {
                return (nil, [:], nil)
            }
            let remaining = expiration.timeIntervalSince(now)
            if remaining > 0 {
                return (remaining, [:], nil)
            }
            cooldowns.removeValue(forKey: key)
            return (nil, cooldowns, onChange)
        }

        outcome.handler?(outcome.snapshot)
        return outcome.remaining
    }

    /// Clears all active cooldowns.
    public func clearAll() {
        let outcome: (hadEntries: Bool, snapshot: [String: Date], handler: (@Sendable ([String: Date]) -> Void)?) = lock.withLock {
            let hadEntries = !cooldowns.isEmpty || !breakGlassCooldowns.isEmpty
            cooldowns.removeAll()
            breakGlassCooldowns.removeAll()
            return (hadEntries, cooldowns, onChange)
        }

        if outcome.hadEntries {
            outcome.handler?(outcome.snapshot)
        }
    }

    /// Returns the stable persistence and lookup key for a target rule.
    public static func cacheKey(for rule: TargetRule) -> String {
        switch rule.kind {
        case .application(let bundleId):
            return "app:\(bundleId.lowercased())"
        case .website(let domain):
            let normalized = TargetRule.normalizeWebsitePattern(domain) ?? TargetRule.normalizeHost(domain)
            return "web:\(normalized)"
        }
    }
}
