import Foundation

public struct ServerConfig: Codable, Equatable, Sendable {
    public var baseURL: URL
    public var token: String

    public init(baseURL: URL, token: String) {
        self.baseURL = baseURL
        self.token = token
    }

    static func hostName(_ url: URL) -> String {
        (url.host ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
    }

    /// scheme://host[:port], what outbox items are bound to.
    public var origin: String {
        "\(baseURL.scheme?.lowercased() ?? "")://\(Self.hostName(baseURL))" + (baseURL.port.map { ":\($0)" } ?? "")
    }

    public func validate() throws {
        let u = baseURL
        let host = Self.hostName(u)
        guard !host.isEmpty else { throw NodError.insecureURL("Server URL has no host.") }
        let scheme = u.scheme?.lowercased()
        let loopback = ["localhost", "127.0.0.1", "::1"].contains(host)
        guard scheme == "https" || (scheme == "http" && loopback) else {
            throw NodError.insecureURL("Use https:// (plain http is only allowed for localhost).")
        }
        guard u.user == nil, u.password == nil, u.query == nil, u.fragment == nil else {
            throw NodError.insecureURL("Server URL must not contain credentials, a query or a fragment.")
        }
    }

    public static func validated(baseURL: URL, token: String) throws -> ServerConfig {
        let c = ServerConfig(baseURL: baseURL, token: token)
        try c.validate()
        return c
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
        uuid5("\(approvalId):\(approved)")
    }

    /// Answer to a question without an open interaction: a retry of the same choice reuses the id.
    public static func clientMessageId(questionId: String, choiceIds: [String]) -> UUID {
        uuid5("question:\(questionId):\(choiceIds.joined(separator: ","))")
    }

    private static func uuid5(_ name: String) -> UUID {
        var h = Array(SHA1.hash(namespace + Array(name.utf8)).prefix(16))
        h[6] = (h[6] & 0x0F) | 0x50
        h[8] = (h[8] & 0x3F) | 0x80
        return UUID(uuid: (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
                           h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15]))
    }
}
