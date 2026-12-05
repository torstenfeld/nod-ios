import NodKit
import SwiftUI

struct ImageCardView: View {
    let image: ImageCard
    let serverURL: URL?
    let loadArtifact: (String) async throws -> Data

    var body: some View {
        CardBox(title: image.title, caption: image.caption, sources: image.sources, serverURL: serverURL) {
            ArtifactImage(artifactId: image.artifactId, alt: image.alt, loadArtifact: loadArtifact)
        }
    }
}

/// Artifacts need the Bearer header, so `AsyncImage` cannot load them; this fetches the bytes through NodClient.
struct ArtifactImage: View {
    let artifactId: String
    let alt: String
    let loadArtifact: (String) async throws -> Data

    @State private var loaded: UIImage?
    @State private var failed = false

    /// Rows are rebuilt while scrolling (LazyVStack); without a cache every image would load again.
    /// Emptied on sign-out and server switch.
    static let cache = NSCache<NSString, UIImage>()

    private var image: UIImage? { loaded ?? Self.cache.object(forKey: artifactId as NSString) }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel(alt)
            } else if failed {
                Label("Bild nicht verfügbar", systemImage: "photo")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .accessibilityLabel("Bild wird geladen")
            }
        }
        .task(id: artifactId) {
            guard image == nil else { return }
            do {
                loaded = UIImage(data: try await loadArtifact(artifactId))
                if let loaded { Self.cache.setObject(loaded, forKey: artifactId as NSString) }
                failed = loaded == nil
            } catch {
                failed = true
            }
        }
    }
}
