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
    /// Returns an error text, nil on success.
    let stop: () async -> String?
    let voice: () -> Void

    @State private var draft = ""
    @State private var attachments: [PendingAttachment] = []
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotos = false
    @State private var showFiles = false
    /// Attachment or stop error, shown above the field.
    @State private var notice: String?
    @State private var stopping = false
    @FocusState private var focused: Bool

    private var hasContent: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty
    }

    var body: some View {
        VStack(spacing: 6) {
            if !attachments.isEmpty || notice != nil {
                AttachmentChips(attachments: attachments, error: notice, remove: remove)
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
        .onChange(of: working) { isWorking in
            if !isWorking { stopping = false }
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
            Button(action: stopNow) {
                Group {
                    if stopping {
                        ProgressView()
                    } else {
                        Image(systemName: "stop.circle.fill").font(.title)
                    }
                }
                .frame(width: 44, height: 44)
            }
            .disabled(stopping)
            .accessibilityLabel(stopping ? "Nod wird gestoppt" : "Nod stoppen")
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
        notice = nil
    }

    /// The spinner stays until Nod reports it stopped working; a failed request shows its reason.
    private func stopNow() {
        guard !stopping else { return }
        stopping = true
        notice = nil
        Task {
            if let error = await stop() {
                notice = "Stoppen fehlgeschlagen: \(error)"
                stopping = false
            }
        }
    }

    private func remove(_ a: PendingAttachment) {
        attachments.removeAll { $0.localPath == a.localPath }
        try? FileManager.default.removeItem(atPath: a.localPath)
    }

    private func stagePhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            notice = "Foto konnte nicht geladen werden"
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
            notice = "Datei konnte nicht gelesen werden"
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
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var staging = dir
            try? staging.setResourceValues(values)
            try data.write(to: file, options: .atomic)
            attachments.append(PendingAttachment(fileName: name, mimeType: mimeType, localPath: file.path))
            notice = nil
        } catch {
            notice = "Anhang konnte nicht gespeichert werden"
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
                        .background(Color(.secondarySystemBackground), in: Capsule())
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }
}
