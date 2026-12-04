import Foundation

public enum PendingStatus: Equatable, Sendable {
    case waiting, sending, failed(String)
}

public struct PendingSend: Equatable, Sendable {
    public var clientMessageId: UUID
    public var text: String
    public var status: PendingStatus

    public init(clientMessageId: UUID, text: String, status: PendingStatus) {
        self.clientMessageId = clientMessageId; self.text = text; self.status = status
    }
}

public struct StreamingText: Equatable, Sendable {
    public var turnId: String
    public var text: String
    public var done: Bool

    public init(turnId: String, text: String, done: Bool = false) {
        self.turnId = turnId; self.text = text; self.done = done
    }
}

public struct ChatSnapshot: Equatable, Sendable {
    public var threadId: String
    public var messages: [Message]
    /// Keyed by streamId, or turnId when the delta has no streamId.
    public var streaming: [String: StreamingText]
    public var pending: [PendingSend]
    public var activity: [Activity]
    public var working: Bool
    public var pendingApprovals: [Message]

    public init(threadId: String, messages: [Message] = [], streaming: [String: StreamingText] = [:],
                pending: [PendingSend] = [], activity: [Activity] = [], working: Bool = false,
                pendingApprovals: [Message] = []) {
        self.threadId = threadId; self.messages = messages; self.streaming = streaming
        self.pending = pending; self.activity = activity; self.working = working
        self.pendingApprovals = pendingApprovals
    }

    public static func empty(threadId: String = "") -> ChatSnapshot { ChatSnapshot(threadId: threadId) }
}

public enum ChatReducer {
    public static func apply(state: AppState, to snapshot: ChatSnapshot) -> ChatSnapshot {
        var s = snapshot
        let switched = !snapshot.threadId.isEmpty && snapshot.threadId != state.threadId
        s.threadId = state.threadId
        s.messages = switched ? state.messages : olderThan(state.messages, in: snapshot.messages) + state.messages
        s.activity = state.activity
        s.working = !state.activity.isEmpty
        s.pendingApprovals = approvals(s.messages)
        let ids = Set(state.messages.map(\.id))
        s.pending.removeAll { ids.contains($0.clientMessageId.uuidString.lowercased()) }
        s.streaming = switched ? [:] : s.streaming.filter { key, st in
            !st.done && !hasFinal(state.messages, turnId: st.turnId, streamId: key)
        }
        return s
    }

    public static func apply(event: NodEvent, to snapshot: ChatSnapshot) -> (snapshot: ChatSnapshot, needsRefresh: Bool) {
        var s = snapshot
        switch event {
        case .refresh:
            return (s, true)
        case .delta(let d):
            if !s.threadId.isEmpty && d.threadId != s.threadId { return (s, false) }
            if hasFinal(s.messages, turnId: d.turnId, streamId: d.streamId) { return (s, d.done) }
            let key = d.streamId ?? d.turnId
            var entry = s.streaming[key] ?? StreamingText(turnId: d.turnId, text: "")
            entry.text += d.text
            entry.done = entry.done || d.done
            s.streaming[key] = entry
            return (s, d.done)
        case .activity(let a):
            s.activity = a
            s.working = !a.isEmpty
            return (s, false)
        case .working, .trace, .unknown:
            return (s, false)
        }
    }

    public static func appendEarlier(_ page: [Message], to snapshot: ChatSnapshot) -> ChatSnapshot {
        var s = snapshot
        let have = Set(s.messages.map(\.id))
        s.messages = page.filter { !have.contains($0.id) } + s.messages
        s.pendingApprovals = approvals(s.messages)
        return s
    }

    /// Earlier pages loaded via `appendEarlier` predate the state's window; keep them across refreshes.
    private static func olderThan(_ incoming: [Message], in existing: [Message]) -> [Message] {
        guard let oldest = incoming.first else { return [] }
        let ids = Set(incoming.map(\.id))
        if let i = existing.firstIndex(where: { $0.id == oldest.id }) {
            return existing[..<i].filter { !ids.contains($0.id) }
        }
        return existing.filter { $0.createdAt < oldest.createdAt && !ids.contains($0.id) }
    }

    private static func hasFinal(_ messages: [Message], turnId: String, streamId: String?) -> Bool {
        messages.contains { $0.role == .assistant && ($0.turnId == turnId || (streamId != nil && $0.streamId == streamId)) }
    }

    private static func approvals(_ messages: [Message]) -> [Message] {
        messages.filter { $0.approval?.state == .pending }
    }
}
