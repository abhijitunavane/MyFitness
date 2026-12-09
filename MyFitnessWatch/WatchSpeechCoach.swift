import AVFoundation

/// Speaks the coaching cues on the watch ("3", "2", "1", "Squats", "Rest. Next, Lunges"), through
/// its speaker or connected headphones. The audio session stays active between the numbers of a
/// countdown (switching it off and on between words can swallow the next one) and is released a
/// few seconds after the last word, so other audio comes back to full volume.
@MainActor
final class WatchSpeechCoach: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var release: Task<Void, Never>?
    private var active = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Ducks other audio, or mixes over it at full volume, as the "Lower music for cues" switch says.
    private func configure() {
        let options: AVAudioSession.CategoryOptions = CueSettings.shared.duckMusic ? [.duckOthers] : [.mixWithOthers]
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: options)
    }

    func speak(_ cues: [Cue]) {
        guard !cues.isEmpty else { return }
        release?.cancel()
        if !active {
            configure()
            active = (try? AVAudioSession.sharedInstance().setActive(true)) != nil
        }
        for cue in cues {
            if cue.interrupts, synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
            let utterance = AVSpeechUtterance(string: cue.spoken)
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.1
            synthesizer.speak(utterance)
        }
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        releaseSoon(after: 0)
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in if !self.synthesizer.isSpeaking { self.releaseSoon(after: 3) } }
    }

    private func releaseSoon(after seconds: Double) {
        release?.cancel()
        release = Task { [weak self] in
            if seconds > 0 { guard (try? await Task.sleep(for: .seconds(seconds))) != nil else { return } }
            guard let self, !self.synthesizer.isSpeaking, self.active else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            self.active = false
        }
    }
}
