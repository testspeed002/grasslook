import Foundation
import AppKit
import Combine

@MainActor
public protocol AudioFeedbackProtocol: AnyObject {
    func playBreakStartChime()
    func playBreakEndChime()
    func playBreathingCue()
}

/// Plays sound cues for breaks and breathing delays.
@MainActor
public final class AudioFeedbackManager: ObservableObject, AudioFeedbackProtocol {
    @Published public var isSoundEnabled: Bool = true
    @Published public var volume: Float = 0.7
    @Published public var breathingSoundName: String = "Blow"

    private var soundCache: [String: NSSound] = [:]

    public init(isSoundEnabled: Bool = true, volume: Float = 0.7, breathingSoundName: String = "Blow") {
        self.isSoundEnabled = isSoundEnabled
        self.volume = volume
        self.breathingSoundName = breathingSoundName
    }

    public func playBreakStartChime() {
        announceForVoiceOver("Break started")
        guard isSoundEnabled else { return }
        playSystemSound(named: "Glass")
    }

    public func playBreakEndChime() {
        announceForVoiceOver("Break complete")
        guard isSoundEnabled else { return }
        playSystemSound(named: "Hero")
    }

    public func playBreathingCue() {
        announceForVoiceOver("Take a breath")
        guard isSoundEnabled else { return }
        if !playSystemSound(named: breathingSoundName) {
            if !playSystemSound(named: "Blow") {
                playSystemSound(named: "Tink")
            }
        }
    }

    /// Stops any currently playing cached sound cues.
    public func stopAll() {
        for sound in soundCache.values where sound.isPlaying {
            sound.stop()
        }
    }

    /// Posts a high-priority VoiceOver announcement when the application instance is active.
    public func announceForVoiceOver(_ message: String) {
        guard let app = NSApp else { return }
        NSAccessibility.post(
            element: app,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )
    }

    @discardableResult
    private func playSystemSound(named name: String) -> Bool {
        guard let sound = cachedSound(named: name) else {
            return false
        }
        sound.stop()
        sound.currentTime = 0
        sound.volume = volume
        return sound.play()
    }

    private func cachedSound(named name: String) -> NSSound? {
        if let existing = soundCache[name] {
            return existing
        }
        guard let base = NSSound(named: NSSound.Name(name)),
              let copy = base.copy() as? NSSound else {
            return nil
        }
        if soundCache.count >= 3 {
            if let evictKey = soundCache.keys.first(where: { $0 != "Glass" && $0 != "Hero" }) ?? soundCache.keys.first {
                soundCache[evictKey]?.stop()
                soundCache.removeValue(forKey: evictKey)
            }
        }
        soundCache[name] = copy
        return copy
    }
}
