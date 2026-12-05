import Foundation

public struct ScheduleRun: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var scheduleId: String
    public var title: String
    public var turnId: String
    public var scheduledFor: String
    public var timeZone: String
    public var createdAt: String
    public var status: TurnStatus
    public var error: String?
    public var messageId: String?
    public var messagePreview: String?
    public var messageText: String?
    public var attachmentMessageId: String?
    public var costUsd: Double?
}

public struct Schedule: Decodable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Decodable, Equatable, Sendable {
        case once, recurring, unknown

        public init(from decoder: Decoder) throws {
            self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
        }
    }

    public struct ActiveRun: Decodable, Equatable, Sendable {
        public var turnId: String
        public var status: TurnStatus
        public var questionMessageId: String?
    }

    public var id: String
    public var title: String
    public var prompt: String
    public var kind: Kind
    public var cron: String?
    public var runAt: String?
    public var timeZone: String
    public var enabled: Bool
    public var revision: Int
    public var nextRun: String?
    public var lastRun: ScheduleRun?
    public var activeRun: ActiveRun?
    public var monthlyUsd: Double?
}
