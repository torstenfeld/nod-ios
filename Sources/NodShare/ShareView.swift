import SwiftUI
import UIKit

struct ShareView: View {
    @ObservedObject var model: ShareModel

    var body: some View {
        NavigationStack {
            Form {
                Section { preview }
                Section {
                    TextField("Kommentar (optional)", text: $model.comment, axis: .vertical)
                        .lineLimit(1...6)
                        .disabled(model.phase == .sending)
                }
                if model.needsSetup { setup }
                Section {
                    Button(action: model.send) {
                        Group {
                            if model.phase == .sending {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text("Wird gesendet …")
                                }
                            } else if case .failed = model.phase {
                                Text("Erneut versuchen")
                            } else {
                                Text("Senden")
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canSend)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    if case .failed(let reason) = model.phase {
                        Label("Nicht gesendet: \(reason)", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets())
                    }
                }
            }
            .navigationTitle("An Nod senden")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", action: model.cancel)
                }
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if model.phase == .loading {
            ProgressView().frame(maxWidth: .infinity, minHeight: 44)
        }
        if let problem = model.problem {
            Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
        }
        if let url = model.url {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(url.host ?? url.absoluteString).font(.headline)
                    if let title = model.title {
                        Text(title).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            } icon: {
                Image(systemName: "link")
            }
        }
        if let text = model.text {
            Text(text).font(.body).lineLimit(4)
        }
        let images = model.files.filter { !$0.isPDF }
        if !images.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(images) { file in
                        if let data = file.thumbnail, let image = UIImage(data: data) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        } else {
                            Image(systemName: "photo").frame(width: 64, height: 64)
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(images.count == 1 ? "1 Bild" : "\(images.count) Bilder")
        }
        ForEach(model.files.filter(\.isPDF)) { file in
            Label(file.name, systemImage: "doc.richtext")
        }
    }

    @ViewBuilder private var setup: some View {
        Section {
            TextField("https://…", text: $model.serverURL)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            HStack {
                SecureField("Token", text: $model.token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Einfügen") { model.token = UIPasteboard.general.string ?? model.token }
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
            }
        } header: {
            Text("Server und Token")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let notice = model.notice {
                    Label(notice, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
                Text("Einmalig nötig: Das Teilen-Menü kann das Token der App nicht lesen. Es bleibt im Schlüsselbund dieses iPhones.")
            }
        }
    }
}
