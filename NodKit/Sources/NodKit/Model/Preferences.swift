import Foundation

public enum SpeechReplyMode: String, Decodable, Equatable, Sendable {
    case auto, voice, always, never, unknown

    public init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }
}

public struct Preferences: Decodable, Equatable, Sendable {
    public var quietHoursEnabled: Bool
    public var quietStart: String
    public var quietEnd: String
    public var speechReply: SpeechReplyMode?
    public var speechVoice: String?
    public var timeZone: String?
    public var proactivePaused: Bool?
}
