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

    /// The reply text for chosen options, like the web UI's `choiceAnswerText`.
    public func answerText(optionIds: [String]) -> String {
        options.filter { optionIds.contains($0.id) }.map { o in
            let label = o.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let detail = o.description?.trimmingCharacters(in: .whitespacesAndNewlines), !detail.isEmpty,
                  detail.lowercased() != label.lowercased() else { return label }
            return "\(label): \(detail)"
        }.joined(separator: "\n")
    }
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
    /// Server-side: the question still waits for an answer (choices are live).
    public var answerChoicesPending: Bool?
    public var interaction: Interaction?
    public var streamId: String?
    public var replyTo: ReplyRef?
    public var audioCaption: String?

    private enum Keys: String, CodingKey {
        case id, role, text, displayText, turnId, createdAt, attachments, presentation, approval
        case answerChoices, answerChoicesPending, interaction, streamId, replyTo, audioCaption
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(String.self, forKey: .id)
        role = try c.decode(Role.self, forKey: .role)
        text = try c.decode(String.self, forKey: .text)
        displayText = try? c.decodeIfPresent(String.self, forKey: .displayText)
        turnId = try? c.decodeIfPresent(String.self, forKey: .turnId)
        createdAt = try c.decode(String.self, forKey: .createdAt)
        _attachments = try c.decode(LenientArray<Artifact>.self, forKey: .attachments)
        let hasPresentation = c.contains(.presentation) && ((try? c.decodeNil(forKey: .presentation)) == false)
        presentation = (try? c.decodeIfPresent(Presentation.self, forKey: .presentation))
            ?? (hasPresentation ? Presentation.unknown(type: "") : nil)
        approval = try? c.decodeIfPresent(Approval.self, forKey: .approval)
        answerChoices = try? c.decodeIfPresent(AnswerChoices.self, forKey: .answerChoices)
        answerChoicesPending = try? c.decodeIfPresent(Bool.self, forKey: .answerChoicesPending)
        interaction = try? c.decodeIfPresent(Interaction.self, forKey: .interaction)
        streamId = try? c.decodeIfPresent(String.self, forKey: .streamId)
        replyTo = try? c.decodeIfPresent(ReplyRef.self, forKey: .replyTo)
        audioCaption = try? c.decodeIfPresent(String.self, forKey: .audioCaption)
    }
}

public struct MessagePage: Decodable, Sendable {
    @LenientArray public var messages: [Message]
    public var hasMore: Bool
}
