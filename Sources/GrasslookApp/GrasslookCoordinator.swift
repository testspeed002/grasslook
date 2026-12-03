// Coordinates break timers, app delays, overlays, persistence, curfew, and notifications.

import Foundation
import os
import SwiftUI

/// Coordinates break timers, app delays, overlays, audio, persistence, and analytics.
@MainActor
public final class GrasslookCoordinator: ObservableObject {
    public static let shared = GrasslookCoordinator(configStore: GrasslookCoordinator.resolvedConfigStore())

    /// Resolves a `GrasslookConfigStore` from `--config-path=<path>` or `--config-path <path>` CLI arguments.
    public static func resolvedConfigStore(
        from arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> GrasslookConfigStore {
        if let path = CLIArguments.value(for: "--config-path", in: arguments) {
            let expanded = (path as NSString).expandingTildeInPath
            return GrasslookConfigStore(fileURL: URL(fileURLWithPath: expanded))
        }
        return GrasslookConfigStore()
    }

    public let configStore: GrasslookConfigStore
    @Published public var config: GrasslookConfig
    @Published public private(set) var focusMinutesRemaining: Int? = nil

    public let scheduler: BreakScheduler
    public let interception: AppInterceptionEngine
    public let overlays: OverlayWindowController
    public let audio: AudioFeedbackManager
    public let analytics: AnalyticsManager
    public let browserDiscovery: BrowserDiscovery
    public let permissionChecker: BrowserPermissionChecker
    public let launchAtLogin: LaunchAtLoginManager
    public let notifications: PreBreakNotificationManager

    private let dateProvider: @Sendable () -> Date
    private let logger = Logger(subsystem: "com.grasslook.app", category: "Coordinator")
    private nonisolated(unsafe) var focusExpiryTask: Task<Void, Never>?

    /// Creates a coordinator hydrated from `configStore`, with optional injected dependencies for testing.
    public init(
        configStore: GrasslookConfigStore = GrasslookConfigStore(),
        scheduler: BreakScheduler? = nil,
        interception: AppInterceptionEngine? = nil,
        overlays: OverlayWindowController = OverlayWindowController(),
        audio: AudioFeedbackManager? = nil,
        analytics: AnalyticsManager = AnalyticsManager(),
        browserDiscovery: BrowserDiscovery = .shared,
        permissionChecker: BrowserPermissionChecker = BrowserPermissionChecker(),
        launchAtLogin: LaunchAtLoginManager? = nil,
        notifications: PreBreakNotificationManager? = nil,
        dateProvider: @escaping @Sendable () -> Date = { Date() }
    ) {
        let loadedConfig = configStore.load()
        self.configStore = configStore
        self.config = loadedConfig
        self.dateProvider = dateProvider

        let resolvedScheduler = scheduler ?? BreakScheduler(
            microInterval: loadedConfig.microInterval,
            microDuration: loadedConfig.microDuration,
            longInterval: loadedConfig.longInterval,
            longDuration: loadedConfig.longDuration,
            idleThreshold: loadedConfig.idleThreshold,
            smartPauseEnabled: loadedConfig.smartPauseEnabled,
            dateProvider: dateProvider
        )
        resolvedScheduler.preBreakWarningEnabled = loadedConfig.preBreakWarningEnabled
        resolvedScheduler.preBreakWarningLeadSeconds = loadedConfig.preBreakWarningLeadSeconds
        self.scheduler = resolvedScheduler

        let cooldownManager = CooldownManager(
            initialCooldowns: loadedConfig.activeCooldowns,
            dateProvider: dateProvider
        )
        let resolvedInterception = interception ?? AppInterceptionEngine(
            rules: loadedConfig.targetRules,
            cooldownManager: cooldownManager,
            dateProvider: dateProvider
        )
        resolvedInterception.browserEnforcementAction = loadedConfig.browserEnforcementAction
        resolvedInterception.sendCmdWToNonScriptableBrowsers = loadedConfig.sendCmdWToNonScriptableBrowsers
        resolvedInterception.blockingMode = loadedConfig.blockingMode
        resolvedInterception.allowedRules = loadedConfig.allowedRules
        self.interception = resolvedInterception

        self.overlays = overlays
        self.audio = audio ?? AudioFeedbackManager(
            isSoundEnabled: loadedConfig.isSoundEnabled,
            volume: loadedConfig.audioVolume
        )
        self.analytics = analytics
        self.browserDiscovery = browserDiscovery
        self.permissionChecker = permissionChecker
        self.launchAtLogin = launchAtLogin ?? LaunchAtLoginManager()
        self.notifications = notifications ?? PreBreakNotificationManager()

        if let endsAt = loadedConfig.focusSessionEndsAt {
            let remaining = endsAt.timeIntervalSince(dateProvider())
            if remaining > 0 {
                self.focusMinutesRemaining = Int(ceil(remaining / 60.0))
            }
        }

        browserDiscovery.setCustomBrowsers(Set(loadedConfig.customBrowserBundleIds))

        resolvedInterception.cooldownManager.setOnChange { [weak self] activeCooldowns in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.config.activeCooldowns = activeCooldowns
                self.persistConfig()
            }
        }

        setupBindings()
    }

    deinit {
        focusExpiryTask?.cancel()
    }

    /// Starts notifications, login-item status refresh, break scheduler, and app/browser interception.
    public func start() {
        notifications.configureIfAvailable()
        launchAtLogin.refreshStatus()
        scheduler.start()
        interception.startMonitoring()
        if isFocusSessionActive {
            scheduleFocusExpiry()
        }
    }

    /// Stops break scheduling, interception monitoring, and dismisses any open overlays.
    public func stop() {
        focusExpiryTask?.cancel()
        focusExpiryTask = nil
        scheduler.stop()
        interception.stopMonitoring()
        notifications.clearPendingWarnings()
        overlays.dismissOverlays()
    }

    /// Mutates `config`, pushes updated fields to child services, and atomically persists to disk.
    public func updateConfig(_ mutate: (inout GrasslookConfig) -> Void) {
        mutate(&config)
        applyConfigToServices()
        persistConfig()
    }

    /// Syncs live component settings into `config` and atomically persists to disk.
    public func saveConfig() {
        config.microInterval = scheduler.microInterval
        config.microDuration = scheduler.microDuration
        config.longInterval = scheduler.longInterval
        config.longDuration = scheduler.longDuration
        config.idleThreshold = scheduler.idleThreshold
        config.smartPauseEnabled = scheduler.smartPauseEnabled
        config.preBreakWarningEnabled = scheduler.preBreakWarningEnabled
        config.preBreakWarningLeadSeconds = scheduler.preBreakWarningLeadSeconds
        config.targetRules = interception.rules
        config.browserEnforcementAction = interception.browserEnforcementAction
        config.sendCmdWToNonScriptableBrowsers = interception.sendCmdWToNonScriptableBrowsers
        config.blockingMode = interception.blockingMode
        config.allowedRules = interception.allowedRules
        config.isSoundEnabled = audio.isSoundEnabled
        config.audioVolume = audio.volume
        config.activeCooldowns = interception.cooldownManager.activeCooldownsSnapshot()
        browserDiscovery.setCustomBrowsers(Set(config.customBrowserBundleIds))
        persistConfig()
    }

    private func applyConfigToServices() {
        scheduler.microInterval = config.microInterval
        scheduler.microDuration = config.microDuration
        scheduler.longInterval = config.longInterval
        scheduler.longDuration = config.longDuration
        scheduler.idleThreshold = config.idleThreshold
        scheduler.smartPauseEnabled = config.smartPauseEnabled
        scheduler.preBreakWarningEnabled = config.preBreakWarningEnabled
        scheduler.preBreakWarningLeadSeconds = config.preBreakWarningLeadSeconds

        interception.rules = config.targetRules
        interception.browserEnforcementAction = config.browserEnforcementAction
        interception.sendCmdWToNonScriptableBrowsers = config.sendCmdWToNonScriptableBrowsers
        interception.blockingMode = config.blockingMode
        interception.allowedRules = config.allowedRules

        audio.isSoundEnabled = config.isSoundEnabled
        audio.volume = config.audioVolume

        browserDiscovery.setCustomBrowsers(Set(config.customBrowserBundleIds))
    }

    // MARK: - Focus Schedule & Curfew

    /// Current late-night focus phase evaluated at the current time.
    public var currentFocusPhase: FocusPhase {
        config.focusSchedule.phase(at: dateProvider())
    }

    /// Whether curfew hours are currently active, regardless of strictness level.
    public var isCurfewActive: Bool {
        config.focusSchedule.isCurfewActive(at: dateProvider())
    }

    /// Whether strict curfew enforcement is currently active.
    public var isStrictCurfewActive: Bool {
        config.focusSchedule.isStrictCurfewActive(at: dateProvider())
    }

    /// Effective website shield access policy for blocked browser tabs.
    public var websiteShieldPolicy: WebsiteShieldAccessPolicy {
        WebsiteShieldAccessPolicy.resolve(
            blockWebsiteContinue: config.blockWebsiteContinue || isFocusSessionActive,
            isCurfewActive: isCurfewActive
        )
    }

    /// Whether a manual timed focus session is currently active.
    public var isFocusSessionActive: Bool {
        config.focusSessionEndsAt.map { $0 > dateProvider() } ?? false
    }

    /// Remaining seconds in the active focus session, or `0` when inactive.
    public var focusSessionRemaining: TimeInterval {
        max(0, config.focusSessionEndsAt?.timeIntervalSince(dateProvider()) ?? 0)
    }

    /// Upcoming unlock timestamp for locked website shields (curfew end takes precedence over focus session end).
    public var websiteShieldUnlockDate: Date? {
        let now = dateProvider()
        if config.focusSchedule.isCurfewActive(at: now) {
            return config.focusSchedule.nextCurfewEnd(after: now)
        }
        if let endsAt = config.focusSessionEndsAt, endsAt > now {
            return endsAt
        }
        return nil
    }

    /// Starts a timed manual focus session lasting at least 60 seconds and persists its end timestamp.
    public func startFocusSession(duration: TimeInterval) {
        config.focusSessionEndsAt = dateProvider().addingTimeInterval(max(60, duration))
        scheduleFocusExpiry()
        persistConfig()
        objectWillChange.send()
    }

    /// Ends any active manual focus session, cancels the expiry task, and persists config.
    public func endFocusSession() {
        focusExpiryTask?.cancel()
        focusExpiryTask = nil
        config.focusSessionEndsAt = nil
        focusMinutesRemaining = nil
        persistConfig()
        objectWillChange.send()
    }

    /// Whether the evening dusk visual cue window is currently active.
    public var isDuskCueActive: Bool {
        config.focusSchedule.isDuskCueActive(at: dateProvider())
    }

    /// Returns true if a nightly break-glass pass is currently available.
    public func canUseBreakGlassNow() -> Bool {
        config.breakGlassBudget.canUseBreakGlass(at: dateProvider(), config: config.focusSchedule)
    }

    /// Attempts to consume a break-glass pass with an intention note and persists if consumed.
    public func consumeBreakGlass(intentionNote: String, ruleName: String? = nil) -> Bool {
        let consumed = config.breakGlassBudget.consumePass(
            at: dateProvider(),
            intentionNote: intentionNote,
            ruleName: ruleName,
            config: config.focusSchedule
        )
        if consumed {
            persistConfig()
        }
        return consumed
    }

    // MARK: - Private Helpers

    private func persistConfig() {
        do {
            try configStore.save(config)
        } catch {
            logger.error("Failed to save Grasslook config: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func scheduleFocusExpiry() {
        focusExpiryTask?.cancel()
        focusExpiryTask = nil

        guard let endsAt = config.focusSessionEndsAt else {
            focusMinutesRemaining = nil
            return
        }
        let initialRemaining = endsAt.timeIntervalSince(dateProvider())
        guard initialRemaining > 0 else {
            config.focusSessionEndsAt = nil
            focusMinutesRemaining = nil
            persistConfig()
            objectWillChange.send()
            return
        }

        focusMinutesRemaining = Int(ceil(initialRemaining / 60.0))

        focusExpiryTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self = self, let currentEndsAt = self.config.focusSessionEndsAt else {
                    return
                }
                let remaining = currentEndsAt.timeIntervalSince(self.dateProvider())
                guard remaining > 0 else {
                    self.config.focusSessionEndsAt = nil
                    self.focusMinutesRemaining = nil
                    self.focusExpiryTask = nil
                    self.persistConfig()
                    self.objectWillChange.send()
                    return
                }

                self.focusMinutesRemaining = Int(ceil(remaining / 60.0))

                let secondsPastMinute = remaining.truncatingRemainder(dividingBy: 60.0)
                let stepSeconds: TimeInterval = secondsPastMinute > 0.001 ? secondsPastMinute : min(remaining, 60.0)
                let cappedStep = min(stepSeconds, 86_400 * 30)
                let sleepNanos = UInt64(ceil(cappedStep * 1_000_000_000)) + 50_000_000

                do {
                    try await Task.sleep(nanoseconds: sleepNanos)
                } catch {
                    return
                }
            }
        }
    }

    private func setupBindings() {
        scheduler.onPreBreakWarning = { [weak self] type, leadSeconds in
            self?.notifications.postPreBreakWarning(for: type, leadSeconds: leadSeconds)
        }

        notifications.onSnoozeRequested = { [weak self] in
            self?.scheduler.postponeBreak(by: 300.0)
        }

        notifications.onStartNowRequested = { [weak self] type in
            self?.scheduler.triggerBreakNow(type: type)
        }

        scheduler.onBreakStarted = { [weak self] type in
            guard let self = self else { return }
            self.notifications.clearPendingWarnings()
            self.audio.playBreakStartChime()
            let duration = (type == .micro) ? self.scheduler.microDuration : self.scheduler.longDuration
            self.overlays.presentBreakOverlay(
                scheduler: self.scheduler,
                type: type,
                duration: duration,
                strictMode: self.isStrictCurfewActive,
                isDuskCueActive: self.isDuskCueActive,
                onSkip: { [weak self] in
                    self?.scheduler.skipCurrentBreak()
                },
                onPostpone: { [weak self] in
                    self?.scheduler.postponeBreak(by: 300.0)
                }
            )
        }

        scheduler.onBreakCompleted = { [weak self] type in
            guard let self = self else { return }
            self.audio.playBreakEndChime()
            let duration = (type == .micro) ? self.scheduler.microDuration : self.scheduler.longDuration
            self.analytics.recordBreakTaken(type: type, duration: duration)
            self.overlays.dismissOverlays()
        }

        scheduler.onBreakSkipped = { [weak self] type in
            self?.analytics.recordBreakSkipped(type: type)
            self?.overlays.dismissOverlays()
        }

        scheduler.onBreakPostponed = { [weak self] _ in
            self?.overlays.dismissOverlays()
        }

        interception.policyProvider = { [weak self] in
            guard let self = self else { return .daytimeDefault }
            return InterceptionPolicySnapshot.evaluate(config: self.config, at: self.dateProvider())
        }

        interception.onWebsiteEvent = { [weak self] event in
            guard let self = self else { return }
            switch event {
            case .redirected(let rule, _, let result, let policy):
                self.audio.playBreathingCue()
                if case .redirectedToShield = result, policy.allowsContinue {
                    break
                }
                self.analytics.recordDistractionAvoided(delayDuration: rule.delayDuration)
            case .continuedFromShield(let rule):
                self.analytics.recordDistractionContinued(delayDuration: rule.delayDuration)
            case .avoidedFromShield(let rule):
                self.analytics.recordDistractionAvoided(delayDuration: rule.delayDuration)
            }
        }

        interception.onInterventionTriggered = { [weak self] intervention in
            guard let self = self else { return }
            self.audio.playBreathingCue()

            let now = self.dateProvider()
            let appName = intervention.application.localizedName ?? "Application"
            let domain = intervention.targetURL?.host
            let effectiveDuration = self.config.focusSchedule.effectiveDelayDuration(
                baseDuration: intervention.rule.delayDuration,
                at: now
            )
            let focusPhase = self.config.focusSchedule.phase(at: now)
            let strictCurfew = self.config.focusSchedule.isStrictCurfewActive(at: now)
            let duskCue = self.config.focusSchedule.isDuskCueActive(at: now)
            let isFocusLocked = self.isFocusSessionActive && !strictCurfew && self.interception.isAppAllowlistActiveNow
            let canBreakGlass = self.canUseBreakGlassNow()

            self.overlays.presentFrictionOverlay(
                appName: appName,
                domainName: domain,
                duration: effectiveDuration,
                cooldownDuration: intervention.rule.cooldownDuration,
                focusPhase: focusPhase,
                isStrictCurfew: strictCurfew,
                isDuskCueActive: duskCue,
                isFocusLocked: isFocusLocked,
                canUseBreakGlass: canBreakGlass,
                breakGlassWaitSeconds: self.config.focusSchedule.breakGlassWaitSeconds,
                breakGlassMinNoteLength: self.config.focusSchedule.breakGlassMinNoteLength,
                onProceed: { [weak self] in
                    self?.analytics.recordDistractionContinued(delayDuration: effectiveDuration)
                    self?.interception.proceedPastIntervention(for: intervention)
                },
                onBreakGlass: { [weak self] intentionNote in
                    guard let self = self else { return }
                    if self.consumeBreakGlass(intentionNote: intentionNote, ruleName: intervention.rule.name) {
                        self.analytics.recordDistractionContinued(delayDuration: effectiveDuration)
                        self.interception.proceedPastIntervention(for: intervention)
                    }
                },
                onCloseApp: { [weak self] in
                    self?.analytics.recordDistractionAvoided(delayDuration: effectiveDuration)
                    self?.interception.dismissInterventionAndCloseApp(for: intervention)
                }
            )
        }
    }
}
