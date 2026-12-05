import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public final class NodClient: Sendable {
    public let config: ServerConfig
    private let transport: HTTPTransport

    public init(config: ServerConfig, transport: HTTPTransport = URLSessionTransport()) {
        self.config = config
        self.transport = transport
    }

    public func health() async throws -> Bool {
        _ = try await perform(request("api/health"))
        return true
    }

    public func state() async throws -> AppState {
        try await get("api/state")
    }

    public func messages(before: String? = nil, beforeId: String? = nil, threadId: String? = nil)
        async throws -> (messages: [Message], hasMore: Bool)
    {
        let query = [("before", before), ("beforeId", beforeId), ("threadId", threadId)]
            .compactMap { name, value in value.map { URLQueryItem(name: name, value: $0) } }
        let page: MessagePage = try await decode(perform(request("api/messages", query: query)))
        return (page.messages, page.hasMore)
    }

    public func send(_ m: OutgoingMessage) async throws -> SubmitResponse {
        try await submit(MessageBody(
            text: m.text, attachmentIds: m.attachmentIds, replyToMessageId: m.replyToMessageId,
            approvalAnswer: nil, clientMessageId: m.clientMessageId.uuidString.lowercased(),
            threadId: m.threadId.isEmpty ? nil : m.threadId))
    }

    public func answerApproval(messageId: String, approvalId: String, approved: Bool, threadId: String)
        async throws -> SubmitResponse
    {
        try await submit(MessageBody(
            text: approved ? "Freigegeben" : "Abgelehnt", attachmentIds: nil, replyToMessageId: messageId,
            approvalAnswer: .init(approvalId: approvalId, approved: approved),
            clientMessageId: ApprovalID.clientMessageId(approvalId: approvalId, approved: approved)
                .uuidString.lowercased(),
            threadId: threadId))
    }

    /// Reply to a question without an open interaction (what the web UI does for answer choices).
    public func answerQuestion(messageId: String, choiceIds: [String], text: String, threadId: String)
        async throws -> SubmitResponse
    {
        try await submit(MessageBody(
            text: text, attachmentIds: nil, replyToMessageId: messageId, approvalAnswer: nil,
            questionAnswer: .init(choiceIds: choiceIds),
            clientMessageId: ApprovalID.clientMessageId(questionId: messageId, choiceIds: choiceIds)
                .uuidString.lowercased(),
            threadId: threadId))
    }

    public func selectInteraction(id: String, optionIds: [String]) async throws {
        _ = try await perform(try json("api/interactions/\(id)/select", ["optionIds": optionIds]))
    }

    public func upload(fileName: String, mimeType: String, data: Data) async throws -> Artifact {
        let boundary = "nod-\(UUID().uuidString)"
        var body = Data()
        let safeName = fileName.replacingOccurrences(of: "\"", with: "_")
            .replacingOccurrences(of: "\r", with: "_").replacingOccurrences(of: "\n", with: "_")
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(safeName)\"\r\nContent-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var req = request("api/uploads", method: "POST")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        return try await decode(perform(req))
    }

    public func stop() async throws {
        _ = try await perform(request("api/thread/stop", method: "POST"))
    }

    public func schedules() async throws -> [Schedule] { try await get("api/schedules") }
    public func tasks() async throws -> [NodTask] { try await get("api/tasks") }
    public func preferences() async throws -> Preferences { try await get("api/preferences") }

    public func artifactData(id: String) async throws -> Data {
        try await perform(request("api/artifacts/\(id)"))
    }

    public func artifactURL(id: String) -> URL {
        config.baseURL.appendingPathComponent("api/artifacts/\(id)")
    }

    public func accessRequest() throws -> URLRequest {
        try config.validate()
        var req = try json("api/access", ["key": config.token])
        req.setValue(nil, forHTTPHeaderField: "Authorization")
        return req
    }

    private struct MessageBody: Encodable {
        struct Approval: Encodable { var approvalId: String; var approved: Bool }
        struct Question: Encodable { var choiceIds: [String] }
        var text: String
        var attachmentIds: [String]?
        var replyToMessageId: String?
        var approvalAnswer: Approval?
        var questionAnswer: Question? = nil
        var clientMessageId: String
        /// nil = the server's current thread (the share extension has no thread).
        var threadId: String?
    }

    private func submit(_ body: MessageBody) async throws -> SubmitResponse {
        var req = request("api/messages", method: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(body)
        return try await decode(perform(req))
    }

    private func request(_ path: String, method: String = "GET", query: [URLQueryItem] = []) -> URLRequest {
        var url = config.baseURL.appendingPathComponent(path)
        if !query.isEmpty, var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            c.queryItems = query
            url = c.url ?? url
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return req
    }

    private func json(_ path: String, _ body: [String: Any]) throws -> URLRequest {
        var req = request(path, method: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        try await decode(perform(request(path)))
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw NodError.decoding(String(describing: error)) }
    }

    @discardableResult
    private func perform(_ req: URLRequest) async throws -> Data {
        try config.validate()
        guard let url = req.url, url.scheme?.lowercased() == config.baseURL.scheme?.lowercased(),
              ServerConfig.hostName(url) == ServerConfig.hostName(config.baseURL),
              url.port == config.baseURL.port
        else { throw NodError.insecureURL("Request target differs from the configured server.") }
        let data: Data, response: HTTPURLResponse
        do { (data, response) = try await transport.send(req) }
        catch let e as NodError { throw e }
        catch { throw NodError.unreachable(error.localizedDescription) }
        guard !(200..<300).contains(response.statusCode) else { return data }
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let reason = (obj?["error"] as? String) ?? (obj?["message"] as? String)
            ?? String(decoding: data, as: UTF8.self)
        switch response.statusCode {
        case 401: throw NodError.unauthorized
        case 403 where reason.contains("host is not permitted"): throw NodError.hostRejected
        case 409: throw NodError.conflict(code: (obj?["code"] as? String) ?? "", reason: reason)
        default: throw NodError.http(status: response.statusCode, reason: reason)
        }
    }
}
