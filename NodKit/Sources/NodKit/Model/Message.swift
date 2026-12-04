import Foundation

public struct Artifact: Decodable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var mimeType: String
    public var size: Int?
    public var url: String
    public var source: String?
}

public struct AnswerChoice: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var label: String
    public var description: String?
}

public struct AnswerChoices: Decodable, Equatable, Sendable {
    @LenientArray public var options: [AnswerChoice]
    public var multiple: Bool
}

public enum InteractionStatus: String, Decodable, Equatable, Sendable {
    case open, selected, fulfilled, superseded, expired, cancelled, unknown

    public init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }
}

public struct Interaction: Decodable, Equatable, Sendable {
    public var id: String
    public var status: InteractionStatus
    @LenientArray public var selectedOptionIds: [String]
    public var validUntil: String?
}

public struct ReplyRef: Decodable, Equatable, Sendable {
    public var id: String
    public var role: Message.Role
    public var text: String
    public var isQuote: Bool?
}

public struct Message: Decodable, Identifiable, Equatable, Sendable {
    public enum Role: String, Decodable, Equatable, Sendable {
        case user, assistant, unknown

        public init(from decoder: Decoder) throws {
            self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
        }
    }

    public var id: String
    public var role: Role
    public var text: String
    public var displayText: String?
    public var turnId: String?
    public var createdAt: String
    @LenientArray public var attachments: [Artifact]
    public var presentation: Presentation?
    public var approval: Approval?
    public var answerChoices: AnswerChoices?
    public var interaction: Interaction?
    public var streamId: String?
    public var replyTo: ReplyRef?
    public var audioCaption: String?
}

public struct MessagePage: Decodable, Sendable {
    @LenientArray public var messages: [Message]
    public var hasMore: Bool
}
