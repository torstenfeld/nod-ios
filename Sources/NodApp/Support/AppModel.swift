import Foundation
import NodKit
import SwiftUI
import UIKit
import WebKit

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
    /// Bumped after every successful full refresh; Geplant reloads on change.
    @Published private(set) var scheduledRevision = 0
    @Published private(set) var scheduled: ScheduledSnapshot?
    /// Voice mode runs: the connection stays up in the background so replies keep arriving.
    @Published var voiceActive = false

    let analytics: Analytics
    @Published private(set) var analyticsConsent: AnalyticsConsent

    private var client: NodClient?
    private var outbox: Outbox?
    private var approvals: ApprovalSender?
    private var loop: Task<Void, Never>?
    private var pendingRefresh: Task<Void, Never>?
    private var scheduledLoad: (id: UUID, task: Task<Void, Error>)?
    /// Sends the outbox could not store: shown as failed entries, keeping their attachments for "Erneut senden".
    private var unsaved: [(send: PendingSend, attachments: [PendingAttachment])] = []

    private static var outboxURL: URL { AppGroup.directory.appendingPathComponent("outbox.json") }

    init() {
        let telemetry = AppTelemetry.config
        analytics = Analytics(config: telemetry, store: UserDefaultsConsentStore(), globals: [
            "app_version": .string(AppTelemetry.version),
            "build": .string(AppTelemetry.build),
            "os_version": .string(UIDevice.current.systemVersion),
            "env": .string(telemetry.environment),
        ])
        analyticsConsent = analytics.consent
        loadConfig()
        analytics.track(.appOpened)
    }

    private func loadConfig() {
        switch Keychain.load() {
        case .found(let saved): keychainLocked = false; use(saved)
        case .locked: keychainLocked = true
        case .notFound: keychainLocked = false
        }
    }

    func setAnalyticsConsent(_ granted: Bool) {
        analytics.setConsent(granted)
        analyticsConsent = analytics.consent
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
        if let old = self.config, old.baseURL != config.baseURL { await wipeLocalData() }
        use(config)
        reauthNotice = nil
        snapshot = ChatReducer.apply(state: state, to: .empty())
        hasEarlier = state.hasEarlierMessages
        analytics.track(.onboardingCompleted)
        connect()
    }

    func signOut() async {
        pause()
        Keychain.delete()
        // Signed out before the (awaited) wipe, so nothing reconnects or loads with the old config meanwhile.
        resetScheduled()
        config = nil
        client = nil
        approvals = nil
        reauthNotice = nil
        snapshot = .empty()
        hasEarlier = false
        connection = .connecting
        await wipeLocalData()
    }

    /// Unsent messages, staged attachments, the web access cookie and cached images must not reach another
    /// server or outlive a sign-out. Awaited before the new config is used, so the new cookie is not removed.
    private func wipeLocalData() async {
        resetScheduled()
        unsaved = []
        outbox = nil
        let fm = FileManager.default
        try? fm.removeItem(at: Self.stagingDirectory)
        try? fm.removeItem(at: Self.outboxURL)
        try? fm.removeItem(at: Self.outboxURL.appendingPathExtension("corrupt"))
        ArtifactImage.cache.removeAllObjects()
        await WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    private func use(_ config: ServerConfig) {
        let client = NodClient(config: config)
        resetScheduled()
        self.config = config
        self.client = client
        outbox = Outbox(fileURL: Self.outboxURL, client: client) { [analytics] in
            analytics.track(.sendFailed(.init(error: $0)))
        }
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
                            prefetchScheduled()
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
        let state = try await CrashReporter.measure("chat.refresh", operation: "ui.load") { span in
            try await CrashReporter.child(span, "GET /api/state", operation: "http.client") { try await client.state() }
        }
        guard client === self.client else { return }  // signed out or switched server meanwhile
        snapshot = ChatReducer.apply(state: state, to: snapshot)
        // Earlier pages survive the refresh; then `hasEarlier` comes from the last loaded page, not the state.
        if snapshot.messages.first?.id == state.messages.first?.id { hasEarlier = state.hasEarlierMessages }
        await syncPending()
        scheduledRevision += 1
    }

    private func resetScheduled() {
        scheduledLoad?.task.cancel()
        scheduledLoad = nil
        scheduled = nil
    }

    /// All Geplant loads share one in-flight task; its result is published only while it is still the registered one.
    func refreshScheduled() async throws {
        if let running = scheduledLoad { return try await running.task.value }
        guard let client else { throw NodError.unauthorized }
        let id = UUID()
        let task = Task<Void, Error> { [weak self] in
            guard let self else { return }
            defer { if scheduledLoad?.id == id { scheduledLoad = nil } }
            let result = try await CrashReporter.measure("geplant.load", operation: "ui.load") { span in
                let box = CrashReporter.SpanBox(span: span)
                async let tasks = CrashReporter.child(box.span, "GET /api/tasks", operation: "http.client") { try await client.tasks() }
                async let schedules = CrashReporter.child(box.span, "GET /api/schedules", operation: "http.client") { try await client.schedules() }
                return try await (tasks, schedules)
            }
            if scheduledLoad?.id == id { scheduled = ScheduledSnapshot(tasks: result.0, schedules: result.1, loadedAt: Date()) }
        }
        scheduledLoad = (id, task)
        try await task.value
    }

    private func prefetchScheduled() {
        guard client != nil else { return }
        Task { try? await refreshScheduled() }
    }

    // MARK: Actions

    /// Returns the clientMessageId (the stored message's id, lowercased), nil when nothing was queued.
    @discardableResult
    func send(text: String, attachments: [PendingAttachment] = [], source: AnalyticsEvent.MessageSource = .text) -> UUID? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let outbox, !snapshot.threadId.isEmpty, !text.isEmpty || !attachments.isEmpty else { return nil }
        let message = OutgoingMessage(threadId: snapshot.threadId, text: text)
        Task {
            do {
                try await outbox.enqueue(message, attachments: attachments)
                analytics.track(.messageSent(source: source, attachments: attachments.count))
            } catch {
                let failed = PendingSend(clientMessageId: message.clientMessageId, text: text,
                                         status: .failed("Nicht gespeichert: \(error.localizedDescription)"))
                unsaved.append((failed, attachments))
                snapshot.pending.append(failed)
                return
            }
            await syncPending()
            await flushOutbox()
        }
        return message.clientMessageId
    }

    func answer(_ message: Message, approved: Bool) async -> ApprovalResult {
        guard let approvals else { return .failed("Nicht verbunden") }
        let result = await approvals.answer(message: message, approved: approved, threadId: snapshot.threadId)
        analytics.track(.approvalAnswered(approved: approved, ok: result == .sent))
        try? await refresh()
        return result
    }

    /// Answer choices: an open interaction is selected, otherwise the choice goes out as a reply (like the web UI).
    /// Returns an error text, nil on success.
    func choose(_ message: Message, optionIds: [String]) async -> String? {
        guard let client, let choices = message.answerChoices else { return "Nicht verbunden" }
        do {
            if let interaction = message.interaction, interaction.status == .open {
                try await client.selectInteraction(id: interaction.id, optionIds: optionIds)
            } else {
                _ = try await client.answerQuestion(
                    messageId: message.id, choiceIds: optionIds,
                    text: choices.answerText(optionIds: optionIds), threadId: snapshot.threadId)
            }
        } catch NodError.conflict(let code, let reason) {
            try? await refresh()
            return ["interaction_closed", "interaction_expired", "question_unavailable"]
                .contains(where: { (code + reason).contains($0) }) ? "Nicht mehr verfügbar" : reason
        } catch {
            return Self.describe(error)
        }
        try? await refresh()
        return nil
    }

    func retry(_ pending: PendingSend) {
        Task {
            guard let outbox, let item = await outbox.items.first(where: { $0.message.clientMessageId == pending.clientMessageId })
            else {
                // Never reached the outbox ("Nicht gespeichert"): enqueue it again, with its attachments.
                let attachments = unsaved.first { $0.send.clientMessageId == pending.clientMessageId }?.attachments ?? []
                unsaved.removeAll { $0.send.clientMessageId == pending.clientMessageId }
                snapshot.pending.removeAll { $0.clientMessageId == pending.clientMessageId }
                send(text: pending.text, attachments: attachments)
                return
            }
            try? await outbox.retry(id: item.id)
            await syncPending()
            await flushOutbox()
        }
    }

    func discard(_ pending: PendingSend) {
        Task {
            snapshot.pending.removeAll { $0.clientMessageId == pending.clientMessageId }
            for entry in unsaved where entry.send.clientMessageId == pending.clientMessageId {
                for a in entry.attachments { try? FileManager.default.removeItem(atPath: a.localPath) }
            }
            unsaved.removeAll { $0.send.clientMessageId == pending.clientMessageId }
            guard let outbox, let item = await outbox.items.first(where: { $0.message.clientMessageId == pending.clientMessageId })
            else { return }
            try? await outbox.discard(id: item.id)
            for a in item.attachments { try? FileManager.default.removeItem(atPath: a.localPath) }
            await syncPending()
        }
    }

    func artifactData(id: String) async throws -> Data {
        guard let client else { throw NodError.unauthorized }
        return try await client.artifactData(id: id)
    }

    /// Picked files are copied here before they go into the outbox (which reads them at flush time).
    static var stagingDirectory: URL { AppGroup.directory.appendingPathComponent("attachments", isDirectory: true) }

    /// Returns an error text, nil on success.
    func loadEarlier() async -> String? {
        guard let client, let oldest = snapshot.messages.first else { return nil }
        let threadId = snapshot.threadId
        do {
            let page = try await client.messages(before: oldest.createdAt, beforeId: oldest.id, threadId: threadId)
            guard client === self.client, snapshot.threadId == threadId else { return nil }
            snapshot = ChatReducer.appendEarlier(page.messages, to: snapshot)
            hasEarlier = page.hasMore
            return nil
        } catch {
            return Self.describe(error)
        }
    }

    /// Returns an error text, nil on success.
    func stop() async -> String? {
        guard let client else { return "Nicht verbunden" }
        do {
            try await client.stop()
            return nil
        } catch {
            return Self.describe(error)
        }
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
            + unsaved.map(\.send)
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

struct ScheduledSnapshot {
    let tasks: [NodTask]
    let schedules: [Schedule]
    let loadedAt: Date
}
