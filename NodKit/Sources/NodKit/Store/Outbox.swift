import Foundation

public struct PendingAttachment: Codable, Equatable, Sendable {
    public var fileName: String
    public var mimeType: String
    public var localPath: String
    public var uploadedId: String?

    public init(fileName: String, mimeType: String, localPath: String, uploadedId: String? = nil) {
        self.fileName = fileName; self.mimeType = mimeType
        self.localPath = localPath; self.uploadedId = uploadedId
    }
}

public struct OutboxItem: Codable, Equatable, Sendable {
    public enum Status: Codable, Equatable, Sendable {
        case waiting, sending, sent, failed(String)
    }

    public var id: UUID
    public var message: OutgoingMessage
    public var attachments: [PendingAttachment]
    public var status: Status
    public var attempts: Int

    public init(id: UUID = UUID(), message: OutgoingMessage, attachments: [PendingAttachment] = [],
                status: Status = .waiting, attempts: Int = 0) {
        self.id = id; self.message = message; self.attachments = attachments
        self.status = status; self.attempts = attempts
    }

    public var pendingSend: PendingSend {
        let s: PendingStatus
        switch status {
        case .waiting, .sent: s = .waiting
        case .sending: s = .sending
        case .failed(let r): s = .failed(r)
        }
        return PendingSend(clientMessageId: message.clientMessageId, text: message.text, status: s)
    }
}

public actor Outbox {
    private let fileURL: URL
    private let client: NodClient
    private var stored: [OutboxItem] = []

    public init(fileURL: URL, client: NodClient) {
        self.fileURL = fileURL
        self.client = client
        stored = Self.load(fileURL)
    }

    public var items: [OutboxItem] { stored }
    public var pendingSends: [PendingSend] { stored.filter { $0.status != .sent }.map(\.pendingSend) }

    public func enqueue(_ m: OutgoingMessage, attachments: [PendingAttachment] = []) async throws {
        stored = Self.load(fileURL)
        stored.append(OutboxItem(message: m, attachments: attachments))
        try save()
    }

    public func flush() async {
        stored = Self.load(fileURL)
        for id in stored.filter({ $0.status == .waiting || $0.status == .sending }).map(\.id) {
            guard await process(id) else { return }
        }
    }

    /// Returns false when the flush must stop (network / retryable server error).
    private func process(_ id: UUID) async -> Bool {
        update(id) { $0.status = .sending }
        guard var item = stored.first(where: { $0.id == id }) else { return true }
        do {
            for i in item.attachments.indices where item.attachments[i].uploadedId == nil {
                let a = item.attachments[i]
                guard let data = FileManager.default.contents(atPath: a.localPath) else {
                    update(id) { $0.status = .failed("Anhang fehlt") }
                    return true
                }
                let art = try await client.upload(fileName: a.fileName, mimeType: a.mimeType, data: data)
                item.attachments[i].uploadedId = art.id
                update(id) { $0.attachments[i].uploadedId = art.id }
            }
            var m = item.message
            m.attachmentIds += item.attachments.compactMap(\.uploadedId)
            _ = try await client.send(m)
            remove(id)
            return true
        } catch NodError.conflict(let code, let reason) where (code + reason).contains("messageIdInUse") {
            remove(id)
            return true
        } catch {
            switch error {
            case NodError.unreachable, is URLError:
                update(id) { $0.status = .waiting }
                return false
            case NodError.http(let s, _) where s == 408 || s == 429 || s >= 500:
                update(id) { $0.status = .waiting; $0.attempts += 1 }
                return false
            default:
                update(id) { $0.status = .failed(ApprovalSender.reason(error)) }
                return true
            }
        }
    }

    private func update(_ id: UUID, _ body: (inout OutboxItem) -> Void) {
        stored = Self.load(fileURL)
        guard let i = stored.firstIndex(where: { $0.id == id }) else { return }
        body(&stored[i])
        try? save()
    }

    private func remove(_ id: UUID) {
        stored = Self.load(fileURL)
        stored.removeAll { $0.id == id }
        try? save()
    }

    private func save() throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(stored).write(to: fileURL, options: .atomic)
    }

    private static func load(_ url: URL) -> [OutboxItem] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        if let items = try? JSONDecoder().decode([OutboxItem].self, from: data) { return items }
        let aside = url.appendingPathExtension("corrupt")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: url, to: aside)
        return []
    }
}
