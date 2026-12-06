import AVFoundation

/// Speaks the coaching cues over the video ("3, 2, 1", "Squats", "Rest. Next, Lunges").
/// Uses its own system audio session, so it mixes over the video instead of pausing it.
@MainActor
final class SpeechCoach {
    private let synthesizer: AVSpeechSynthesizer = {
        let s = AVSpeechSynthesizer()
        s.usesApplicationAudioSession = false
        return s
    }()
    private var tracker = CueTracker()

    /// Called on every clock tick with the video time. Says nothing while paused or after a seek.
    func update(_ timeline: WorkoutTimeline, time: Double, isPlaying: Bool, skipping: Set<Int>) {
        let cues = tracker.update(timeline, time: time, isPlaying: isPlaying, skipping: skipping)
        guard CueSettings.shared.speech else { return }
        for cue in cues {
            // Never let a long "Rest. Next, …" run into the countdown or the start.
            switch cue {
            case .go, .countdown(3): synthesizer.stopSpeaking(at: .word)
            default: break
            }
            let utterance = AVSpeechUtterance(string: cue.spoken)
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.1
            synthesizer.speak(utterance)
        }
    }

    func stop() { synthesizer.stopSpeaking(at: .immediate) }
}
