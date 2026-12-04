import Foundation

public struct ServerConfig: Codable, Equatable, Sendable {
    public var baseURL: URL
    public var token: String

    public init(baseURL: URL, token: String) {
        self.baseURL = baseURL
        self.token = token
    }
}

public struct OutgoingMessage: Codable, Equatable, Sendable {
    public var clientMessageId: UUID
    public var threadId: String
    public var text: String
    public var attachmentIds: [String]
    public var replyToMessageId: String?

    public init(clientMessageId: UUID = UUID(), threadId: String, text: String,
                attachmentIds: [String] = [], replyToMessageId: String? = nil) {
        self.clientMessageId = clientMessageId
        self.threadId = threadId
        self.text = text
        self.attachmentIds = attachmentIds
        self.replyToMessageId = replyToMessageId
    }
}

public struct SubmitResponse: Decodable, Equatable, Sendable {
    public var threadId: String
    public var turnId: String
    public var messageId: String
}

public enum ApprovalID {
    private static let namespace: [UInt8] = [
        0x6b, 0xa7, 0xb8, 0x11, 0x9d, 0xad, 0x11, 0xd1, 0x80, 0xb4, 0x00, 0xc0, 0x4f, 0xd4, 0x30, 0xc8,
    ]

    public static func clientMessageId(approvalId: String, approved: Bool) -> UUID {
        var h = Array(SHA1.hash(namespace + Array("\(approvalId):\(approved)".utf8)).prefix(16))
        h[6] = (h[6] & 0x0F) | 0x50
        h[8] = (h[8] & 0x3F) | 0x80
        return UUID(uuid: (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
                           h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15]))
    }
}
