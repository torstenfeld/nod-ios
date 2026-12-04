import AVFoundation
import Combine
import NodKit
import UIKit

/// Drives `VoiceLoop`: recognizer, silence timer, sending via the outbox, reply watching and speech.
/// Driver duties from VoiceLoop: every send ends in `sent`/`sendFailed`, every speak in `speechFinished`,
/// `stop` halts speech itself, and the recognizer is always stopped before it starts again.
@MainActor
final class VoiceController: ObservableObject {
    static let offlineNote = "Offline – ich sende später"
    private static let replyTimeout: TimeInterval = 90
    /// Restart an idle recognizer before Apple's ~1 min task limit.
    private static let sessionLimit: TimeInterval = 50

    @Published private(set) var state: VoiceState = .idle
    @Published private(set) var heard = ""
    @Published private(set) var level: Float = 0
    /// Why the voice mode cannot run (permission, no on-device recognition, audio error).
    @Published private(set) var notice: String?
    @Published private(set) var running = false

    private var loop: VoiceLoop
    private let model: AppModel
    private let recognizer = SpeechRecognizer()
    private let speaker = SpeechSpeaker()
    private var sentId: UUID?
    private var deadline = Date.distantFuture
    private var progress = ""
    private var lastPartial = ""
    private var lastPartialAt = Date()
    private var resumeAfterInterruption = false
    /// The engine was stopped by an interruption and must start again before listening.
    private var engineDown = false
    private var ended = false
    private var timer: Timer?
    private var watch: AnyCancellable?
    private var interruptions: NSObjectProtocol?

    init(model: AppModel) {
        self.model = model
        let silence = UserDefaults.standard.object(forKey: "voice.silence") as? Double ?? 1.2
        loop = VoiceLoop(silenceThreshold: .milliseconds(Int(silence * 1000)))
    }

    private var readAloud: Bool { UserDefaults.standard.object(forKey: "voice.readAloud") as? Bool ?? true }

    // MARK: Lifecycle

    func begin() async {
        guard !running, !ended else { return }
        if let reason = SpeechRecognizer.unavailableReason() { notice = reason; return }
        if let denied = await SpeechRecognizer.requestPermissions() { notice = denied; return }
        guard !ended else { return }
        do {
            try Self.activateSession()
            try recognizer.startEngine()
        } catch {
            notice = "Audio startet nicht: \(error.localizedDescription)"
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            return
        }
        notice = nil
        running = true
        model.voiceActive = true
        recognizer.onEvent = { [weak self] in self?.recognized($0) }
        recognizer.onLevel = { [weak self] in self?.level = $0 }
        speaker.onFinish = { [weak self] in self?.feed(.speechFinished) }
        watch = model.$snapshot.sink { [weak self] s in self?.check(s) }
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        interruptions = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let began = raw.flatMap(AVAudioSession.InterruptionType.init) == .began
            let resume = AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
            MainActor.assumeIsolated { self?.interrupted(began: began, resume: resume) }
        }
        feed(.start)
    }

    /// Sheet closed (button or swipe): everything stops and the audio session is handed back.
    func end() {
        ended = true
        guard running else { return }
        running = false
        feed(.stop)
        speaker.stop()
        recognizer.stopEngine()
        timer?.invalidate()
        timer = nil
        watch = nil
        if let interruptions { NotificationCenter.default.removeObserver(interruptions) }
        interruptions = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        model.voiceActive = false
        if UIApplication.shared.applicationState == .background { model.pause() }
    }

    /// The big button: pause or continue.
    func toggle() {
        guard running else { return }
        if state == .idle {
            notice = nil
            restartAudio()
        } else {
            pause()
        }
    }

    private func pause() {
        feed(.stop)
        speaker.stop()
    }

    private static func activateSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat,
                                options: [.defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP])
        try session.setActive(true)
    }

    // MARK: Loop

    private func feed(_ input: VoiceInput) {
        let effects = loop.handle(input)
        state = loop.state
        switch state {
        case .hearing(let partial): heard = partial
        case .sending(let text): heard = text
        case .listening: heard = ""
        default: break
        }
        for effect in effects { run(effect) }
    }

    private func run(_ effect: VoiceEffect) {
        switch effect {
        case .startRecognizer:
            lastPartial = ""
            lastPartialAt = Date()
            recognizer.startSession()
        case .stopRecognizer:
            recognizer.stopSession()
            if state == .idle { sentId = nil }
        case .send(let text):
            send(text)
        case .speak(let text):
            if case .speaking = state, !readAloud { return finishLater() }
            speaker.speak(state == .failed(Self.offlineNote) ? Self.offlineNote : text)
        case .playArtifact(let id):
            guard readAloud else { return finishLater() }
            Task {
                do {
                    let data = try await model.artifactData(id: id)
                    guard case .speaking = state else { return }
                    speaker.play(data)
                } catch {
                    feed(.speechFinished)
                }
            }
        }
    }

    private func finishLater() {
        Task { self.feed(.speechFinished) }
    }

    private func send(_ text: String) {
        guard let id = model.send(text: text) else { return feed(.sendFailed("Nicht verbunden")) }
        // Queued in the outbox; it goes out on reconnect, its reply then shows in the chat only.
        if case .offline = model.connection { return feed(.sendFailed(Self.offlineNote)) }
        sentId = id
        deadline = Date().addingTimeInterval(Self.replyTimeout)
        progress = ""
        check(model.snapshot)
    }

    /// Snapshot changes and timer ticks: delivery, failure, reply, timeout.
    private func check(_ s: ChatSnapshot) {
        if case .sending = state, let id = sentId {
            if let reason = VoiceReply.failure(clientMessageId: id, in: s) {
                feed(.sendFailed(reason))
            } else if let turn = VoiceReply.turnId(clientMessageId: id, in: s) {
                feed(.sent(turnId: turn))
            } else if Date() > deadline {
                feed(.sendFailed("Keine Antwort"))
            }
        }
        guard case .waiting(let turn) = state else { return }
        let now = VoiceReply.progress(turnId: turn, in: s)
        if now != progress {
            progress = now
            deadline = Date().addingTimeInterval(Self.replyTimeout)
        }
        if !VoiceReply.isBusy(turnId: turn, in: s), let reply = VoiceReply.input(turnId: turn, in: s) {
            feed(reply)
        } else if Date() > deadline {
            feed(VoiceReply.input(turnId: turn, in: s) ?? .sendFailed("Keine Antwort"))
        }
    }

    private func tick() {
        switch state {
        case .hearing:
            feed(.silence(.milliseconds(Int(Date().timeIntervalSince(lastPartialAt) * 1000))))
        case .listening where recognizer.sessionAge > Self.sessionLimit:
            run(.startRecognizer)
        case .sending, .waiting:
            check(model.snapshot)
        default:
            break
        }
    }

    private func recognized(_ event: SpeechRecognizer.Event) {
        switch event {
        case .partial(let text):
            if text != lastPartial {
                lastPartial = text
                lastPartialAt = Date()
            }
            feed(.partial(text))
        case .final(let text):
            feed(.final(text))
        case .broken:
            notice = "Die Spracherkennung startet nicht. Tippe auf den Knopf, um es erneut zu versuchen."
            pause()
            recognizer.stopEngine()
            engineDown = true
        }
    }

    // MARK: Calls and other interruptions

    private func interrupted(began: Bool, resume: Bool) {
        if began {
            resumeAfterInterruption = state != .idle
            pause()
            recognizer.stopEngine()
            engineDown = true
            return
        }
        if resume, resumeAfterInterruption, running { restartAudio() }
    }

    private func restartAudio() {
        if engineDown {
            do {
                try Self.activateSession()
                try recognizer.startEngine()
                engineDown = false
            } catch {
                notice = "Audio startet nicht: \(error.localizedDescription)"
                return
            }
        }
        feed(.start)
    }
}
