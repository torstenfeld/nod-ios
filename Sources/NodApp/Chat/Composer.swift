import NodKit
import PhotosUI
import _PhotosUI_SwiftUI
import SwiftUI
import UniformTypeIdentifiers

/// Input bar like Messages: attachment button, a capsule text field (up to 5 lines) and one context button:
/// mic when empty, send when there is something to send, stop while Nod works and the field is empty.
struct Composer: View {
    let canSend: Bool
    let working: Bool
    let send: (String, [PendingAttachment]) -> Void
    let stop: () -> Void
    let voice: () -> Void

    @State private var draft = ""
    @State private var attachments: [PendingAttachment] = []
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var attachError: String?
    @FocusState private var focused: Bool

    private var hasContent: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty
    }

    var body: some View {
        VStack(spacing: 6) {
            if !attachments.isEmpty || attachError != nil {
                AttachmentChips(attachments: attachments, error: attachError, remove: remove)
            }
            HStack(alignment: .bottom, spacing: 6) {
                Menu {
                    Button { showPhotos = true } label: { Label("Foto", systemImage: "photo") }
                    Button { showFiles = true } label: { Label("Datei", systemImage: "doc") }
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.title2)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Anhang hinzufügen")
                .disabled(!canSend)

                TextField("Nachricht", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($focused)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 12)
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(.separator)))
                    .padding(.vertical, 4)

                trailingButton
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.bar)
        .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { stageFile(url) }
        }
        .onChange(of: photoItem) { item in
            guard let item else { return }
            photoItem = nil
            Task { await stagePhoto(item) }
        }
    }

    @ViewBuilder private var trailingButton: some View {
        if hasContent {
            Button(action: submit) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title)
                    .frame(width: 44, height: 44)
            }
            .disabled(!canSend)
            .accessibilityLabel("Senden")
        } else if working {
            Button(action: stop) {
                Image(systemName: "stop.circle.fill")
                    .font(.title)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Nod stoppen")
        } else {
            Button(action: voice) {
                Image(systemName: "mic.fill")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Sprachmodus starten")
        }
    }

    private func submit() {
        guard canSend, hasContent else { return }
        send(draft, attachments)
        draft = ""
        attachments = []
        attachError = nil
    }

    private func remove(_ a: PendingAttachment) {
        attachments.removeAll { $0.localPath == a.localPath }
        try? FileManager.default.removeItem(atPath: a.localPath)
    }

    private func stagePhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            attachError = "Foto konnte nicht geladen werden"
            return
        }
        // HEIC is not universally readable on the server side; JPEG is.
        let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.85) ?? data
        stage(jpeg, name: "Foto-\(Self.stamp()).jpg", mimeType: "image/jpeg")
    }

    private func stageFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            attachError = "Datei konnte nicht gelesen werden"
            return
        }
        let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        stage(data, name: url.lastPathComponent, mimeType: type)
    }

    private func stage(_ data: Data, name: String, mimeType: String) {
        let dir = AppModel.stagingDirectory
        let file = dir.appendingPathComponent("\(UUID().uuidString)-\(name)")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            attachments.append(PendingAttachment(fileName: name, mimeType: mimeType, localPath: file.path))
            attachError = nil
        } catch {
            attachError = "Anhang konnte nicht gespeichert werden"
        }
    }

    private static func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }
}

private struct AttachmentChips: View {
    let attachments: [PendingAttachment]
    let error: String?
    let remove: (PendingAttachment) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(attachments, id: \.localPath) { a in
                        HStack(spacing: 2) {
                            Label(a.fileName, systemImage: a.mimeType.hasPrefix("image/") ? "photo" : "doc")
                                .font(.footnote)
                                .lineLimit(1)
                            Button { remove(a) } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityLabel("Anhang \(a.fileName) entfernen")
                        }
                        .padding(.leading, 10)
                        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }
}
