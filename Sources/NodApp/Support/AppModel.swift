import Foundation
import NodKit
import SwiftUI

enum ConnectionState: Equatable {
    case connecting, live, offline(String)
}

/// `ObservableObject` instead of `@Observable` because the deployment target is iOS 16.
@MainActor
final class AppModel: ObservableObject {
    static let defaultURL = "https://nod.example.ts.net"

    @Published private(set) var config: ServerConfig?
    @Published private(set) var snapshot = ChatSnapshot.empty()
    @Published private(set) var connection = ConnectionState.connecting
    @Published private(set) var hasEarlier = false

    private var client: NodClient?
    private var outbox: Outbox?
    private var approvals: ApprovalSender?
    private var loop: Task<Void, Never>?
    private var pendingRefresh: Task<Void, Never>?

    init() {
        if let saved = Keychain.load() { use(saved) }
    }

    // MARK: Session

    /// Onboarding: validate, check `health()` and `state()`, then store in the keychain and go live.
    func signIn(url: String, token: String) async throws {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = URL(string: url.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw NodError.insecureURL("unparsable")
        }
        guard !token.isEmpty else { throw NodError.unauthorized }
        let config = try ServerConfig.validated(baseURL: base, token: token)
        let probe = NodClient(config: config)
        _ = try await probe.health()
        let state = try await probe.state()
        try Keychain.save(config)
        pause()
        use(config)
        snapshot = ChatReducer.apply(state: state, to: .empty())
        hasEarlier = state.hasEarlierMessages
        connect()
    }

    func signOut() {
        pause()
        Keychain.delete()
        config = nil
        client = nil
        outbox = nil
        approvals = nil
        snapshot = .empty()
        hasEarlier = false
        connection = .connecting
    }

    private func use(_ config: ServerConfig) {
        let client = NodClient(config: config)
        self.config = config
        self.client = client
        outbox = Outbox(fileURL: AppGroup.directory.appendingPathComponent("outbox.json"), client: client)
        approvals = ApprovalSender(client: client)
    }

    // MARK: Connection loop

    /// (Re)starts the loop: full state, flush outbox, SSE; on error offline + backoff + reconnect.
    func connect() {
        guard let config else { return }
        loop?.cancel()
        connection = .connecting
        loop = Task {
            var attempt = 0
            while !Task.isCancelled {
                do {
                    try await refresh()
                    attempt = 0
                    connection = .live
                    await flushOutbox()
                    for try await event in URLSessionEventSource(config: config).events() {
                        handle(event)
                    }
                } catch NodError.unauthorized {
                    if !Task.isCancelled { connection = .offline(Self.describe(NodError.unauthorized)) }
                    return
                } catch {
                    if Task.isCancelled { return }
                    connection = .offline(Self.describe(error))
                }
                if Task.isCancelled { return }
                attempt += 1
                try? await Task.sleep(for: BackoffPolicy().delay(attempt: attempt))
            }
        }
    }

    /// Background: stop SSE and pending refreshes. `resume()` reconnects with a full state.
    func pause() {
        loop?.cancel()
        loop = nil
        pendingRefresh?.cancel()
        pendingRefresh = nil
    }

    func resume() {
        if loop == nil { connect() }
    }

    private func handle(_ event: NodEvent) {
        let (next, needsRefresh) = ChatReducer.apply(event: event, to: snapshot)
        snapshot = next
        guard needsRefresh else { return }
        pendingRefresh?.cancel()
        pendingRefresh = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            try? await refresh()
        }
    }

    private func refresh() async throws {
        guard let client else { return }
        let state = try await client.state()
        guard client === self.client else { return }  // signed out or switched server meanwhile
        snapshot = ChatReducer.apply(state: state, to: snapshot)
        hasEarlier = state.hasEarlierMessages
        await syncPending()
    }

    // MARK: Actions

    func send(text: String, attachments: [PendingAttachment] = []) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let outbox, !text.isEmpty || !attachments.isEmpty else { return }
        let message = OutgoingMessage(threadId: snapshot.threadId, text: text)
        Task {
            do {
                try await outbox.enqueue(message, attachments: attachments)
            } catch {
                snapshot.pending.append(PendingSend(
                    clientMessageId: message.clientMessageId, text: text,
                    status: .failed("Nicht gespeichert: \(error.localizedDescription)")))
                return
            }
            await syncPending()
            await flushOutbox()
        }
    }

    func answer(_ message: Message, approved: Bool) async -> ApprovalResult {
        guard let approvals else { return .failed("Nicht verbunden") }
        let result = await approvals.answer(message: message, approved: approved, threadId: snapshot.threadId)
        try? await refresh()
        return result
    }

    func loadEarlier() {
        guard let client, let oldest = snapshot.messages.first else { return }
        let threadId = snapshot.threadId
        Task {
            guard let page = try? await client.messages(
                before: oldest.createdAt, beforeId: oldest.id, threadId: threadId),
                client === self.client, snapshot.threadId == threadId
            else { return }
            snapshot = ChatReducer.appendEarlier(page.messages, to: snapshot)
            hasEarlier = page.hasMore
        }
    }

    func stop() {
        guard let client else { return }
        Task { try? await client.stop() }
    }

    private func flushOutbox() async {
        guard let outbox else { return }
        await outbox.flush()
        await syncPending()
    }

    private func syncPending() async {
        guard let outbox else { return }
        let sends = await outbox.pendingSends
        let delivered = Set(snapshot.messages.map(\.id))
        snapshot.pending = sends.filter { !delivered.contains($0.clientMessageId.uuidString.lowercased()) }
    }

    // MARK: Errors

    static func describe(_ error: Error) -> String {
        switch error {
        case NodError.hostRejected: return "Host passt nicht zu NOD_PUBLIC_URL"
        case NodError.unauthorized: return "Token falsch"
        case NodError.unreachable, is URLError: return "Server nicht erreichbar – ist Tailscale an?"
        case NodError.insecureURL: return "Adresse ungültig – bitte https://… verwenden"
        case NodError.http(let status, let reason): return "Fehler \(status): \(reason)"
        case NodError.conflict(_, let reason): return reason
        case NodError.decoding: return "Antwort des Servers nicht lesbar"
        case is KeychainError: return "Token konnte nicht gespeichert werden"
        default: return error.localizedDescription
        }
    }
}
