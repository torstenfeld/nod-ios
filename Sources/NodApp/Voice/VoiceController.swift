import AVFoundation
import Combine
import NodKit
import os
import UIKit

/// Drives `VoiceLoop`: recognizer, silence timer, sending via the outbox, reply watching and speech.
/// Driver duties from VoiceLoop: every send ends in `sent`/`sendFailed`, every speak in `speechFinished`,
/// `stop` halts speech itself, and the recognizer is always stopped before it starts again.
/// Anything that pauses without the user's doing is spoken, so a silent stop in the car cannot happen unnoticed.
@MainActor
final class VoiceController: ObservableObject {
    static let offlineNote = "Offline – ich sende später"
    static let noReplyNote = "Nod antwortet nicht – die Nachricht ist angekommen"
    /// `failed` reasons spoken and shown as they are, without VoiceLoop's "Nicht gesendet:" prefix.
    static let lostNote = "Verbindung weg – die Antwort kommt in den Chat"
    static let plainNotes: Set<String> = [offlineNote, noReplyNote, lostNote]
    private static let log = Logger(subsystem: "de.torstenfeld.nodios", category: "voice")
    private static let sendTimeout: TimeInterval = 90
    /// Restart an idle recognizer before Apple's ~1 min task limit.
    private static let sessionLimit: TimeInterval = 50
    /// A short SSE drop (cell handover) must not abort the turn.
    private static let offlineGrace: TimeInterval = 5
    /// Speaking without speech or playback for this long means a lost callback.
    private static let speakerWatchdog: TimeInterval = 15

    @Published private(set) var state: VoiceState = .idle
    @Published private(set) var heard = ""
    @Published private(set) var level: Float = 0
    /// Why the voice mode is not listening (permission, no on-device recognition, audio error).
    @Published private(set) var notice: String?
    /// The notice is fixed in the iOS settings (permission, dictation language).
    @Published private(set) var noticeNeedsSettings = false
    @Published private(set) var running = false
    /// Opened by a link without the auto-start setting: nothing starts before a tap.
    let autostart: Bool

    private var loop: VoiceLoop
    private let model: AppModel
    private let recognizer = SpeechRecognizer()
    private let speaker = SpeechSpeaker()
    private var sentId: UUID?
    private var sendDeadline = Date.distantFuture
    private var replyWatch: ReplyWatch?
    private var lastPartial = ""
    private var lastPartialAt = Date()
    private var speechEndedAt: Date?
    private var startToken = 0
    private var offlineSince: Date?
    private var speakerIdleSince: Date?
    private var resumeAfterInterruption = false
    /// The engine is stopped (interruption, failure) and must start again before listening.
    private var engineDown = false
    private var starting = false
    private var recovering = false
    /// Bumped by interruptions, media resets and `end()`: an audio start awaited across one is void.
    private var audioEpoch = 0
    private var ended = false
    private var timer: Timer?
    private var watch: AnyCancellable?
    private var observers: [NSObjectProtocol] = []
    /// Start listening once the spoken notice (not a VoiceLoop speak) has finished.
    private var listenAfterNote = false
    private var noteAt = Date()
    private var startedAt = Date()
    private var turns = 0

    init(model: AppModel, autostart: Bool) {
        self.model = model
        self.autostart = autostart
        let silence = UserDefaults.standard.object(forKey: "voice.silence") as? Double ?? 1.2
        loop = VoiceLoop(silenceThreshold: .milliseconds(Int(silence * 1000)))
    }

    private var readAloud: Bool { UserDefaults.standard.object(forKey: "voice.readAloud") as? Bool ?? true }

    private var isListening: Bool {
        switch state {
        case .listening, .hearing: return true
        default: return false
        }
    }

    // MARK: Lifecycle

    func begin() async {
        guard !running, !ended, !starting else { return }
        starting = true
        defer { starting = false }
        notice = nil
        if let denied = await SpeechRecognizer.requestPermissions() { return show(denied, settings: true) }
        guard !ended else { return }
        if let reason = SpeechRecognizer.unavailableReason() { return show(reason, settings: true) }
        recognizer.voiceProcessing = UserDefaults.standard.object(forKey: "voice.echoCancellation") as? Bool ?? true
        let started = await startAudio()
        guard started, !ended else {
            // `end()` does nothing before `running`, so an engine started after the sheet closed is stopped here.
            recognizer.stopEngine()
            if !ended { show("Das Mikrofon startet nicht. Tippe auf den Knopf, um es erneut zu versuchen.") }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            return
        }
        running = true
        startedAt = Date()
        turns = 0
        model.voiceActive = true
        recognizer.onEvent = { [weak self] in self?.recognized($0) }
        recognizer.onLevel = { [weak self] in self?.level = $0 }
        speaker.onFinish = { [weak self] in
            guard let self else { return }
            self.speechEndedAt = Date()
            if self.listenAfterNote {
                self.listenAfterNote = false
                if self.isListening { self.startRecognizer() }
            }
            self.feed(.speechFinished)
        }
        watch = model.$snapshot.sink { [weak self] s in self?.check(s) }
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let began = raw.flatMap(AVAudioSession.InterruptionType.init) == .began
                MainActor.assumeIsolated { self?.interrupted(began: began) }
            },
            center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.mediaReset() }
            },
        ]
        feed(.start)
    }

    /// Sheet closed (button or swipe): everything stops and the audio session is handed back.
    func end() {
        ended = true
        audioEpoch += 1
        guard running else { return }
        running = false
        model.analytics.track(.voiceSessionEnded(durationSeconds: Int(Date().timeIntervalSince(startedAt).rounded()), turns: turns))
        feed(.stop)
        speaker.stop()
        recognizer.stopEngine()
        timer?.invalidate()
        timer = nil
        watch = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        model.voiceActive = false
        if UIApplication.shared.applicationState == .background { model.pause() }
    }

    /// The big button: start (first tap after a link), pause or continue.
    func toggle() {
        guard running else {
            Task { await begin() }
            return
        }
        if state == .idle {
            notice = nil
            recognizer.resetFailures()
            Task { await resume() }
        } else {
            pause()
        }
    }

    private func pause() {
        feed(.stop)
        speaker.stop()
    }

    /// Pauses without the user's doing: show and say why.
    private func halt(_ text: String) {
        pause()
        show(text)
        speaker.speak(text)
    }

    private func show(_ text: String, settings: Bool = false) {
        notice = text
        noticeNeedsSettings = settings
    }

    private func resume() async {
        guard running, !ended else { return }
        if engineDown {
            let epoch = audioEpoch
            let started = await startAudio()
            guard stillWanted(epoch) else { return }
            guard started else {
                return halt("Das Mikrofon startet nicht. Tippe auf den Knopf, um es erneut zu versuchen.")
            }
        }
        feed(.start)
    }

    /// After an awaited audio start. Sheet closed: the engine is stopped. An interruption or reset came meanwhile:
    /// its own handling owns the engine now, so nothing is touched.
    private func stillWanted(_ epoch: Int) -> Bool {
        if !running || ended {
            recognizer.stopEngine()
            engineDown = true
            return false
        }
        return epoch == audioEpoch
    }

    /// Session and engine, one retry after half a second (Bluetooth routes often need a moment).
    /// No retry once the sheet closed or an interruption came during the wait.
    private func startAudio() async -> Bool {
        let epoch = audioEpoch
        for attempt in 0..<2 {
            if attempt > 0 {
                try? await Task.sleep(for: .milliseconds(500))
                guard !ended, epoch == audioEpoch else { break }
            }
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playAndRecord, mode: .voiceChat,
                                        options: [.defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP])
                try session.setActive(true)
                try recognizer.startEngine()
                engineDown = false
                return true
            } catch {
                recognizer.stopEngine()
            }
        }
        engineDown = true
        return false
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
            startRecognizer()
        case .stopRecognizer:
            startToken += 1
            recognizer.stopSession()
            level = 0
            if state == .idle {
                sentId = nil
                replyWatch = nil
            }
        case .send(let text):
            send(text)
        case .speak(let text):
            if case .speaking = state, !readAloud { return finishLater() }
            if case .failed(let reason) = state, Self.plainNotes.contains(reason) { return speaker.speak(reason) }
            speaker.speak(text)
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

    /// After speech the start waits for the output latency plus 0.3 s, so the reply's tail is not heard as input.
    private func startRecognizer() {
        startToken += 1
        let token = startToken
        recognizer.stopSession()
        let latency = AVAudioSession.sharedInstance().outputLatency + 0.3
        let wait = speechEndedAt.map { $0.addingTimeInterval(latency).timeIntervalSinceNow } ?? 0
        let start = { [weak self] in
            guard let self, token == self.startToken, self.isListening else { return }
            self.lastPartial = ""
            self.lastPartialAt = Date()
            self.recognizer.startSession()
        }
        guard wait > 0 else { return start() }
        Task {
            try? await Task.sleep(for: .seconds(wait))
            start()
        }
    }

    private func finishLater() {
        Task { self.feed(.speechFinished) }
    }

    private func send(_ text: String) {
        guard let id = model.send(text: text, source: .voice) else { return feed(.sendFailed("Nicht verbunden")) }
        // Queued in the outbox; it goes out on reconnect, its reply then shows in the chat only.
        if case .offline = model.connection { return feed(.sendFailed(Self.offlineNote)) }
        sentId = id
        sendDeadline = Date().addingTimeInterval(Self.sendTimeout)
        offlineSince = nil
        check(model.snapshot)
    }

    /// Snapshot changes and timer ticks: delivery, failure, reply, timeout.
    private func check(_ s: ChatSnapshot) {
        if case .sending = state, let id = sentId {
            if let reason = VoiceReply.failure(clientMessageId: id, in: s) {
                return feed(.sendFailed(reason))
            } else if let turn = VoiceReply.turnId(clientMessageId: id, in: s) {
                replyWatch = ReplyWatch(turnId: turn, snapshot: s, now: Date())
                feed(.sent(turnId: turn))
            } else if Date() > sendDeadline {
                return feed(.sendFailed("Keine Antwort"))
            }
        }
        guard case .waiting = state, var watch = replyWatch else { return }
        let decision = watch.update(s, now: Date())
        replyWatch = watch
        switch decision {
        case .wait: break
        case .deliver(let reply): turns += 1; feed(reply)
        case .timedOut: feed(.sendFailed(Self.noReplyNote))
        }
    }

    private func tick() {
        let now = Date()
        switch state {
        case .hearing:
            feed(.silence(.milliseconds(Int(now.timeIntervalSince(lastPartialAt) * 1000))))
        case .listening where recognizer.sessionAge > Self.sessionLimit:
            startRecognizer()
        case .listening where listenAfterNote && now.timeIntervalSince(noteAt) > Self.speakerWatchdog:
            listenAfterNote = false
            startRecognizer()
        case .sending, .waiting:
            checkConnection(now)
            check(model.snapshot)
        default:
            break
        }
        if isListening, !engineDown, !recognizer.engineRunning { Task { await recoverEngine() } }
        switch state {
        case .speaking, .failed:
            if speaker.isActive {
                speakerIdleSince = nil
            } else if now.timeIntervalSince(speakerIdleSince ?? now) > Self.speakerWatchdog {
                speakerIdleSince = nil
                feed(.speechFinished)
            } else if speakerIdleSince == nil {
                speakerIdleSince = now
            }
        default:
            speakerIdleSince = nil
        }
    }

    /// Offline for a few seconds while sending or waiting: say so and listen again. A queued message goes out
    /// later; a delivered one gets its reply in the chat.
    private func checkConnection(_ now: Date) {
        guard case .offline = model.connection else { offlineSince = nil; return }
        let since = offlineSince ?? now
        offlineSince = since
        if now.timeIntervalSince(since) >= Self.offlineGrace {
            offlineSince = nil
            if case .waiting = state { return feed(.sendFailed(Self.lostNote)) }
            feed(.sendFailed(Self.offlineNote))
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
            recognizer.stopEngine()
            engineDown = true
            halt("Die Spracherkennung startet nicht. Tippe auf den Knopf, um es erneut zu versuchen.")
        case .engineLost:
            Task { await recoverEngine() }
        case .deaf:
            guard recognizer.voiceProcessing else { return }
            recognizer.voiceProcessing = false
            Self.log.notice("Echo cancellation off: two sessions heard sound but no words")
            Task {
                await recoverEngine(listen: false)
                guard isListening else { return }
                listenAfterNote = true
                noteAt = Date()
                speaker.speak("Echo-Unterdrückung aus")
            }
        }
    }

    /// The engine stopped on its own (route change, Bluetooth): what was heard is sent, then the engine restarts,
    /// with the session if one was listening.
    private func recoverEngine(listen: Bool = true) async {
        guard running, !recovering else { return }
        recovering = true
        defer { recovering = false }
        if case .hearing(let partial) = state { feed(.final(partial)) }
        recognizer.stopEngine()
        let epoch = audioEpoch
        let started = await startAudio()
        guard stillWanted(epoch) else { return }
        if started {
            notice = nil
            if listen, isListening { startRecognizer() }
        } else {
            halt("Das Mikrofon ist ausgefallen. Tippe auf den Knopf, um es erneut zu versuchen.")
        }
    }

    // MARK: Calls and other interruptions

    /// Hands-free: after a call the mode resumes even without `.shouldResume`, and says so if it cannot.
    private func interrupted(began: Bool) {
        if began {
            audioEpoch += 1
            resumeAfterInterruption = resumeAfterInterruption || state != .idle
            pause()
            recognizer.stopEngine()
            engineDown = true
            return
        }
        guard resumeAfterInterruption, running else { return }
        audioEpoch += 1
        let epoch = audioEpoch
        Task {
            let started = await startAudio()
            // Cleared only now: a new interruption during the start keeps the intent to resume after it.
            guard stillWanted(epoch) else { return }
            resumeAfterInterruption = false
            guard started else {
                return halt("Nach der Unterbrechung startet das Mikrofon nicht. Tippe auf den Knopf.")
            }
            notice = nil
            feed(.start)
        }
    }

    private func mediaReset() {
        guard running else { return }
        let wasActive = state != .idle
        audioEpoch += 1
        pause()
        recognizer.rebuildEngine()
        speaker.rebuild()
        engineDown = true
        guard wasActive else { return }
        let epoch = audioEpoch
        Task {
            let started = await startAudio()
            guard stillWanted(epoch) else {
                if running, !ended { resumeAfterInterruption = true }
                return
            }
            guard started else {
                return halt("Die Audio-Dienste wurden neu gestartet, das Mikrofon startet nicht. Tippe auf den Knopf.")
            }
            notice = nil
            feed(.start)
        }
    }
}
