// Monitors application switches and active browser tabs to present mindful friction.

import AppKit
import Foundation

/// Events emitted when website blocking acts directly on a browser tab.
public enum WebsiteBlockEvent: Sendable {
    case redirected(rule: TargetRule, url: URL, result: BrowserEnforcementResult, policy: WebsiteShieldAccessPolicy)
    case continuedFromShield(rule: TargetRule)
    case avoidedFromShield(rule: TargetRule)
}

/// Monitors app and browser tab switches to show mindful delays.
@MainActor
public final class AppInterceptionEngine: ObservableObject {
    /// System and self bundle identifiers always exempt from allowlist blocking.
    public nonisolated static let systemExemptBundleIdentifiers: Set<String> = [
        "com.apple.finder",
        "com.apple.systempreferences",
        "com.apple.dock",
        "com.apple.Spotlight",
        "com.apple.controlcenter",
        "com.apple.loginwindow",
        "com.apple.SecurityAgent",
        "com.apple.UserNotificationCenter",
        "com.apple.notificationcenterui",
        "com.apple.ScreenSaver.Engine",
        "com.apple.WindowManager",
        "com.apple.LocalAuthentication.UIAgent",
        "com.apple.CoreServices.UIAgent",
        "com.apple.AuthKitUI",
        "com.grasslook.app"
    ]

    // MARK: - Published Properties
    @Published public var rules: [TargetRule]
    @Published public var blockingMode: BlockingMode = .blocklist
    @Published public var allowedRules: [TargetRule] = []
    @Published public private(set) var isMonitoring: Bool = false
    @Published public private(set) var activeIntervention: ActiveIntervention?
    @Published public var browserEnforcementAction: BrowserEnforcementAction = .redirectToShield
    @Published public var sendCmdWToNonScriptableBrowsers: Bool = false

    /// Returns whether the background browser URL polling loop is currently active.
    public var isBrowserPollingActive: Bool {
        pollingTask != nil
    }

    /// Returns whether allowlist mode is currently active and has at least one enabled allowed rule.
    public var isAllowlistActiveNow: Bool {
        blockingMode == .allowlistDuringFocus
            && policyProvider().isFocusSessionActive
            && allowedRules.contains(where: \.isEnabled)
    }

    /// Returns whether allowlist mode is currently active with at least one enabled allowed desktop app.
    public var isAppAllowlistActiveNow: Bool {
        blockingMode == .allowlistDuringFocus
            && policyProvider().isFocusSessionActive
            && allowedRules.contains {
                guard $0.isEnabled, case .application = $0.kind else { return false }
                return true
            }
    }

    /// Returns true when `bundleIdentifier` matches a protected macOS system process or Grasslook itself.
    public nonisolated static func isSystemExempt(
        bundleIdentifier: String,
        ownBundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> Bool {
        let normalized = bundleIdentifier.lowercased()
        if systemExemptBundleIdentifiers.contains(where: { $0.lowercased() == normalized }) {
            return true
        }
        if let ownBundleIdentifier, ownBundleIdentifier.lowercased() == normalized {
            return true
        }
        return false
    }

    // MARK: - Dependencies
    private let browserMonitor: BrowserMonitorProtocol
    public let cooldownManager: CooldownManager
    private let pollingInterval: TimeInterval
    private let frontmostPIDProvider: @MainActor () -> pid_t?
    private let dateProvider: @Sendable () -> Date

    nonisolated(unsafe) private var workspaceObservers: [any NSObjectProtocol] = []
    nonisolated(unsafe) private var pollingTask: Task<Void, Never>?
    private var isSystemAsleep: Bool = false
    private var shieldState: ShieldNavigationState = .idle
    private let suppressionWindow: TimeInterval = 2.5
    private let pendingShieldTransitionWindow: TimeInterval = 6.0

    // MARK: - Models
    public struct ActiveIntervention: Identifiable, Sendable {
        public var id: UUID { rule.id }
        public let rule: TargetRule
        public let application: NSRunningApplication
        public let targetURL: URL?
        public let startedAt: Date

        /// Creates an active intervention record for a triggered rule.
        public init(
            rule: TargetRule,
            application: NSRunningApplication,
            targetURL: URL? = nil,
            startedAt: Date = Date()
        ) {
            self.rule = rule
            self.application = application
            self.targetURL = targetURL
            self.startedAt = startedAt
        }
    }

    // MARK: - Callbacks
    public var onInterventionTriggered: ((ActiveIntervention) -> Void)?
    public var policyProvider: @MainActor () -> InterceptionPolicySnapshot = { .daytimeDefault }
    public var onWebsiteEvent: ((WebsiteBlockEvent) -> Void)?

    /// Creates an interception engine with configurable rules, browser monitor, and polling dependencies.
    public init(
        rules: [TargetRule] = TargetRule.defaults,
        browserMonitor: BrowserMonitorProtocol = BrowserMonitor(),
        cooldownManager: CooldownManager? = nil,
        pollingInterval: TimeInterval = 1.25,
        frontmostPIDProvider: @escaping @MainActor () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier },
        dateProvider: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.rules = rules
        self.browserMonitor = browserMonitor
        self.cooldownManager = cooldownManager ?? CooldownManager(dateProvider: dateProvider)
        self.pollingInterval = pollingInterval
        self.frontmostPIDProvider = frontmostPIDProvider
        self.dateProvider = dateProvider
    }

    deinit {
        pollingTask?.cancel()
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    // MARK: - Lifecycle

    /// Starts observing workspace app activations, sleep/wake events, and conditional browser polling.
    public func startMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true
        isSystemAsleep = false

        let center = NSWorkspace.shared.notificationCenter
        let activateObserver = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            Task { @MainActor [weak self] in
                await self?.handleActivatedApplication(app)
            }
        }

        let sleepNames: [NSNotification.Name] = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification
        ]
        let wakeNames: [NSNotification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification
        ]
        let sleepObservers = sleepNames.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleSleepNotification()
                }
            }
        }
        let wakeObservers = wakeNames.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.handleWakeNotification()
                }
            }
        }

        workspaceObservers = [activateObserver] + sleepObservers + wakeObservers

        if let frontmost = NSWorkspace.shared.frontmostApplication {
            Task { @MainActor [weak self] in
                await self?.handleActivatedApplication(frontmost)
            }
        }
    }

    /// Stops observing workspace events and cancels active browser polling.
    public func stopMonitoring() {
        guard isMonitoring else { return }
        isMonitoring = false
        isSystemAsleep = false
        stopPollingLoop()
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        activeIntervention = nil
        shieldState = .idle
    }

    /// Evaluates an activated application and starts or stops browser polling based on whether it is a supported browser.
    public func handleActivatedApplication(_ application: NSRunningApplication) async {
        guard isMonitoring else { return }
        guard let bundleId = application.bundleIdentifier else {
            stopPollingLoop()
            return
        }

        let isBrowser = await browserMonitor.isSupportedBrowser(bundleIdentifier: bundleId)
        guard isMonitoring else { return }

        if !isBrowser {
            stopPollingLoop()
        }

        await evaluateApplication(application)

        guard isMonitoring, !isSystemAsleep else {
            stopPollingLoop()
            return
        }

        if let frontmostPID = frontmostPIDProvider(), frontmostPID != application.processIdentifier {
            return
        }

        if isBrowser {
            if pollingTask == nil {
                startPollingLoop()
            }
        } else {
            stopPollingLoop()
        }
    }

    /// Evaluates an application against active rules and triggers friction if necessary.
    public func evaluateApplication(_ application: NSRunningApplication) async {
        guard isMonitoring, activeIntervention == nil else { return }
        guard let bundleId = application.bundleIdentifier else { return }

        let policy = policyProvider()
        let allowRegularCooldowns =
            policy.shieldPolicy.allowsContinue
            && !(blockingMode == .allowlistDuringFocus && policy.isFocusSessionActive)
        if let matchedAppRule = RuleMatcher.matchingApplicationRule(
            bundleId: bundleId,
            localizedName: application.localizedName,
            mode: blockingMode,
            blockRules: rules,
            allowedRules: allowedRules,
            isFocusActive: policy.isFocusSessionActive,
            cooldownManager: cooldownManager,
            allowRegularCooldowns: allowRegularCooldowns
        ) {
            if let frontmostPID = frontmostPIDProvider(), frontmostPID != application.processIdentifier {
                return
            }
            triggerIntervention(for: matchedAppRule, application: application, targetURL: nil)
            return
        }

        // 2. Check Browser Website Rules (if app is a supported browser)
        if await browserMonitor.isSupportedBrowser(bundleIdentifier: bundleId) {
            await pollActiveBrowserOnce(for: application)
        }
    }

    /// Performs a single active-tab inspection pass for a supported browser application.
    public func pollActiveBrowserOnce(for application: NSRunningApplication) async {
        guard isMonitoring, activeIntervention == nil else { return }
        guard let bundleId = application.bundleIdentifier else { return }
        guard await browserMonitor.isSupportedBrowser(bundleIdentifier: bundleId) else { return }

        guard let activeURL = await browserMonitor.extractActiveURL(from: application) else { return }

        // Verify frontmost PID is unchanged after async URL extraction before presenting an overlay.
        if let frontmostPID = frontmostPIDProvider(), frontmostPID != application.processIdentifier {
            return
        }
        guard isMonitoring, activeIntervention == nil else { return }

        let now = dateProvider()
        let policy = policyProvider()
        let shieldPolicy = policy.shieldPolicy
        let pid = application.processIdentifier

        if BrowserMonitor.isShieldURL(activeURL) {
            guard shieldPolicy.allowsContinue else {
                shieldState = .idle
                return
            }

            if let returnURL = BrowserMonitor.shieldReturnURL(from: activeURL),
               let matchedRule = RuleMatcher.matchingWebsiteRule(
                   url: returnURL,
                   mode: blockingMode,
                   blockRules: rules,
                   allowedRules: allowedRules,
                   isFocusActive: policy.isFocusSessionActive
               ) {
                let host = TargetRule.normalizeHost(returnURL.host ?? "")
                if case .awaitingContinue(let pendingPid, let pendingRule, let pendingHost, let shownAt, let requiredDelay, _) = shieldState,
                   pendingPid == pid,
                   CooldownManager.cacheKey(for: pendingRule) == CooldownManager.cacheKey(for: matchedRule) {
                    shieldState = .awaitingContinue(pid: pendingPid, rule: pendingRule, host: pendingHost, shownAt: shownAt, requiredDelay: requiredDelay, lastSeenAt: now)
                } else {
                    shieldState = .awaitingContinue(pid: pid, rule: matchedRule, host: host, shownAt: now, requiredDelay: policy.effectiveDelay(for: matchedRule), lastSeenAt: now)
                }
            } else if case .awaitingContinue(let pendingPid, let pendingRule, let pendingHost, let shownAt, let requiredDelay, _) = shieldState,
                      pendingPid == pid {
                shieldState = .awaitingContinue(pid: pendingPid, rule: pendingRule, host: pendingHost, shownAt: shownAt, requiredDelay: requiredDelay, lastSeenAt: now)
            }
            return
        }

        if case .awaitingContinue(let pendingPid, let pendingRule, _, let shownAt, let requiredDelay, let lastSeenAt) = shieldState,
           pendingPid == pid {
            if shieldPolicy.allowsContinue &&
                pendingRule.matches(url: activeURL) &&
                now.timeIntervalSince(lastSeenAt) <= pendingShieldTransitionWindow &&
                now.timeIntervalSince(shownAt) >= requiredDelay {
                cooldownManager.recordMindfulPass(for: pendingRule)
                shieldState = .idle
                onWebsiteEvent?(.continuedFromShield(rule: pendingRule))
                return
            }

            shieldState = .idle
            if !pendingRule.matches(url: activeURL) {
                onWebsiteEvent?(.avoidedFromShield(rule: pendingRule))
            }
        }

        let host = TargetRule.normalizeHost(activeURL.host ?? "")
        if case .suppressed(let suppressedPid, let suppressedHost, let expiresAt) = shieldState {
            if suppressedPid == pid && suppressedHost == host && now < expiresAt {
                return
            }
            shieldState = .idle
        }

        guard let rule = RuleMatcher.matchingWebsiteRule(
            url: activeURL,
            mode: blockingMode,
            blockRules: rules,
            allowedRules: allowedRules,
            isFocusActive: policy.isFocusSessionActive
        ) else {
            return
        }

        if shieldPolicy.allowsContinue && cooldownManager.isUnderCooldown(for: rule) {
            return
        }

        shieldState = .suppressed(pid: pid, host: host, expiresAt: now.addingTimeInterval(suppressionWindow))

        let options = BrowserEnforcementOptions(
            action: browserEnforcementAction,
            sendCmdWToNonScriptable: sendCmdWToNonScriptableBrowsers,
            ruleName: rule.name,
            blockedURL: activeURL,
            shieldPolicy: shieldPolicy,
            unlockAt: policy.unlockDate,
            delaySeconds: policy.effectiveDelay(for: rule),
            isDuskCueActive: policy.isDuskCueActive
        )
        let result = await browserMonitor.enforceBlock(on: application, options: options)
        onWebsiteEvent?(.redirected(rule: rule, url: activeURL, result: result, policy: shieldPolicy))
    }

    // MARK: - Intervention Actions

    /// Records a mindful pass cooldown and dismisses the active intervention.
    public func proceedPastIntervention(for intervention: ActiveIntervention, isBreakGlass: Bool = false) {
        cooldownManager.recordMindfulPass(for: intervention.rule, isBreakGlass: isBreakGlass)
        activeIntervention = nil
    }

    /// Enforces dismissal of a distracting target via browser redirect/close or hiding a desktop app.
    public func enforceDismissal(for intervention: ActiveIntervention) async -> BrowserEnforcementResult {
        activeIntervention = nil

        guard let targetURL = intervention.targetURL else {
            intervention.application.hide()
            return .hidApplication
        }

        let now = dateProvider()
        let host = TargetRule.normalizeHost(targetURL.host ?? "")
        shieldState = .suppressed(pid: intervention.application.processIdentifier, host: host, expiresAt: now.addingTimeInterval(suppressionWindow))

        let policy = policyProvider()
        let options = BrowserEnforcementOptions(
            action: browserEnforcementAction,
            sendCmdWToNonScriptable: sendCmdWToNonScriptableBrowsers,
            ruleName: intervention.rule.name,
            blockedURL: targetURL,
            shieldPolicy: policy.shieldPolicy,
            unlockAt: policy.unlockDate,
            delaySeconds: policy.effectiveDelay(for: intervention.rule),
            isDuskCueActive: policy.isDuskCueActive
        )
        return await browserMonitor.enforceBlock(on: intervention.application, options: options)
    }

    /// Dismisses the active intervention and routes enforcement asynchronously.
    public func dismissInterventionAndCloseApp(for intervention: ActiveIntervention) {
        Task { @MainActor [weak self] in
            _ = await self?.enforceDismissal(for: intervention)
        }
    }

    // MARK: - Private Helpers

    private func handleSleepNotification() {
        guard isMonitoring else { return }
        isSystemAsleep = true
        stopPollingLoop()
    }

    private func handleWakeNotification() async {
        guard isMonitoring else { return }
        isSystemAsleep = false
        if let frontmost = NSWorkspace.shared.frontmostApplication {
            await handleActivatedApplication(frontmost)
        }
    }

    private func stopPollingLoop() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    private func startPollingLoop() {
        pollingTask?.cancel()
        let intervalNanos = UInt64(max(0.05, pollingInterval) * 1_000_000_000)

        pollingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: intervalNanos)
                } catch {
                    break
                }
                guard !Task.isCancelled, let self = self, self.isMonitoring, !self.isSystemAsleep else { break }
                guard self.activeIntervention == nil else { continue }
                guard let frontmostPID = self.frontmostPIDProvider() else { continue }
                guard let app = self.runningApplication(for: frontmostPID),
                      let bundleId = app.bundleIdentifier else {
                    self.stopPollingLoop()
                    break
                }
                if await self.browserMonitor.isSupportedBrowser(bundleIdentifier: bundleId) {
                    await self.pollActiveBrowserOnce(for: app)
                } else {
                    self.stopPollingLoop()
                    break
                }
            }
        }
    }

    private func runningApplication(for pid: pid_t) -> NSRunningApplication? {
        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.processIdentifier == pid {
            return frontmost
        }
        return NSRunningApplication(processIdentifier: pid)
    }

    private func triggerIntervention(for rule: TargetRule, application: NSRunningApplication, targetURL: URL?) {
        let intervention = ActiveIntervention(
            rule: rule,
            application: application,
            targetURL: targetURL,
            startedAt: dateProvider()
        )
        self.activeIntervention = intervention
        onInterventionTriggered?(intervention)
    }
}
