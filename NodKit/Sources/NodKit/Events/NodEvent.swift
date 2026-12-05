import Foundation

public struct Delta: Equatable, Sendable {
    public var threadId: String
    public var turnId: String
    /// A chunk to append, not the accumulated text (server flushes buffered text per delta).
    public var text: String
    public var streamId: String?
    public var done: Bool

    public init(threadId: String, turnId: String, text: String, streamId: String?, done: Bool) {
        self.threadId = threadId; self.turnId = turnId; self.text = text
        self.streamId = streamId; self.done = done
    }
}

public enum NodEvent: Equatable, Sendable {
    case refresh
    case working
    case delta(Delta)
    case activity([Activity])
    case trace(turnId: String)
    case unknown(String)
}
