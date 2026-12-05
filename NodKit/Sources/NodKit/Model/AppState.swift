import Foundation

public enum TurnStatus: String, Decodable, Equatable, Sendable {
    case queued, running, succeeded, waiting, failed, cancelled, unknown

    public init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }
}

public struct Turn: Decodable, Equatable, Sendable, Identifiable {
    public enum Source: String, Decodable, Equatable, Sendable {
        case user, schedule, event, resume, task, unknown

        public init(from decoder: Decoder) throws {
            self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
        }
    }

    public var id: String
    public var status: TurnStatus
    public var source: Source
    public var createdAt: String
    public var finishedAt: String?
    public var error: String?
    public var handoffMessageId: String?
}

public struct Activity: Decodable, Equatable, Sendable {
    public var turnId: String
    public var taskId: String?
    public var title: String?
    public var step: String?
    public var site: String?
    public var since: String
    public var doing: String
    public var tool: String?
    public var model: String?
}

public struct AppState: Decodable, Sendable {
    public var threadId: String
    @LenientArray public var messages: [Message]
    @LenientArray public var turns: [Turn]
    @LenientArray public var tasks: [NodTask]
    @LenientArray public var activity: [Activity]
    public var hasEarlierMessages: Bool

    private enum Keys: String, CodingKey {
        case threadId, messages, turns, tasks, activity, hasEarlierMessages
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        threadId = try c.decode(String.self, forKey: .threadId)
        _messages = try c.decode(LenientArray<Message>.self, forKey: .messages)
        _turns = try c.decode(LenientArray<Turn>.self, forKey: .turns)
        _tasks = try c.decode(LenientArray<NodTask>.self, forKey: .tasks)
        _activity = try c.decode(LenientArray<Activity>.self, forKey: .activity)
        hasEarlierMessages = try c.decodeIfPresent(Bool.self, forKey: .hasEarlierMessages) ?? false
    }
}
