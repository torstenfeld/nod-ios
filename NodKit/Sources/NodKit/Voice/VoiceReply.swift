import Foundation

/// Snapshot lookups the voice driver turns into `VoiceInput`s, and the text it speaks.
public enum VoiceReply {
    /// The turn of a sent message, once the server has stored it (its id is the lowercased clientMessageId).
    public static func turnId(clientMessageId: UUID, in s: ChatSnapshot) -> String? {
        let id = clientMessageId.uuidString.lowercased()
        return s.messages.first { $0.id == id }?.turnId
    }

    public static func failure(clientMessageId: UUID, in s: ChatSnapshot) -> String? {
        guard case .failed(let reason) = s.pending.first(where: { $0.clientMessageId == clientMessageId })?.status
        else { return nil }
        return reason
    }

    /// Nod still works on the turn: an activity or an open stream.
    public static func isBusy(turnId: String, in s: ChatSnapshot) -> Bool {
        s.activity.contains { $0.turnId == turnId } || s.streaming.values.contains { $0.turnId == turnId && !$0.done }
    }

    /// Changes whenever the turn moves on; the driver's reply timeout restarts on a change.
    public static func progress(turnId: String, in s: ChatSnapshot) -> String {
        let steps = s.activity.filter { $0.turnId == turnId }.map { "\($0.title ?? "")|\($0.step ?? "")|\($0.doing)" }
        let streamed = s.streaming.values.filter { $0.turnId == turnId }.reduce(0) { $0 + $1.text.count }
        return "\(steps.joined(separator: ";"))#\(streamed)#\(replies(turnId, s).count)"
    }

    /// All assistant messages of the turn as one reply; an audio attachment plays only when there is nothing to read.
    public static func input(turnId: String, in s: ChatSnapshot) -> VoiceInput? {
        let replies = replies(turnId, s)
        guard let last = replies.last else { return nil }
        let text = replies.map(spokenText).filter { !$0.isEmpty }.joined(separator: "\n")
        if text.isEmpty, let audio = replies.flatMap(\.attachments).first(where: { $0.mimeType.hasPrefix("audio/") }) {
            return .audioReplyArrived(messageId: last.id, artifactId: audio.id)
        }
        return .replyArrived(messageId: last.id, text: text)
    }

    public static func spokenText(_ m: Message) -> String {
        var parts = [plain(m.text)]
        if let choices = m.answerChoices, !choices.options.isEmpty {
            parts.append("Optionen: \(choices.options.map(\.label).joined(separator: ", ")).")
        }
        if parts[0].isEmpty, m.presentation != nil { parts[0] = "Ich habe dir eine Karte in den Chat gelegt." }
        return parts.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Markdown to speakable text: no markup characters, no URLs read out letter by letter, no code.
    public static func plain(_ markdown: String) -> String {
        MarkdownBlock.parse(markdown).compactMap { block -> String? in
            switch block {
            case .paragraph(let t), .bullet(_, let t, _): return inline(t)
            case .heading(let t):
                let h = inline(t)
                return h.last.map { ".!?:".contains($0) } == true ? h : h + "."
            case .code: return "Code steht im Chat."
            case .rule: return nil
            }
        }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private static func replies(_ turnId: String, _ s: ChatSnapshot) -> [Message] {
        s.messages.filter { $0.role == .assistant && $0.turnId == turnId }
    }

    private static func inline(_ text: String) -> String {
        var t = text
        let rules: [(String, String)] = [
            (#"!?\[([^\]]*)\]\([^)]*\)"#, "$1"),
            (#"https?://[^\s)]+"#, "Link"),
            (#"\*\*|__|~~|`"#, ""),
            (#"(?<![\w*])[*_]([^*_\n]+)[*_](?![\w*])"#, "$1"),
        ]
        for (pattern, template) in rules {
            t = t.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return t.trimmingCharacters(in: .whitespaces)
    }
}

/// When a waiting turn's reply is read: once the turn has been settled (not busy, no new progress) for `settle`,
/// so a short gap between Nod's steps does not cut the answer; after `timeout` without progress it gives up.
public struct ReplyWatch: Sendable {
    public enum Decision: Equatable, Sendable { case wait, deliver(VoiceInput), timedOut }

    public let turnId: String
    public var settle: TimeInterval = 1.8
    public var timeout: TimeInterval = 90
    private var progress: String
    private var progressAt: Date
    private var settledSince: Date?

    public init(turnId: String, snapshot: ChatSnapshot, now: Date) {
        self.turnId = turnId
        progress = VoiceReply.progress(turnId: turnId, in: snapshot)
        progressAt = now
    }

    public mutating func update(_ s: ChatSnapshot, now: Date) -> Decision {
        let p = VoiceReply.progress(turnId: turnId, in: s)
        if p != progress {
            progress = p
            progressAt = now
            settledSince = nil
        }
        if VoiceReply.isBusy(turnId: turnId, in: s) {
            settledSince = nil
        } else if settledSince == nil {
            settledSince = now
        }
        let reply = VoiceReply.input(turnId: turnId, in: s)
        if let reply, let since = settledSince, now.timeIntervalSince(since) >= settle { return .deliver(reply) }
        if now.timeIntervalSince(progressAt) > timeout { return reply.map(Decision.deliver) ?? .timedOut }
        return .wait
    }
}
