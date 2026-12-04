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
        s.threadId = state.threadId
        s.messages = state.messages
        s.activity = state.activity
        s.working = !state.activity.isEmpty
        s.pendingApprovals = approvals(state.messages)
        let ids = Set(state.messages.map(\.id))
        s.pending.removeAll { ids.contains($0.clientMessageId.uuidString.lowercased()) }
        s.streaming = s.streaming.filter { key, st in
            !state.messages.contains { $0.role == .assistant && ($0.turnId == st.turnId || $0.streamId == key) }
        }
        return s
    }

    public static func apply(event: NodEvent, to snapshot: ChatSnapshot) -> (snapshot: ChatSnapshot, needsRefresh: Bool) {
        var s = snapshot
        switch event {
        case .refresh:
            return (s, true)
        case .delta(let d):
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

    private static func approvals(_ messages: [Message]) -> [Message] {
        messages.filter { $0.approval?.state == .pending }
    }
}
