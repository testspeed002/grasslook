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

    public init(isSoundEnabled: Bool = true, volume: Float = 0.7, breathingSoundName: String = "Blow") {
        self.isSoundEnabled = isSoundEnabled
        self.volume = volume
        self.breathingSoundName = breathingSoundName
    }

    public func playBreakStartChime() {
        guard isSoundEnabled else { return }
        playSystemSound(named: "Glass")
    }

    public func playBreakEndChime() {
        guard isSoundEnabled else { return }
        playSystemSound(named: "Hero")
    }

    public func playBreathingCue() {
        guard isSoundEnabled else { return }
        if !playSystemSound(named: breathingSoundName) {
            if !playSystemSound(named: "Blow") {
                playSystemSound(named: "Tink")
            }
        }
    }

    @discardableResult
    private func playSystemSound(named name: String) -> Bool {
        guard let base = NSSound(named: NSSound.Name(name)),
              let sound = base.copy() as? NSSound else {
            return false
        }
        sound.volume = volume
        return sound.play()
    }
}
