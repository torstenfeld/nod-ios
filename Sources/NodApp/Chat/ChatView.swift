import NodKit
import SwiftUI

struct ChatView: View {
    @EnvironmentObject private var model: AppModel
    @State private var anchorId: String?
    @State private var voiceSheet = false
    @State private var loadingEarlier = false
    @State private var earlierError: String?
    /// The bottom sentinel is on screen: only then does new content pull the list down.
    @State private var atBottom = true
    @State private var didInitialScroll = false
    /// Set when the user sends: their own outbox entry always scrolls into view when it appears.
    @State private var followOwn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let bottomID = "chat-bottom"

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ScrollViewReader { proxy in
                    ScrollView {
                        messages(bubbleWidth: geo.size.width * 0.8)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onAppear { proxy.scrollTo(bottomID, anchor: .bottom) }
                    .onChange(of: arrivalKey) { _ in
                        // The first load always lands at the newest message; later arrivals only if the reader is there.
                        if atBottom || !didInitialScroll || followOwn { scrollDown(proxy, animated: didInitialScroll) }
                        followOwn = false
                        if !model.snapshot.messages.isEmpty { didInitialScroll = true }
                    }
                    .onChange(of: growthKey) { _ in
                        if atBottom { scrollDown(proxy, animated: false) }
                    }
                    .onChange(of: model.snapshot.messages.first?.id) { _ in
                        guard let anchorId else { return }
                        proxy.scrollTo(anchorId, anchor: .top)
                        self.anchorId = nil
                    }
                }
            }
            .background(Color(.systemBackground))
            .safeAreaInset(edge: .top, spacing: 0) { OfflineBanner(connection: model.connection) }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Composer(
                    canSend: !model.snapshot.threadId.isEmpty,
                    working: model.snapshot.working,
                    send: { text, attachments in
                        model.send(text: text, attachments: attachments)
                        followOwn = true
                    },
                    stop: model.stop,
                    voice: { voiceSheet = true })
            }
            .navigationTitle("Chat")
            .navigationBarTitleDisplayMode(.inline)
            .environment(\.openURL, OpenURLAction { url in
                guard let safe = SafeLink.resolve(url, base: model.config?.baseURL) else { return .discarded }
                return .systemAction(safe)
            })
            .sheet(isPresented: $voiceSheet) { VoicePlaceholder() }
        }
    }

    private func messages(bubbleWidth: CGFloat) -> some View {
        let list = model.snapshot.messages
        let snapshot = model.snapshot
        return LazyVStack(spacing: 6) {
            if model.hasEarlier {
                Button(action: loadEarlier) {
                    if loadingEarlier { ProgressView() } else { Text("Ältere laden") }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .disabled(loadingEarlier)
                .padding(.vertical, 4)
                if let earlierError {
                    Label(earlierError, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { index, message in
                MessageRow(
                    message: message,
                    timestamp: ChatFormat.gapTimestamp(list, at: index),
                    spacedFromPrevious: index > 0 && list[index - 1].role != message.role,
                    bubbleWidth: bubbleWidth,
                    serverURL: model.config?.baseURL,
                    actions: actions)
                .equatable()
                .id(message.id)
            }
            ForEach(snapshot.pending, id: \.clientMessageId) { pending in
                PendingBubble(pending: pending, bubbleWidth: bubbleWidth,
                              retry: { model.retry(pending) }, discard: { model.discard(pending) })
            }
            if snapshot.working {
                WorkingLine(title: snapshot.activity.first.flatMap { $0.title ?? $0.step })
            }
            ForEach(snapshot.streaming.sorted(by: { $0.key < $1.key }).filter { !$0.value.text.isEmpty }, id: \.key) { _, stream in
                StreamingBubble(text: stream.text, bubbleWidth: bubbleWidth)
            }
            Color.clear.frame(height: 1).id(bottomID)
                .onAppear { atBottom = true }
                .onDisappear { atBottom = false }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var actions: ChatActions {
        let model = model
        return ChatActions(
            answer: { await model.answer($0, approved: $1) },
            choose: { await model.choose($0, optionIds: $1) },
            loadArtifact: { try await model.artifactData(id: $0) })
    }

    private func scrollDown(_ proxy: ScrollViewProxy, animated: Bool) {
        withAnimation(animated && !reduceMotion ? .easeOut(duration: 0.2) : nil) {
            proxy.scrollTo(bottomID, anchor: .bottom)
        }
    }

    /// A new message or outbox entry.
    private var arrivalKey: String {
        "\(model.snapshot.messages.last?.id ?? "")|\(model.snapshot.pending.count)"
    }

    /// Streaming growth and the working line: followed without animation (one per delta).
    private var growthKey: String {
        "\(model.snapshot.streaming.values.reduce(0) { $0 + $1.text.count })|\(model.snapshot.working)"
    }

    private func loadEarlier() {
        guard !loadingEarlier else { return }
        anchorId = model.snapshot.messages.first?.id
        loadingEarlier = true
        earlierError = nil
        Task {
            earlierError = await model.loadEarlier()
            if earlierError != nil { anchorId = nil }
            loadingEarlier = false
        }
    }
}

private struct OfflineBanner: View {
    let connection: ConnectionState

    var body: some View {
        if case .offline(let reason) = connection {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Offline – Nachrichten werden später gesendet")
                    Text(reason).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "wifi.slash")
            }
            .font(.footnote)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.vertical, 6)
            .background(.bar)
        }
    }
}

private struct WorkingLine: View {
    let title: String?

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(title.map { "Nod arbeitet … \($0)" } ?? "Nod arbeitet …")
                .lineLimit(1)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 4)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }
}

/// shortcut: Task 10 replaces this with the voice mode.
private struct VoicePlaceholder: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "mic.fill").font(.largeTitle).foregroundStyle(.tint)
            Text("Sprachmodus folgt").font(.title3)
            Button("Schließen") { dismiss() }.buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}
