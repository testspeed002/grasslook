// Observable session state and cancellable timers for breathing friction overlays.

import Observation
import SwiftUI

/// Owns the countdown, breathing phase, and break-glass timers for a friction overlay.
@Observable
@MainActor
public final class OverlaySession {
    public let duration: TimeInterval
    public let breakGlassWaitSeconds: TimeInterval

    public private(set) var timeRemaining: TimeInterval
    public private(set) var isBreathingComplete: Bool = false
    public private(set) var breathPhase: String = "Inhale"
    public private(set) var breathScale: CGFloat = 0.85

    public var isBreakGlassExpanded: Bool = false
    public private(set) var breakGlassSecondsRemaining: TimeInterval
    public var breakGlassNote: String = ""

    private var hasStarted: Bool = false
    private var countdownTask: Task<Void, Never>?
    private var breakGlassTask: Task<Void, Never>?

    /// Creates a new friction overlay session with the specified breathing and break-glass durations.
    public init(duration: TimeInterval = 12.0, breakGlassWaitSeconds: TimeInterval = 30.0) {
        let clampedDuration = max(1.0, duration)
        let clampedBreakGlass = max(0.0, breakGlassWaitSeconds)
        self.duration = clampedDuration
        self.breakGlassWaitSeconds = clampedBreakGlass
        self.timeRemaining = clampedDuration
        self.breakGlassSecondsRemaining = clampedBreakGlass
    }

    /// Starts the breathing countdown once; subsequent calls are no-ops so display hot-plugs preserve state.
    public func start(reduceMotion: Bool) {
        guard !hasStarted else { return }
        hasStarted = true

        let total = duration
        timeRemaining = total
        isBreathingComplete = false
        breathPhase = "Inhale"
        breathScale = reduceMotion ? 1.0 : 0.85

        countdownTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let inhaleTime = total * (4.0 / 12.0)
            let holdTime = total * (4.0 / 12.0)
            let exhaleTime = max(0.0, total - inhaleTime - holdTime)

            await self.runPhase("Inhale", duration: inhaleTime, targetScale: 1.25, reduceMotion: reduceMotion)
            guard !Task.isCancelled else { return }

            await self.runPhase("Hold", duration: holdTime, targetScale: 1.28, reduceMotion: reduceMotion)
            guard !Task.isCancelled else { return }

            await self.runPhase("Exhale", duration: exhaleTime, targetScale: 0.85, reduceMotion: reduceMotion)
            guard !Task.isCancelled else { return }

            let completeBlock = {
                self.breathPhase = "Ready"
                self.isBreathingComplete = true
                self.breathScale = 1.0
                self.timeRemaining = 0
            }
            if reduceMotion {
                completeBlock()
            } else {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.7), completeBlock)
            }
        }
    }

    /// Expands the break-glass section and starts its wait countdown if needed.
    public func startBreakGlassCountdown() {
        isBreakGlassExpanded = true
        breakGlassTask?.cancel()
        breakGlassSecondsRemaining = breakGlassWaitSeconds
        guard breakGlassWaitSeconds > 0 else { return }

        breakGlassTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while self.breakGlassSecondsRemaining > 0 && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                self.breakGlassSecondsRemaining = max(0, self.breakGlassSecondsRemaining - 1)
            }
        }
    }

    /// Cancels all running countdown tasks immediately.
    public func cancel() {
        countdownTask?.cancel()
        countdownTask = nil
        breakGlassTask?.cancel()
        breakGlassTask = nil
    }

    private func runPhase(
        _ label: String,
        duration phaseDuration: TimeInterval,
        targetScale: CGFloat,
        reduceMotion: Bool
    ) async {
        guard phaseDuration > 0, !Task.isCancelled else { return }
        breathPhase = label

        if !reduceMotion {
            withAnimation(.easeInOut(duration: phaseDuration)) {
                breathScale = targetScale
            }
        }

        var remainingInPhase = phaseDuration
        while remainingInPhase > 0 && !Task.isCancelled {
            let step = min(1.0, remainingInPhase)
            let nanos = UInt64((step * 1_000_000_000).rounded())
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            remainingInPhase -= step
            timeRemaining = max(0, timeRemaining - step)
        }
    }
}
