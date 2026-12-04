import AVFoundation

/// Speaks text with the chosen (or best installed) German voice, or plays an audio reply.
/// `onFinish` fires when either ends, is cancelled or fails.
@MainActor
final class SpeechSpeaker: NSObject {
    var onFinish: () -> Void = {}

    private var synth = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?

    override init() {
        super.init()
        synth.delegate = self
    }

    func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.voice()
        let rate = UserDefaults.standard.object(forKey: "voice.rate") as? Double ?? Double(AVSpeechUtteranceDefaultSpeechRate)
        utterance.rate = Float(rate)
        synth.speak(utterance)
    }

    func play(_ data: Data) {
        do {
            let player = try AVAudioPlayer(data: data)
            player.delegate = self
            self.player = player
            guard player.play() else { throw VoiceError("Wiedergabe fehlgeschlagen") }
        } catch {
            player = nil
            onFinish()
        }
    }

    var isActive: Bool { synth.isSpeaking || player?.isPlaying == true }

    /// After a media services reset the old synthesizer is unusable.
    func rebuild() {
        stop()
        synth = AVSpeechSynthesizer()
        synth.delegate = self
    }

    /// Cancelling speech reports `onFinish` through the delegate; a stopped player does not.
    func stop() {
        synth.stopSpeaking(at: .immediate)
        player?.stop()
        player = nil
    }

    /// The voice from settings, else the best German voice: premium > enhanced > default.
    static func voice() -> AVSpeechSynthesisVoice? {
        if let id = UserDefaults.standard.string(forKey: "voice.identifier"), !id.isEmpty,
           let chosen = AVSpeechSynthesisVoice(identifier: id) {
            return chosen
        }
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == "de-DE" }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: "de-DE")
    }

    private func finished() { onFinish() }
}

extension SpeechSpeaker: AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.finished() }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in self.finished() }
    }
}
