import NodKit
import SwiftUI

/// One server message: optional timestamp, the bubble, then approval card, rich card and answer choices.
/// Gets values and closures only (no environment object), so a streaming delta does not re-render old rows.
struct MessageRow: View {
    let message: Message
    let timestamp: String?
    let spacedFromPrevious: Bool
    let bubbleWidth: CGFloat
    let serverURL: URL?
    let answerApproval: (Bool) async -> ApprovalResult
    let choose: ([String]) async -> String?
    let loadArtifact: (String) async throws -> Data

    private var isUser: Bool { message.role == .user }

    private var shownText: String {
        let text = (isUser ? message.displayText : nil) ?? message.text
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (message.audioCaption ?? "") : text
    }

    var body: some View {
        VStack(alignment: isUser ? .trailing : .leading, spacing: 6) {
            if let timestamp {
                Text(timestamp)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            if !shownText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !message.attachments.isEmpty {
                Bubble(isUser: isUser, maxWidth: bubbleWidth) {
                    VStack(alignment: .leading, spacing: 6) {
                        if !shownText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            MarkdownText(shownText)
                        }
                        ForEach(message.attachments, id: \.id) { artifact in
                            AttachmentView(artifact: artifact, loadArtifact: loadArtifact)
                        }
                    }
                }
            }
            if let approval = message.approval {
                ApprovalCard(approval: approval, answer: answerApproval)
            }
            if let presentation = message.presentation {
                PresentationCard(presentation: presentation, serverURL: serverURL, loadArtifact: loadArtifact)
            }
            if let choices = message.answerChoices {
                AnswerChoicesView(
                    choices: choices,
                    live: message.answerChoicesPending == true || message.interaction?.status == .open,
                    selected: message.interaction?.selectedOptionIds ?? [],
                    choose: choose)
            }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
        .padding(.top, spacedFromPrevious ? 8 : 0)
    }
}

struct Bubble<Content: View>: View {
    let isUser: Bool
    let maxWidth: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(isUser ? Color.white : Color.primary)
            .tint(isUser ? .white : .accentColor)
            .background(
                isUser ? Color.accentColor : Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 18))
            .frame(maxWidth: maxWidth, alignment: isUser ? .trailing : .leading)
            .textSelection(.enabled)
    }
}

/// Images inline (loaded with the token), other files as a chip.
private struct AttachmentView: View {
    let artifact: Artifact
    let loadArtifact: (String) async throws -> Data

    var body: some View {
        if artifact.mimeType.hasPrefix("image/") {
            ArtifactImage(artifactId: artifact.id, alt: artifact.name, loadArtifact: loadArtifact)
                .frame(maxHeight: 240)
        } else {
            Label(artifact.mimeType.hasPrefix("audio/") ? "Sprachnachricht" : artifact.name,
                  systemImage: artifact.mimeType.hasPrefix("audio/") ? "waveform" : "paperclip")
                .font(.subheadline)
                .lineLimit(1)
        }
    }
}

/// Outbox entry: a user bubble with its send status. A failed entry offers retry and discard.
struct PendingBubble: View {
    let pending: PendingSend
    let bubbleWidth: CGFloat
    let retry: () -> Void
    let discard: () -> Void
    @State private var showActions = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            if case .failed = pending.status {
                Button { showActions = true } label: {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.red)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Nicht gesendet – Optionen")
            }
            Bubble(isUser: true, maxWidth: bubbleWidth) {
                VStack(alignment: .trailing, spacing: 4) {
                    MarkdownText(pending.text.isEmpty ? "Anhang" : pending.text)
                    statusIcon
                }
            }
            .opacity(pending.status == .waiting ? 0.75 : 1)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .confirmationDialog(reason, isPresented: $showActions, titleVisibility: .visible) {
            Button("Erneut senden", action: retry)
            Button("Verwerfen", role: .destructive, action: discard)
        }
    }

    private var reason: String {
        if case .failed(let r) = pending.status { return "Nicht gesendet: \(r)" }
        return ""
    }

    @ViewBuilder private var statusIcon: some View {
        switch pending.status {
        case .waiting:
            Image(systemName: "clock").font(.caption).accessibilityLabel("Wartet auf Verbindung")
        case .sending:
            Image(systemName: "arrow.up").font(.caption).accessibilityLabel("Wird gesendet")
        case .failed:
            Text(reason).font(.caption)
        }
    }
}

/// The streaming answer: grows with each delta, with a blinking bar at the end (static with Reduce Motion).
struct StreamingBubble: View {
    let text: String
    let bubbleWidth: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let visible = reduceMotion || Int(context.date.timeIntervalSinceReferenceDate * 2) % 2 == 0
            Bubble(isUser: false, maxWidth: bubbleWidth) {
                MarkdownText(text, suffix: Text("▍").foregroundColor(visible ? .accentColor : .clear))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
