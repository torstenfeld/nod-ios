import Foundation

public enum TaskStatus: String, Decodable, Equatable, Sendable {
    case queued, working, waiting, scheduled, failed, done, cancelled, unknown
    case needsYou = "needs_you"

    public init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }
}

public struct TaskWait: Decodable, Equatable, Sendable {
    public var who: String
    public var via: String
}

public struct NodTask: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var doneWhen: String?
    public var now: String?
    public var result: String?
    public var status: TaskStatus
    public var question: String?
    public var questionMessageId: String?
    public var browserHandoff: Bool?
    @LenientArray public var waitingFor: [TaskWait]
    public var nextCheck: String?
    public var createdAt: String
    public var updatedAt: String
    public var closedAt: String?
    public var messageId: String?
    @LenientArray public var steps: [String]
    public var stepIndex: Int?
}
