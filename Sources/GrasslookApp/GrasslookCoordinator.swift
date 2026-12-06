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
    public let statusStore: GrasslookStatusStore
    public let permissionHealth: PermissionHealthMonitor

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
        permissionHealth: PermissionHealthMonitor? = nil,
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
        let resolvedNotifications = notifications ?? PreBreakNotificationManager()
        resolvedNotifications.isSoundEnabled = loadedConfig.isSoundEnabled
        self.notifications = resolvedNotifications
        let resolvedHealth = permissionHealth ?? PermissionHealthMonitor()
        self.permissionHealth = resolvedHealth
        let initialStatus = GrasslookStatus.resolve(
            breakState: resolvedScheduler.state,
            config: loadedConfig,
            focusEndsAt: loadedConfig.focusSessionEndsAt,
            now: dateProvider(),
            health: resolvedHealth.health
        )
        self.statusStore = GrasslookStatusStore(initialStatus: initialStatus)
        if let endsAt = loadedConfig.focusSessionEndsAt {
            let remaining = endsAt.timeIntervalSince(dateProvider())
            if remaining > 0 { self.focusMinutesRemaining = Int(ceil(remaining / 60.0)) }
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
        if config.preBreakWarningEnabled {
            Task { @MainActor [weak self] in
                guard let self else { return }
                _ = await self.notifications.requestAuthorizationIfNeeded()
            }
        }
        launchAtLogin.refreshStatus()
        scheduler.start()
        interception.startMonitoring()
        if isFocusSessionActive {
            scheduleFocusExpiry()
        }
        refreshStatus()
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.permissionHealth.refreshNow()
            self.refreshStatus()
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
        refreshStatus()
    }

    /// Mutates `config`, pushes updated fields to child services, and atomically persists to disk.
    public func updateConfig(_ mutate: (inout GrasslookConfig) -> Void) {
        mutate(&config)
        applyConfigToServices()
        persistConfig()
    }

    private func applyConfigToServices() {
        scheduler.updateIntervals(
            microInterval: config.microInterval,
            microDuration: config.microDuration,
            longInterval: config.longInterval,
            longDuration: config.longDuration
        )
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
        notifications.isSoundEnabled = config.isSoundEnabled

        browserDiscovery.setCustomBrowsers(Set(config.customBrowserBundleIds))
        refreshStatus()
    }

    // MARK: - Status & Quick Controls

    public func refreshStatus() {
        let now = dateProvider()
        if let endsAt = config.focusSessionEndsAt {
            let remaining = endsAt.timeIntervalSince(now)
            focusMinutesRemaining = remaining > 0 ? Int(ceil(remaining / 60.0)) : nil
        } else {
            focusMinutesRemaining = nil
        }
        let resolved = GrasslookStatus.resolve(
            breakState: scheduler.state,
            config: config,
            focusEndsAt: config.focusSessionEndsAt,
            now: now,
            health: permissionHealth.health
        )
        statusStore.update(with: resolved)
    }

    public func setPopoverVisible(_ visible: Bool) {
        statusStore.isPopoverVisible = visible
        scheduler.highPrecisionActive = visible
        if visible { refreshStatus() }
    }

    public func completeOnboarding() { updateConfig { $0.hasCompletedOnboarding = true } }
    public func resetOnboarding() { updateConfig { $0.hasCompletedOnboarding = false } }
    public func pauseBreaks(for duration: TimeInterval? = nil) { scheduler.pause(for: duration); refreshStatus() }
    public func postponeNextBreak(by seconds: TimeInterval = 300.0) { scheduler.postponeBreak(by: seconds); refreshStatus() }
    public func skipNextBreak() { scheduler.skipCurrentBreak(); refreshStatus() }

    // MARK: - Focus Schedule & Curfew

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
        InterceptionPolicySnapshot.evaluate(config: config, at: dateProvider()).shieldPolicy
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
        InterceptionPolicySnapshot.evaluate(config: config, at: dateProvider()).unlockDate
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
        refreshStatus()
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
            refreshStatus()
            return
        }
        let remaining = endsAt.timeIntervalSince(dateProvider())
        guard remaining > 0 else {
            config.focusSessionEndsAt = nil
            persistConfig()
            refreshStatus()
            objectWillChange.send()
            return
        }

        refreshStatus()
        let cappedSeconds = min(remaining, 86_400 * 30)
        let sleepNanos = UInt64(ceil(cappedSeconds * 1_000_000_000)) + 50_000_000

        focusExpiryTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: sleepNanos)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            if let currentEndsAt = self.config.focusSessionEndsAt,
               currentEndsAt.timeIntervalSince(self.dateProvider()) <= 0 {
                self.config.focusSessionEndsAt = nil
                self.focusExpiryTask = nil
                self.persistConfig()
                self.refreshStatus()
                self.objectWillChange.send()
            } else {
                self.scheduleFocusExpiry()
            }
        }
    }

    private func setupBindings() {
        scheduler.onStatusRelevantChange = { [weak self] in self?.refreshStatus() }
        overlays.onOverlaysDismissed = { [weak self] in self?.audio.stopAll() }
        scheduler.onPreBreakWarning = { [weak self] type, lead in self?.notifications.postPreBreakWarning(for: type, leadSeconds: lead) }
        notifications.onSnoozeRequested = { [weak self] in self?.scheduler.postponeBreak(by: 300.0) }
        notifications.onStartNowRequested = { [weak self] type in self?.scheduler.triggerBreakNow(type: type) }

        scheduler.onBreakStarted = { [weak self] type in
            guard let self else { return }
            if let active = self.interception.activeIntervention {
                self.interception.dismissInterventionAndCloseApp(for: active)
            }
            self.notifications.clearPendingWarnings()
            self.audio.playBreakStartChime()
            let duration = (type == .micro) ? self.scheduler.microDuration : self.scheduler.longDuration
            self.overlays.presentBreakOverlay(
                scheduler: self.scheduler,
                type: type,
                duration: duration,
                strictMode: self.isStrictCurfewActive,
                isDuskCueActive: self.isDuskCueActive,
                onSkip: { [weak self] in self?.scheduler.skipCurrentBreak() },
                onPostpone: { [weak self] in self?.scheduler.postponeBreak(by: 300.0) }
            )
        }

        scheduler.onBreakCompleted = { [weak self] type in
            guard let self else { return }
            self.overlays.dismissBreakOverlay()
            self.audio.playBreakEndChime()
            let duration = (type == .micro) ? self.scheduler.microDuration : self.scheduler.longDuration
            self.analytics.recordBreakTaken(type: type, duration: duration)
        }

        scheduler.onBreakSkipped = { [weak self] type in
            self?.analytics.recordBreakSkipped(type: type)
            self?.overlays.dismissBreakOverlay()
        }
        scheduler.onBreakPostponed = { [weak self] _ in self?.overlays.dismissBreakOverlay() }
        scheduler.onBreakInterrupted = { [weak self] in self?.overlays.dismissBreakOverlay() }

        interception.policyProvider = { [weak self] in
            guard let self else { return .daytimeDefault }
            return InterceptionPolicySnapshot.evaluate(config: self.config, at: self.dateProvider())
        }

        interception.onWebsiteEvent = { [weak self] event in
            guard let self = self else { return }
            switch event {
            case .redirected(let rule, _, let result, let policy):
                if result != .noAction && result != .hidApplication {
                    self.audio.playBreathingCue()
                }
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
            if self.overlays.activeOverlayKind == .breakOverlay {
                self.interception.dismissInterventionAndCloseApp(for: intervention)
                return
            }

            let now = self.dateProvider()
            let effectiveDuration = self.config.focusSchedule.effectiveDelayDuration(baseDuration: intervention.rule.delayDuration, at: now)
            let strictCurfew = self.config.focusSchedule.isStrictCurfewActive(at: now)
            let presented = self.overlays.presentFrictionOverlay(
                appName: intervention.application.localizedName ?? "Application",
                domainName: intervention.targetURL?.host,
                duration: effectiveDuration,
                cooldownDuration: intervention.rule.cooldownDuration,
                focusPhase: self.config.focusSchedule.phase(at: now),
                isStrictCurfew: strictCurfew,
                isDuskCueActive: self.config.focusSchedule.isDuskCueActive(at: now),
                isFocusLocked: self.isFocusSessionActive && !strictCurfew && self.interception.isAppAllowlistActiveNow,
                canUseBreakGlass: self.canUseBreakGlassNow(),
                breakGlassWaitSeconds: self.config.focusSchedule.breakGlassWaitSeconds,
                breakGlassMinNoteLength: self.config.focusSchedule.breakGlassMinNoteLength,
                onProceed: { [weak self] in
                    self?.analytics.recordDistractionContinued(delayDuration: effectiveDuration)
                    self?.interception.proceedPastIntervention(for: intervention)
                },
                onBreakGlass: { [weak self] intentionNote in
                    guard let self = self else { return false }
                    if self.consumeBreakGlass(intentionNote: intentionNote, ruleName: intervention.rule.name) {
                        self.analytics.recordDistractionContinued(delayDuration: effectiveDuration)
                        self.interception.proceedPastIntervention(for: intervention, isBreakGlass: true)
                        return true
                    }
                    return false
                },
                onCloseApp: { [weak self] in
                    self?.analytics.recordDistractionAvoided(delayDuration: effectiveDuration)
                    self?.interception.dismissInterventionAndCloseApp(for: intervention)
                }
            )
            if presented {
                self.audio.playBreathingCue()
            } else {
                self.interception.dismissInterventionAndCloseApp(for: intervention)
            }
        }
    }
}
