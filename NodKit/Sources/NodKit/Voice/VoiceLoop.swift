public enum VoiceState: Equatable, Sendable {
    case idle, listening
    case hearing(partial: String)
    case sending(String)
    case waiting(turnId: String)
    case speaking(messageId: String)
    case failed(String)
}

public enum VoiceInput: Equatable, Sendable {
    case start
    case partial(String)
    case silence(Duration)
    case final(String)
    case sent(turnId: String)
    case sendFailed(String)
    case replyArrived(messageId: String, text: String)
    case audioReplyArrived(messageId: String, artifactId: String)
    case speechFinished
    case stop
}

public enum VoiceEffect: Equatable, Sendable {
    case startRecognizer, stopRecognizer
    case send(String)
    case speak(String)
    case playArtifact(String)
}

public struct VoiceLoop: Sendable {
    public var state: VoiceState
    public let silenceThreshold: Duration

    public init(state: VoiceState = .idle, silenceThreshold: Duration = .milliseconds(1200)) {
        self.state = state
        self.silenceThreshold = silenceThreshold
    }

    public mutating func handle(_ input: VoiceInput) -> [VoiceEffect] {
        switch (state, input) {
        case (.idle, .start):
            state = .listening
            return [.startRecognizer]
        case (.listening, .partial(let t)), (.hearing, .partial(let t)):
            if !Self.blank(t) { state = .hearing(partial: t) }
            return []
        case (.hearing(let p), .silence(let d)) where d >= silenceThreshold:
            return beginSend(p)
        case (.hearing(let p), .final(let t)):
            return beginSend(Self.blank(t) ? p : t)
        case (.listening, .final(let t)):
            return Self.blank(t) ? [.startRecognizer] : beginSend(t)
        case (.sending, .sent(let id)):
            state = .waiting(turnId: id)
            return []
        case (.sending, .sendFailed(let r)), (.waiting, .sendFailed(let r)):
            state = .failed(r)
            return [.speak("Nicht gesendet: \(r)")]
        case (.waiting, .replyArrived(let id, let text)):
            if Self.blank(text) {
                state = .listening
                return [.startRecognizer]
            }
            state = .speaking(messageId: id)
            return [.speak(text)]
        case (.waiting, .audioReplyArrived(let id, let artifact)):
            state = .speaking(messageId: id)
            return [.playArtifact(artifact)]
        case (.speaking, .speechFinished), (.failed, .speechFinished):
            state = .listening
            return [.startRecognizer]
        case (.idle, .stop):
            return []
        case (_, .stop):
            state = .idle
            return [.stopRecognizer]
        default:
            return []
        }
    }

    private mutating func beginSend(_ text: String) -> [VoiceEffect] {
        guard !Self.blank(text) else { return [] }
        state = .sending(text)
        return [.stopRecognizer, .send(text)]
    }

    private static func blank(_ s: String) -> Bool {
        s.allSatisfy(\.isWhitespace)
    }
}
