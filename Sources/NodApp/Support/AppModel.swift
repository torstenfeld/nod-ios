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
    /// Set when the server rejects the token: the UI shows the onboarding form with this notice.
    @Published private(set) var reauthNotice: String?
    /// Keychain not readable yet (before first unlock): retried in `resume()`.
    @Published private(set) var keychainLocked = false

    private var client: NodClient?
    private var outbox: Outbox?
    private var approvals: ApprovalSender?
    private var loop: Task<Void, Never>?
    private var pendingRefresh: Task<Void, Never>?

    private static var outboxURL: URL { AppGroup.directory.appendingPathComponent("outbox.json") }

    init() {
        loadConfig()
    }

    private func loadConfig() {
        switch Keychain.load() {
        case .found(let saved): keychainLocked = false; use(saved)
        case .locked: keychainLocked = true
        case .notFound: keychainLocked = false
        }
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
        if let old = self.config, old.baseURL != config.baseURL { await wipeOutbox() }
        use(config)
        reauthNotice = nil
        snapshot = ChatReducer.apply(state: state, to: .empty())
        hasEarlier = state.hasEarlierMessages
        connect()
    }

    func signOut() async {
        pause()
        Keychain.delete()
        await wipeOutbox()
        config = nil
        client = nil
        outbox = nil
        approvals = nil
        reauthNotice = nil
        snapshot = .empty()
        hasEarlier = false
        connection = .connecting
    }

    /// Unsent messages and their staged attachments must not reach another server or outlive a sign-out.
    private func wipeOutbox() async {
        let staged = await outbox?.items.flatMap { $0.attachments.map(\.localPath) } ?? []
        outbox = nil
        let fm = FileManager.default
        for path in staged { try? fm.removeItem(atPath: path) }
        try? fm.removeItem(at: Self.outboxURL)
        try? fm.removeItem(at: Self.outboxURL.appendingPathExtension("corrupt"))
    }

    private func use(_ config: ServerConfig) {
        let client = NodClient(config: config)
        self.config = config
        self.client = client
        outbox = Outbox(fileURL: Self.outboxURL, client: client)
        approvals = ApprovalSender(client: client)
    }

    // MARK: Connection loop

    private struct StreamEnded: Error {}

    /// (Re)starts the loop: full state, flush outbox, SSE; on error offline + backoff + reconnect.
    /// Live (and backoff reset) only once the stream delivers its first event (the server sends `refresh` on connect).
    func connect() {
        guard let config, reauthNotice == nil else { return }
        loop?.cancel()
        connection = .connecting
        loop = Task {
            var attempt = 0
            while !Task.isCancelled {
                var opened = false
                do {
                    try await refresh()
                    try Task.checkCancellation()
                    await flushOutbox()
                    for try await event in URLSessionEventSource(config: config).events() {
                        if !opened {
                            opened = true
                            attempt = 0
                            connection = .live
                        }
                        handle(event)
                    }
                    throw StreamEnded()
                } catch NodError.unauthorized {
                    guard !Task.isCancelled else { return }
                    reauthNotice = "Token ungültig – bitte neu eingeben."
                    connection = .offline(Self.describe(NodError.unauthorized))
                    loop = nil
                    return
                } catch {
                    if Task.isCancelled { return }
                    // An open stream that drops is a disconnect, not an unreachable server.
                    connection = .offline(Self.describe(opened ? StreamEnded() : error))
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
        if keychainLocked { loadConfig() }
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
        guard let outbox, !snapshot.threadId.isEmpty, !text.isEmpty || !attachments.isEmpty else { return }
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

    private static let unreachable = "Server nicht erreichbar – ist Tailscale an?"
    private static let networkCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .cannotConnectToHost, .timedOut, .cannotFindHost, .networkConnectionLost,
    ]

    static func describe(_ error: Error) -> String {
        switch error {
        case NodError.hostRejected: return "Host passt nicht zu NOD_PUBLIC_URL"
        case NodError.unauthorized: return "Token falsch"
        case let e as URLError where Self.networkCodes.contains(e.code): return unreachable
        case let e as URLError: return e.localizedDescription
        // shortcut: NodClient wraps every transport error into .unreachable(text) and drops the URLError code,
        // so TLS and similar failures get the Tailscale hint plus their text; upgrade when NodKit keeps the code.
        case NodError.unreachable(let reason): return "\(unreachable)\n\(reason)"
        case NodError.insecureURL: return "Adresse ungültig – bitte https://… verwenden"
        case NodError.http(let status, let reason): return "Fehler \(status): \(reason)"
        case NodError.conflict(_, let reason): return reason
        case NodError.decoding: return "Antwort des Servers nicht lesbar"
        case let e as KeychainError: return "Token konnte nicht gespeichert werden (OSStatus \(e.status))"
        case is StreamEnded: return "Verbindung getrennt"
        default: return error.localizedDescription
        }
    }
}
