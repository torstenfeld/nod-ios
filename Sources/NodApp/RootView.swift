import NodKit
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if model.keychainLocked {
                PlaceholderText("Entsperre dein iPhone, damit Nod iOS dein Token lesen kann.")
            } else if model.config == nil || model.reauthNotice != nil {
                OnboardingView(url: model.config?.baseURL.absoluteString ?? AppModel.defaultURL,
                               notice: model.reauthNotice)
            } else {
                tabs
            }
        }
        .task { model.resume() }
        .onChange(of: scenePhase) { phase in
            // Only .background pauses: Face ID and Control Center make the scene .inactive.
            if phase == .background { model.pause() }
            if phase == .active { model.resume() }
        }
    }

    private var tabs: some View {
        TabView {
            ChatPlaceholderView()
                .tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right") }
                .badge(model.snapshot.pendingApprovals.count)
            NavigationStack { PlaceholderText("Geplant folgt.").navigationTitle("Geplant") }
                .tabItem { Label("Geplant", systemImage: "calendar.badge.clock") }
            NavigationStack { PlaceholderText("Apps folgt.").navigationTitle("Apps") }
                .tabItem { Label("Apps", systemImage: "square.grid.2x2") }
            MehrView()
                .tabItem { Label("Mehr", systemImage: "ellipsis.circle") }
        }
    }
}

/// shortcut: minimal live chat to prove the shell works; Task 9 replaces it.
struct ChatPlaceholderView: View {
    @EnvironmentObject private var model: AppModel
    @State private var draft = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if case .offline(let reason) = model.connection {
                    Label {
                        VStack(alignment: .leading) {
                            Text("Offline – Nachrichten werden später gesendet")
                            Text(reason)
                        }
                    } icon: {
                        Image(systemName: "wifi.slash")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
                }
                List {
                    if model.hasEarlier {
                        Button("Ältere laden") { model.loadEarlier() }
                    }
                    ForEach(model.snapshot.messages) { m in
                        Text(m.displayText ?? m.text)
                            .foregroundStyle(m.role == .user ? Color.accentColor : .primary)
                    }
                    ForEach(model.snapshot.streaming.sorted(by: { $0.key < $1.key }), id: \.key) { _, s in
                        Text(s.text).foregroundStyle(.secondary)
                    }
                    ForEach(model.snapshot.pending, id: \.clientMessageId) { p in
                        Label(p.text, systemImage: Self.symbol(p.status))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                HStack {
                    TextField("Nachricht", text: $draft, axis: .vertical)
                        .lineLimit(1...5)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        model.send(text: draft)
                        draft = ""
                    } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.title2)
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("Senden")
                    // No thread yet (first state not loaded): the server would reject the message.
                    .disabled(model.snapshot.threadId.isEmpty
                        || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal)
                .padding(.vertical, 6)
                .background(.bar)
            }
            .navigationTitle("Chat")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private static func symbol(_ s: PendingStatus) -> String {
        switch s {
        case .waiting: "clock"
        case .sending: "arrow.up"
        case .failed: "exclamationmark.circle"
        }
    }
}

struct PlaceholderText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.body)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
    }
}
