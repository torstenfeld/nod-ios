import LocalAuthentication
import NodKit
import SwiftUI

/// Face ID / passcode before the vault page loads.
struct VaultGate: View {
    @State private var unlocked = false
    @State private var error: String?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        content
            .overlay {
                if scenePhase != .active {
                    ZStack {
                        Color(.systemBackground)
                        Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(.secondary)
                    }
                    .ignoresSafeArea()
                }
            }
            .onChange(of: scenePhase) { if $0 == .background { unlocked = false } }
    }

    @ViewBuilder private var content: some View {
        if unlocked {
            NodWebScreen(path: "/vault", title: "Vault")
        } else {
            VStack(spacing: 16) {
                Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(.secondary)
                Text(error ?? "Vault ist gesperrt").font(.body).foregroundStyle(.secondary)
                Button("Entsperren") { Task { await unlock() } }.buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Vault")
            .navigationBarTitleDisplayMode(.inline)
            .task { await unlock() }
        }
    }

    private func unlock() async {
        do {
            unlocked = try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Vault öffnen")
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct MehrView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmSignOut = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { NodWebScreen(path: "/channels", title: "Channels") } label: { Label("Channels", systemImage: "paperplane") }
                    NavigationLink { NodWebScreen(path: "/usage", title: "Usage") } label: { Label("Usage", systemImage: "gauge") }
                    NavigationLink { VaultGate() } label: {
                        HStack {
                            Label("Vault", systemImage: "lock.shield")
                            Spacer()
                            Image(systemName: "lock").font(.footnote).foregroundStyle(.secondary).accessibilityLabel("Face ID nötig")
                        }
                    }
                    NavigationLink { NodWebScreen(path: "/memory", title: "Memory") } label: { Label("Memory", systemImage: "brain") }
                    NavigationLink { NodWebScreen(path: "/privacy", title: "Privacy") } label: { Label("Privacy", systemImage: "hand.raised") }
                }
                Section("Einstellungen") {
                    LabeledContent("Server", value: model.config?.baseURL.absoluteString ?? "–")
                    NavigationLink("Token") { SettingsView() }
                    NavigationLink("Sprache") { SpeechSettingsView() }
                    NavigationLink("Datenschutz") { PrivacySettingsView() }
                    Button("Abmelden", role: .destructive) { confirmSignOut = true }
                }
                Section("Info") {
                    LabeledContent("App-Version", value: Self.appVersion)
                    // /api/configuration exposes no version field (see fixture), so the server version is unknown.
                    LabeledContent("Server-Version", value: "unbekannt")
                    LabeledContent("Getestet mit", value: NodKit.pinnedServerVersion)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Mehr")
            .confirmationDialog("Abmelden?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Abmelden", role: .destructive) { Task { await model.signOut() } }
            } message: {
                Text("Server und Token werden von diesem iPhone gelöscht.")
            }
        }
    }

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}
