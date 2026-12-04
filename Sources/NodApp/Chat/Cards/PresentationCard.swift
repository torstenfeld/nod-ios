import NodKit
import SwiftUI

/// Rich card under an assistant message. Same shape as the approval card, without tint.
struct PresentationCard: View {
    let presentation: Presentation
    let serverURL: URL?
    let loadArtifact: (String) async throws -> Data

    var body: some View {
        switch presentation {
        case .draft(let d): DraftCard(draft: d, serverURL: serverURL)
        case .facts(let f): FactsCard(facts: f, serverURL: serverURL)
        case .items(let i): ItemsCard(items: i, serverURL: serverURL)
        case .schedule(let s): ScheduleListCard(schedule: s, serverURL: serverURL)
        case .scheduleRun(let r): ScheduleRunCardView(run: r, serverURL: serverURL)
        case .image(let i): ImageCardView(image: i, serverURL: serverURL, loadArtifact: loadArtifact)
        case .unsupported(_, let title): FallbackCard(title: title, serverURL: serverURL)
        case .unknown: FallbackCard(title: nil, serverURL: serverURL)
        }
    }
}

struct CardBox<Content: View>: View {
    let title: String
    let caption: String?
    var sources: [PresentationSource] = []
    var serverURL: URL?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if let caption, !caption.isEmpty {
                    Text(caption).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            content
            if !sources.isEmpty {
                FlowLayout(spacing: 10) {
                    ForEach(Array(sources.enumerated()), id: \.offset) { _, source in
                        if let url = SafeLink.resolve(source.url, base: serverURL) {
                            Link(destination: url) {
                                Label(source.label, systemImage: "link").lineLimit(1)
                            }
                            .font(.footnote)
                            .frame(minHeight: 32)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

/// A server status tag ("new", "waiting", "done", "failed") as a small capsule.
struct StatusTagView: View {
    let label: String
    let tone: String

    init(label: String, tone: String) { self.label = label; self.tone = tone }
    init(tag: StatusTag) { self.init(label: tag.label, tone: tag.tone) }

    var body: some View {
        Text(label)
            .font(.footnote.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }

    private var color: Color {
        switch tone {
        case "new": .accentColor
        case "waiting": .orange
        case "done": .green
        case "failed": .red
        default: .secondary
        }
    }
}

/// "Öffnen"-style link for a server or app URL; hidden when the URL is not safe.
struct CardLink: View {
    let label: String
    let url: String
    let serverURL: URL?

    var body: some View {
        if let target = SafeLink.resolve(url, base: serverURL) {
            Link(destination: target) {
                Label(label, systemImage: "arrow.up.right.square")
            }
            .font(.subheadline)
            .frame(minHeight: 44)
        }
    }
}
