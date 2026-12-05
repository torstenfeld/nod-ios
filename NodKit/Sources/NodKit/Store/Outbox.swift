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
    /// `ServerConfig.origin` the item was queued for; nil (files from before) = the current server.
    public var server: String?

    public init(id: UUID = UUID(), message: OutgoingMessage, attachments: [PendingAttachment] = [],
                status: Status = .waiting, attempts: Int = 0, server: String? = nil) {
        self.id = id; self.message = message; self.attachments = attachments
        self.status = status; self.attempts = attempts; self.server = server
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
    private var flushing = false
    private let onFailure: (@Sendable (Error) -> Void)?

    public init(fileURL: URL, client: NodClient, onFailure: (@Sendable (Error) -> Void)? = nil) {
        self.fileURL = fileURL
        self.client = client
        self.onFailure = onFailure
        stored = (try? Self.load(fileURL)) ?? []
    }

    public var items: [OutboxItem] { stored }
    public var pendingSends: [PendingSend] { stored.filter { $0.status != .sent }.map(\.pendingSend) }

    public func enqueue(_ m: OutgoingMessage, attachments: [PendingAttachment] = []) async throws {
        try reload()
        stored.append(OutboxItem(message: m, attachments: attachments, server: client.config.origin))
        try save()
    }

    public func retry(id: UUID) throws {
        try update(id) { if case .failed = $0.status { $0.status = .waiting } }
    }

    public func discard(id: UUID) throws { try remove(id) }

    /// A flush called while one runs returns at once; the running one re-reads the file until nothing waits,
    /// so items queued meanwhile go out with it. Every `true` from `process` leaves its item non-waiting.
    public func flush() async {
        guard !flushing else { return }
        flushing = true
        defer { flushing = false }
        guard (try? dropForeign()) != nil else { return }
        while true {
            guard (try? reload()) != nil else { return }
            // Foreign items showing up later belong to a newer Outbox (server switch while this one sends): skip them.
            let ids = stored.filter { ($0.status == .waiting || $0.status == .sending) && isMine($0) }.map(\.id)
            if ids.isEmpty { return }
            for id in ids {
                guard await process(id) else { return }
            }
        }
    }

    /// Returns false when the flush must stop (network / retryable server error / unwritable file).
    private func process(_ id: UUID) async -> Bool {
        do { try update(id) { $0.status = .sending } } catch { return false }
        guard var item = stored.first(where: { $0.id == id }) else { return true }
        do {
            for i in item.attachments.indices where item.attachments[i].uploadedId == nil {
                let a = item.attachments[i]
                guard let data = FileManager.default.contents(atPath: a.localPath) else {
                    try update(id) { $0.status = .failed("Anhang fehlt") }
                    return true
                }
                let art = try await client.upload(fileName: a.fileName, mimeType: a.mimeType, data: data)
                item.attachments[i].uploadedId = art.id
                try update(id) { $0.attachments[i].uploadedId = art.id }
            }
            var m = item.message
            m.attachmentIds += item.attachments.compactMap(\.uploadedId)
            _ = try await client.send(m)
            try remove(id)
            Self.deleteFiles(item)
            return true
        } catch NodError.conflict(let code, let reason)
            // The server sends no code for this, only the text (thread.ts messageIdInUse).
            where code == "messageIdInUse" || reason.localizedCaseInsensitiveContains("already in use") {
            guard (try? remove(id)) != nil else { return false }
            Self.deleteFiles(item)
            return true
        } catch {
            // A failed write below leaves the item as .sending on disk; it is retried (idempotently) later.
            switch error {
            case NodError.unreachable, is URLError:
                try? update(id) { $0.status = .waiting }
                return false
            case NodError.http(let s, _) where s == 408 || s == 429 || s >= 500:
                try? update(id) { $0.status = .waiting; $0.attempts += 1 }
                return false
            case is CocoaError, is DecodingError, is EncodingError:
                return false
            default:
                onFailure?(error)
                return (try? update(id) { $0.status = .failed(ApprovalSender.reason(error)) }) != nil
            }
        }
    }

    private func isMine(_ item: OutboxItem) -> Bool { item.server == nil || item.server == client.config.origin }

    /// Items queued for another server (switch or kill mid-switch) never go to this one: dropped with their files.
    private func dropForeign() throws {
        try reload()
        let foreign = stored.filter { !isMine($0) }
        guard !foreign.isEmpty else { return }
        stored.removeAll { !isMine($0) }
        try save()
        foreign.forEach(Self.deleteFiles)
    }

    private static func deleteFiles(_ item: OutboxItem) {
        for a in item.attachments { try? FileManager.default.removeItem(atPath: a.localPath) }
    }

    private func reload() throws { stored = try Self.load(fileURL) }

    private func update(_ id: UUID, _ body: (inout OutboxItem) -> Void) throws {
        try reload()
        guard let i = stored.firstIndex(where: { $0.id == id }) else { return }
        body(&stored[i])
        try save()
    }

    private func remove(_ id: UUID) throws {
        try reload()
        stored.removeAll { $0.id == id }
        try save()
    }

    private func save() throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(stored).write(to: fileURL, options: .atomic)
        #if canImport(Darwin)
        // The atomic write replaces the file, so the flag is set again after every save.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = fileURL
        try? url.setResourceValues(values)
        #endif
    }

    /// Missing file -> empty; unreadable file -> throws (never overwrite what we could not read).
    private static func load(_ url: URL) throws -> [OutboxItem] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        if let items = try? JSONDecoder().decode([OutboxItem].self, from: data) { return items }
        let aside = url.appendingPathExtension("corrupt")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: url, to: aside)
        return []
    }
}
