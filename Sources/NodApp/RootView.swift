import NodKit
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var voice = VoiceLaunch.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = "chat"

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
        .sheet(isPresented: Binding(
            get: {
                !model.keychainLocked && model.config != nil && model.reauthNotice == nil && !voice.open
                    && model.analyticsConsent == .unknown && model.analytics.needsConsent
            },
            set: { _ in })) { AnalyticsConsentView() }
        // nodios://voice: Shortcuts "Open URL" for the Action Button (xtool builds carry no App Intents metadata).
        .onOpenURL { url in
            // nodios://chat and nodios://geplant: home-screen widget.
            if url.scheme == "nodios" {
                model.analytics.track(.deeplinkOpened(target: .init(rawValue: url.host ?? "") ?? .other))
            }
            if url.scheme == "nodios", let host = url.host, ["chat", "geplant"].contains(host) { tab = host }
            guard url.scheme == "nodios", url.host == "voice", model.config != nil else { return }
            voice.show(autostart: UserDefaults.standard.bool(forKey: "voice.autostartFromLink"))
        }
        .onChange(of: tab) { tab in
            if let t = AnalyticsEvent.Tab(rawValue: tab) { model.analytics.track(.tabViewed(t)) }
        }
        .onChange(of: scenePhase) { phase in
            // Only .background pauses: Face ID and Control Center make the scene .inactive.
            // Voice mode keeps the connection so replies arrive with a locked screen.
            if phase == .background && !model.voiceActive { model.pause() }
            if phase == .active { model.resume() }
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            ChatView()
                .tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right") }
                .badge(model.snapshot.pendingApprovals.count)
                .tag("chat")
            GeplantView()
                .tabItem { Label("Geplant", systemImage: "calendar.badge.clock") }
                .tag("geplant")
            NavigationStack { NodWebScreen(path: "/apps", title: "Apps") }
                .tabItem { Label("Apps", systemImage: "square.grid.2x2") }
                .tag("apps")
            MehrView()
                .tabItem { Label("Mehr", systemImage: "ellipsis.circle") }
                .tag("mehr")
        }
        .sheet(isPresented: $voice.open) { VoiceView(model: model, autostart: voice.autostart) }
        // Replaced by onboarding / re-auth: the sheet goes with it (VoiceView.onDisappear ends the controller)
        // and must not come back on its own after the next sign-in.
        .onDisappear { voice.open = false }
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
