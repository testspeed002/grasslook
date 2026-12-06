import Foundation

/// Defines whether a rule targets a desktop app or a web domain.
public enum TargetRuleKind: Codable, Sendable, Equatable {
    case application(bundleIdentifier: String)
    case website(domainPattern: String)
}

/// A rule for triggering breathing delays on target apps or websites.
public struct TargetRule: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var kind: TargetRuleKind
    public var delayDuration: TimeInterval // seconds of breathing delay (e.g. 3s - 10s)
    public var cooldownDuration: TimeInterval // seconds of access before asking again (e.g. 15 mins)
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        kind: TargetRuleKind,
        delayDuration: TimeInterval = 5.0,
        cooldownDuration: TimeInterval = 900.0, // 15 minutes
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.delayDuration = delayDuration
        self.cooldownDuration = cooldownDuration
        self.isEnabled = isEnabled
    }

    /// Matches against a bundle identifier
    public func matches(bundleIdentifier: String) -> Bool {
        guard isEnabled else { return false }
        if case .application(let targetBundle) = kind {
            return bundleIdentifier.lowercased() == targetBundle.lowercased()
        }
        return false
    }

    /// Normalizes a host string by trimming whitespace, lowercasing, and stripping trailing dots.
    public static func normalizeHost(_ raw: String) -> String {
        var normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while normalized.hasSuffix(".") {
            normalized.removeLast()
        }
        return normalized
    }

    /// Normalizes a website domain pattern (including pasted URLs), returning `nil` for empty or single-label bare TLDs (except `localhost`).
    public static func normalizeWebsitePattern(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !value.isEmpty else { return nil }

        let isWildcard = value.hasPrefix("*.")
        if isWildcard {
            value = String(value.dropFirst(2))
        }

        if value.contains("://") {
            guard let url = URL(string: value), let host = url.host, !host.isEmpty else {
                return nil
            }
            value = host.lowercased()
        } else {
            if let cutIndex = value.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) {
                value = String(value[..<cutIndex])
            }
            if let atIndex = value.lastIndex(of: "@") {
                value = String(value[value.index(after: atIndex)...])
            }
            if !value.hasPrefix("["), let colonIndex = value.firstIndex(of: ":") {
                value = String(value[..<colonIndex])
            }
        }

        value = normalizeHost(value)
        while value.hasPrefix(".") {
            value.removeFirst()
        }

        guard !value.isEmpty else { return nil }

        if value != "localhost" {
            guard value.contains(".") else { return nil }
            let labels = value.split(separator: ".", omittingEmptySubsequences: false)
            guard labels.allSatisfy({ !$0.isEmpty }) else { return nil }
        }

        return isWildcard ? "*.\(value)" : value
    }

    /// Matches against a URL or domain string
    public func matches(url: URL) -> Bool {
        guard isEnabled else { return false }
        guard let host = url.host else { return false }
        return matches(host: host)
    }

    /// Matches against a normalized host string
    public func matches(host: String) -> Bool {
        guard isEnabled else { return false }
        if case .website(let pattern) = kind {
            guard let normalizedPattern = Self.normalizeWebsitePattern(pattern) else {
                return false
            }
            let normalizedHost = Self.normalizeHost(host)
            guard !normalizedHost.isEmpty else {
                return false
            }

            let targetDomain: String
            if normalizedPattern.hasPrefix("*.") {
                targetDomain = String(normalizedPattern.dropFirst(2))
            } else {
                targetDomain = normalizedPattern
            }

            // Direct exact match or subdomain match: e.g. "x.com" matches "x.com" and "m.x.com"
            if normalizedHost == targetDomain || normalizedHost.hasSuffix("." + targetDomain) {
                return true
            }
        }
        return false
    }

    /// Default starter friction targets
    public static var defaults: [TargetRule] {
        [
            TargetRule(name: "X / Twitter", kind: .website(domainPattern: "x.com"), delayDuration: 5.0, cooldownDuration: 900.0),
            TargetRule(name: "Twitter Legacy", kind: .website(domainPattern: "twitter.com"), delayDuration: 5.0, cooldownDuration: 900.0),
            TargetRule(name: "Reddit", kind: .website(domainPattern: "reddit.com"), delayDuration: 5.0, cooldownDuration: 900.0),
            TargetRule(name: "YouTube", kind: .website(domainPattern: "youtube.com"), delayDuration: 5.0, cooldownDuration: 900.0),
            TargetRule(name: "Instagram", kind: .website(domainPattern: "instagram.com"), delayDuration: 5.0, cooldownDuration: 900.0),
            TargetRule(name: "Discord", kind: .application(bundleIdentifier: "com.hnc.Discord"), delayDuration: 4.0, cooldownDuration: 1800.0)
        ]
    }
}
