import Foundation

public struct Field: Decodable, Equatable, Sendable {
    public var label: String
    public var value: String
}

public enum ApprovalState: String, Decodable, Equatable, Sendable {
    case pending, working, done, declined, expired, uncertain, unknown

    public init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }
}

public struct Approval: Decodable, Equatable, Sendable {
    public var id: String
    public var state: ApprovalState
    public var title: String
    public var app: String
    public var slug: String
    @LenientArray public var fields: [Field]
    public var body: String?
    public var decline: String?
    public var failure: String?
    public var cardQuestion: String?
}
