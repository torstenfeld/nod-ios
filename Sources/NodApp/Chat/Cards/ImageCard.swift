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

    @State private var image: UIImage?
    @State private var failed = false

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
                image = UIImage(data: try await loadArtifact(artifactId))
                failed = image == nil
            } catch {
                failed = true
            }
        }
    }
}
