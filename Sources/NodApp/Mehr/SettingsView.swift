import LocalAuthentication
import SwiftUI

/// Token screen: masked; "Anzeigen" and "Ändern" (the onboarding form) need Face ID / passcode first.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var revealed = false
    @State private var editing = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                if revealed, let token = model.config?.token {
                    Text(token)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                } else {
                    Text("••••••••••••").foregroundStyle(.secondary).accessibilityLabel("Token verborgen")
                }
            } footer: {
                if let error { Text(error).foregroundStyle(.red) }
            }
            Section {
                if revealed {
                    Button("Verbergen") { revealed = false }
                } else {
                    Button("Anzeigen") { unlock("Token anzeigen") { revealed = true } }
                }
                Button("Ändern") { unlock("Token ändern") { editing = true } }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Token")
        .onChange(of: scenePhase) { phase in
            if phase != .active { revealed = false }
        }
        .sheet(isPresented: $editing) {
            OnboardingView(url: model.config?.baseURL.absoluteString ?? AppModel.defaultURL) { editing = false }
        }
    }

    private func unlock(_ reason: String, then action: @escaping () -> Void) {
        error = nil
        Task {
            let context = LAContext()
            do {
                if try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) {
                    action()
                }
            } catch {
                self.error = "Nicht entsperrt: \(error.localizedDescription)"
            }
        }
    }
}
