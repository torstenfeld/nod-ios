import SwiftUI
import UIKit

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    var onDone: (() -> Void)?
    var notice: String?
    @State private var url: String
    @State private var token = ""
    @State private var busy = false
    @State private var error: String?

    init(url: String = AppModel.defaultURL, notice: String? = nil, onDone: (() -> Void)? = nil) {
        _url = State(initialValue: url)
        self.notice = notice
        self.onDone = onDone
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    if let icon = UIImage(named: "AppIcon") {
                        Image(uiImage: icon)
                            .resizable()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .accessibilityHidden(true)
                    }
                    Text("Mit deinem Nod verbinden").font(.largeTitle.bold())
                    Text("Gib die Adresse deines Servers und dein Token ein. Das Token bleibt im Schlüsselbund dieses iPhones.")
                        .foregroundStyle(.secondary)
                    if let notice {
                        Label(notice, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section("Server") {
                TextField("https://…", text: $url)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section("Token") {
                HStack {
                    SecureField("Token", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Einfügen") { token = UIPasteboard.general.string ?? token }
                        .buttonStyle(.borderless)
                        .frame(minHeight: 44)
                }
            }
            Section {
                Button(action: connect) {
                    Group {
                        if busy { ProgressView() } else { Text("Verbinden") }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
        }
    }

    private func connect() {
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await model.signIn(url: url, token: token)
                onDone?()
            } catch {
                self.error = AppModel.describe(error)
            }
        }
    }
}
