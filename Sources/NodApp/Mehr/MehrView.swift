import NodKit
import SwiftUI

struct MehrView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmSignOut = false

    var body: some View {
        NavigationStack {
            List {
                Section("Einstellungen") {
                    LabeledContent("Server", value: model.config?.baseURL.absoluteString ?? "–")
                    NavigationLink("Token") { SettingsView() }
                    Button("Abmelden", role: .destructive) { confirmSignOut = true }
                }
                Section("Info") {
                    LabeledContent("App-Version", value: Self.appVersion)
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
