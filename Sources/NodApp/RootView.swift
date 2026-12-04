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
            ChatView()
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
