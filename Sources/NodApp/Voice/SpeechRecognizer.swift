import AVFoundation
import NodKit
import Speech

/// On-device German recognition. The audio engine runs for the whole voice mode (that keeps the app alive with a
/// locked screen); a recognition session only consumes its buffers between `startSession` and `stopSession`.
@MainActor
final class SpeechRecognizer {
    /// `engineLost`: the engine stopped by itself (route or configuration change); the controller restarts it.
    /// `deaf`: two sessions heard sound but no words; voice processing is the suspect.
    enum Event { case partial(String), final(String), broken, engineLost, deaf }

    var onEvent: (Event) -> Void = { _ in }
    var onLevel: (Float) -> Void = { _ in }

    private static let locale = Locale(identifier: "de-DE")
    private let recognizer = SFSpeechRecognizer(locale: SpeechRecognizer.locale)
    private var engine = AVAudioEngine()
    private let box = RequestBox()
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var startedAt = Date()
    private var quickFailures = 0
    private var engineObserver: NSObjectProtocol?
    /// Echo cancellation (`voice.echoCancellation`); the controller turns it off when sessions stay deaf.
    var voiceProcessing = true
    private var deaf = DeafSessions()
    private var loudTicks = 0
    private var heardWords = false

    /// A German note when on-device recognition is not possible. There is deliberately no server fallback.
    static func unavailableReason() -> String? {
        guard let r = SFSpeechRecognizer(locale: locale) else {
            return "Deutsche Spracherkennung gibt es auf diesem iPhone nicht."
        }
        guard r.supportsOnDeviceRecognition else {
            return "Deutsche Spracherkennung auf dem Gerät ist nicht geladen. Schalte unter Einstellungen › Allgemein › "
                + "Tastatur die Diktierfunktion mit Deutsch ein, dann lädt iOS sie. Nod iOS schickt deine Stimme nicht an Apple-Server."
        }
        return nil
    }

    /// Returns a German note when speech recognition or the microphone is not allowed.
    nonisolated static func requestPermissions() async -> String? {
        let speech = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard speech == .authorized else {
            return "Spracherkennung ist nicht erlaubt. Erlaube sie in den Einstellungen für Nod iOS."
        }
        let mic: Bool
        if #available(iOS 17, *) {
            mic = await AVAudioApplication.requestRecordPermission()
        } else {
            mic = await withCheckedContinuation { c in
                AVAudioSession.sharedInstance().requestRecordPermission { c.resume(returning: $0) }
            }
        }
        return mic ? nil : "Das Mikrofon ist nicht erlaubt. Erlaube es in den Einstellungen für Nod iOS."
    }

    /// Starts with voice processing (echo cancellation against the spoken reply); without it if that fails.
    func startEngine() throws {
        do {
            try start(voiceProcessing: voiceProcessing)
        } catch where voiceProcessing {
            engine.stop()
            try start(voiceProcessing: false)
        }
        if engineObserver == nil {
            engineObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.engine.isRunning else { return }
                    self.onEvent(.engineLost)
                }
            }
        }
    }

    private func start(voiceProcessing: Bool) throws {
        let input = engine.inputNode
        if input.isVoiceProcessingEnabled != voiceProcessing { try input.setVoiceProcessingEnabled(voiceProcessing) }
        // Read fresh each time: a Bluetooth route change alters the format, and a stale tap format crashes.
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw VoiceError("Kein Mikrofon verfügbar") }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(box: box, owner: self))
        engine.prepare()
        try engine.start()
    }

    var engineRunning: Bool { engine.isRunning }

    /// After a media services reset the old engine is unusable.
    func rebuildEngine() {
        stopEngine()
        engine = AVAudioEngine()
    }

    func resetFailures() { quickFailures = 0 }

    func stopEngine() {
        stopSession()
        if let engineObserver { NotificationCenter.default.removeObserver(engineObserver) }
        engineObserver = nil
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
    }

    /// Always ends the previous session first (VoiceLoop restarts the recognizer on a blank final).
    func startSession() {
        stopSession()
        guard let recognizer else { return onEvent(.broken) }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.taskHint = .dictation
        request.addsPunctuation = true
        startedAt = Date()
        loudTicks = 0
        heardWords = false
        box.set(request)
        task = recognizer.recognitionTask(with: request, resultHandler: Self.handler(owner: self, generation: generation))
    }

    func stopSession() {
        if task != nil { sessionEnded() }
        generation += 1
        box.set(nil)?.endAudio()
        task?.cancel()
        task = nil
    }

    var sessionAge: TimeInterval { task == nil ? 0 : Date().timeIntervalSince(startedAt) }

    private func receive(generation: Int, text: String?, isFinal: Bool, failed: Bool) {
        guard generation == self.generation else { return }
        guard isFinal || failed else {
            // The first half second can still carry the tail of the spoken reply.
            if let text, Date().timeIntervalSince(startedAt) >= 0.5 {
                heardWords = true
                onEvent(.partial(text))
            }
            return
        }
        if isFinal, !(text ?? "").isEmpty { heardWords = true }
        sessionEnded()
        task = nil
        box.set(nil)
        if failed, !isFinal, Date().timeIntervalSince(startedAt) < 1 {
            quickFailures += 1
            if quickFailures >= 3 { return onEvent(.broken) }
        } else {
            quickFailures = 0
        }
        // An error ends the session like a final; VoiceLoop sends the last partial or restarts.
        onEvent(.final(isFinal ? text ?? "" : ""))
    }

    /// Only while a session listens, so the ring does not follow the spoken reply.
    private func level(_ value: Float) {
        guard task != nil else { return }
        if value > 0.4 { loudTicks += 1 }  // above about -30 dB: the mic hears something
        onLevel(value)
    }

    private func sessionEnded() {
        let duration = Date().timeIntervalSince(startedAt)
        if deaf.sessionEnded(duration: duration, loudTicks: loudTicks, heardWords: heardWords), voiceProcessing {
            Task { @MainActor in self.onEvent(.deaf) }
        }
    }

    // Built outside the main actor: these run on audio and recognizer threads.
    nonisolated private static func tap(box: RequestBox, owner: SpeechRecognizer) -> AVAudioNodeTapBlock {
        { [weak owner] buffer, _ in
            guard box.append(buffer), let samples = buffer.floatChannelData?[0] else { return }
            let n = Int(buffer.frameLength)
            guard n > 0 else { return }
            var sum: Float = 0
            for i in 0..<n { sum += samples[i] * samples[i] }
            let db = 20 * log10(max(sqrt(sum / Float(n)), 1e-6))
            let value = min(1, max(0, (db + 50) / 50))
            Task { @MainActor in owner?.level(value) }
        }
    }

    nonisolated private static func handler(owner: SpeechRecognizer, generation: Int)
        -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        { [weak owner] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in owner?.receive(generation: generation, text: text, isFinal: isFinal, failed: failed) }
        }
    }
}

/// The current request, shared with the audio thread.
private final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var buffers = 0

    @discardableResult
    func set(_ r: SFSpeechAudioBufferRecognitionRequest?) -> SFSpeechAudioBufferRecognitionRequest? {
        lock.withLock {
            let old = request
            request = r
            return old
        }
    }

    /// Feeds the buffer; returns true for every 4th one (level updates ~12 per second).
    func append(_ buffer: AVAudioPCMBuffer) -> Bool {
        lock.withLock {
            request?.append(buffer)
            buffers += 1
            return buffers % 4 == 0
        }
    }
}

struct VoiceError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
