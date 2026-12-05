import Foundation
import ImageIO
import NodKit
import UniformTypeIdentifiers
import UIKit

struct SharedFile: Sendable, Identifiable {
    let id = UUID()
    var name: String
    var mimeType: String
    var data: Data
    var thumbnail: Data?
    var isPDF: Bool { mimeType == "application/pdf" }
}

@MainActor
final class ShareModel: ObservableObject {
    enum Phase: Equatable { case loading, ready, sending, failed(String) }

    // Same default as AppModel.defaultURL in the app.
    static let defaultURL = ""
    static let maxPDFBytes = 20 * 1024 * 1024

    @Published private(set) var phase = Phase.loading
    @Published var comment = ""
    @Published private(set) var url: URL?
    @Published private(set) var title: String?
    @Published private(set) var text: String?
    @Published private(set) var files: [SharedFile] = []
    @Published private(set) var problem: String?
    @Published private(set) var needsSetup: Bool
    @Published private(set) var notice: String?
    @Published var serverURL = ShareModel.defaultURL
    @Published var token = ""

    private let finish: (Bool) -> Void
    private var task: Task<Void, Never>?
    private var uploadedIds: [String]?
    private var attempt: (text: String, id: UUID, tried: Bool)?
    private var skipped = false
    private var tokenRejected = false

    init(items: [NSExtensionItem], finish: @escaping (Bool) -> Void) {
        self.finish = finish
        needsSetup = ShareKeychain.load() == nil
        task = Task { await load(items) }
    }

    var messageText: String {
        var parts = [comment.trimmingCharacters(in: .whitespacesAndNewlines)]
        if let url, !(text ?? "").contains(url.absoluteString) { parts.append(url.absoluteString) }
        if let text { parts.append(text) }
        return parts.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    var canSend: Bool {
        guard phase != .loading, phase != .sending, problem == nil, !tokenRejected else { return false }
        guard !messageText.isEmpty || !files.isEmpty else { return false }
        return !needsSetup || !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func cancel() {
        task?.cancel()
        finish(false)
    }

    func send() {
        guard canSend else { return }
        phase = .sending
        let text = messageText
        if attempt?.text != text { attempt = (text, UUID(), false) }
        let clientMessageId = attempt!.id
        let isRetry = attempt!.tried
        attempt!.tried = true
        task = Task {
            let config: ServerConfig
            do { config = try currentConfig() } catch {
                phase = .failed(Self.describe(error))
                return
            }
            do {
                let client = NodClient(config: config)
                if uploadedIds == nil {
                    var ids: [String] = []
                    for file in files {
                        ids.append(try await client.upload(fileName: file.name, mimeType: file.mimeType, data: file.data).id)
                    }
                    uploadedIds = ids
                }
                _ = try await client.send(OutgoingMessage(
                    clientMessageId: clientMessageId, threadId: "", text: text, attachmentIds: uploadedIds ?? []))
                if needsSetup { try? ShareKeychain.save(config) }
                finish(true)
            } catch NodError.conflict(_, let reason) where isRetry && reason.contains("already in use") {
                // Same id, same text and attachments: the earlier attempt reached the server (thread.ts messageIdInUse).
                if needsSetup { try? ShareKeychain.save(config) }
                finish(true)
            } catch where Task.isCancelled {
            } catch where error is CancellationError || (error as? URLError)?.code == .cancelled {
                phase = .failed("Abgebrochen – bitte erneut versuchen")
            } catch NodError.unauthorized {
                // Uploads made with another token are not reused.
                uploadedIds = nil
                // The shared item is never deleted here: that would sign the app out behind the user's back.
                let current = needsSetup || !ShareKeychain.isShared ? nil : ShareKeychain.load()
                if current == config {
                    tokenRejected = true
                    phase = .failed("Token abgelehnt – bitte in der Nod-App neu anmelden.")
                } else if current != nil {
                    phase = .failed("Die Nod-App hat sich neu angemeldet – bitte erneut senden.")
                } else {
                    needsSetup = true
                    token = ""
                    notice = "Token ungültig – bitte neu eingeben."
                    phase = .failed(Self.describe(NodError.unauthorized))
                }
            } catch {
                phase = .failed(Self.describe(error))
            }
        }
    }

    private func currentConfig() throws -> ServerConfig {
        if !needsSetup, let saved = ShareKeychain.load() { return saved }
        let raw = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = URL(string: raw) else { throw NodError.insecureURL(raw) }
        return try ServerConfig.validated(baseURL: base, token: token.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: - Reading the shared items

    private func load(_ items: [NSExtensionItem]) async {
        title = items.lazy.compactMap { ($0.attributedTitle ?? $0.attributedContentText)?.string }
            .first { !$0.isEmpty }
        for provider in items.flatMap({ $0.attachments ?? [] }) {
            do { try await read(provider) }
            catch let e as ShareError { problem = e.message }
            catch { problem = "Inhalt konnte nicht gelesen werden: \(error.localizedDescription)" }
            if Task.isCancelled { return }
        }
        if problem == nil, url == nil, text == nil, files.isEmpty {
            problem = skipped ? "Nur PDF, Bilder, Links und Text werden unterstützt." : "Nichts zum Senden gefunden."
        }
        phase = .ready
    }

    private func read(_ p: NSItemProvider) async throws {
        if let type = p.registeredTypeIdentifiers.compactMap(UTType.init).first(where: { $0.conforms(to: .image) }) {
            let data = try await loadData(p, type)
            files.append(try await Self.prepareImage(data, type: type, index: files.count + 1))
        } else if p.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
            files.append(try await loadPDF(p))
        } else if p.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            let value: URL = try await loadObject(p)
            if value.isFileURL { skipped = true } else { url = value }
        } else if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            let value: String = try await loadObject(p)
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { text = [text, trimmed].compactMap { $0 }.joined(separator: "\n\n") }
        } else {
            skipped = true
        }
    }

    private func loadData(_ p: NSItemProvider, _ type: UTType) async throws -> Data {
        try await withCheckedThrowingContinuation { c in
            _ = p.loadDataRepresentation(forTypeIdentifier: type.identifier) { @Sendable data, error in
                if let data { c.resume(returning: data) } else { c.resume(throwing: error ?? CocoaError(.fileReadUnknown)) }
            }
        }
    }

    private func loadObject<T: _ObjectiveCBridgeable & Sendable>(_ p: NSItemProvider) async throws -> T
        where T._ObjectiveCType: NSItemProviderReading
    {
        try await withCheckedThrowingContinuation { c in
            _ = p.loadObject(ofClass: T.self) { @Sendable value, error in
                if let value { c.resume(returning: value) } else { c.resume(throwing: error ?? CocoaError(.fileReadUnknown)) }
            }
        }
    }

    /// The file URL is only valid inside the callback, so the bytes are read there.
    private func loadPDF(_ p: NSItemProvider) async throws -> SharedFile {
        let suggested = p.suggestedName
        let limit = Self.maxPDFBytes
        return try await withCheckedThrowingContinuation { c in
            _ = p.loadFileRepresentation(forTypeIdentifier: UTType.pdf.identifier) { @Sendable fileURL, error in
                guard let fileURL else { return c.resume(throwing: error ?? CocoaError(.fileReadUnknown)) }
                let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                guard size <= limit else {
                    return c.resume(throwing: ShareError("PDF ist zu groß (max. \(limit / 1024 / 1024) MB)."))
                }
                do {
                    let data = try Data(contentsOf: fileURL)
                    guard data.count <= limit else {
                        return c.resume(throwing: ShareError("PDF ist zu groß (max. \(limit / 1024 / 1024) MB)."))
                    }
                    var name = suggested ?? fileURL.deletingPathExtension().lastPathComponent
                    if !name.lowercased().hasSuffix(".pdf") { name += ".pdf" }
                    c.resume(returning: SharedFile(name: name, mimeType: "application/pdf", data: data))
                } catch { c.resume(throwing: error) }
            }
        }
    }

    /// JPEG/PNG up to 4 MB and 2048 px go as they are; everything else becomes JPEG 0.8, max 2048 px.
    nonisolated static func prepareImage(_ data: Data, type: UTType, index: Int) async throws -> SharedFile {
        let unreadable = ShareError("Bild konnte nicht gelesen werden.")
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int, let height = props[kCGImagePropertyPixelHeight] as? Int
        else { throw unreadable }
        // ImageIO decodes JPEG/HEIC subsampled; other formats (PNG, TIFF, GIF) are decoded in full before scaling.
        let subsampled = type.conforms(to: .jpeg) || type.conforms(to: .heic) || type.conforms(to: .heif)
        let bytesPerPixel = (props[kCGImagePropertyDepth] as? Int ?? 8) > 8 ? 8.0 : 4.0
        guard subsampled || Double(width) * Double(height) * bytesPerPixel <= Double(maxFullDecodeBytes) else {
            throw ShareError("Bild ist zu groß (\(width) × \(height) Pixel).")
        }
        let keep = data.count <= 4_000_000 && max(width, height) <= 2048
            && (type.conforms(to: .jpeg) || type.conforms(to: .png))
        let file: SharedFile
        if keep {
            let ext = type.conforms(to: .png) ? "png" : "jpg"
            file = SharedFile(name: "Bild-\(index).\(ext)", mimeType: type.preferredMIMEType ?? "image/\(ext)", data: data)
        } else {
            guard let out = jpeg(source, maxPixels: 2048, quality: 0.8) else { throw unreadable }
            file = SharedFile(name: "Bild-\(index).jpg", mimeType: "image/jpeg", data: out)
        }
        var result = file
        result.thumbnail = CGImageSourceCreateWithData(file.data as CFData, nil).flatMap { jpeg($0, maxPixels: 240, quality: 0.7) }
        return result
    }

    nonisolated static let maxFullDecodeBytes = 48 * 1024 * 1024

    nonisolated static func jpeg(_ source: CGImageSource, maxPixels: Int, quality: Double) -> Data? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: maxPixels] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case NodError.hostRejected: return "Host passt nicht zu NOD_PUBLIC_URL"
        case NodError.unauthorized: return "Token falsch"
        case NodError.unreachable(let reason): return "Server nicht erreichbar – ist Tailscale an?\n\(reason)"
        case NodError.insecureURL: return "Adresse ungültig – bitte https://… verwenden"
        case NodError.http(let status, let reason): return "Fehler \(status): \(reason)"
        case NodError.conflict(_, let reason): return reason
        case NodError.decoding: return "Antwort des Servers nicht lesbar"
        case let e as ShareError: return e.message
        default: return error.localizedDescription
        }
    }
}

struct ShareError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Uses only the keychain group shared with the app. Without it (e.g. xtool dev builds) the extension keeps
/// its own copy, entered once in the share sheet.
enum ShareKeychain {
    private static let store = KeychainStore(
        sharedGroup: KeychainGroup.resolve(Bundle.main.object(forInfoDictionaryKey: "NodKeychainGroup") as? String),
        bundleID: Bundle.main.bundleIdentifier)

    static var isShared: Bool { store.sharedGroup != nil }

    static func load() -> ServerConfig? {
        (try? store.loadForExtension()).flatMap { try? JSONDecoder().decode(ServerConfig.self, from: $0) }
    }

    static func save(_ config: ServerConfig) throws {
        try store.save(JSONEncoder().encode(config))
    }
}
