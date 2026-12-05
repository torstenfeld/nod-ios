import NodKit
import SwiftUI

/// Full-screen voice mode: recognized text, the big mic button, a plain state word and "Beenden".
struct VoiceView: View {
    @StateObject private var voice: VoiceController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: AppModel, autostart: Bool) {
        _voice = StateObject(wrappedValue: VoiceController(model: model, autostart: autostart))
    }

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            Text(voice.heard)
                .font(.title3)
                .multilineTextAlignment(.center)
                .lineLimit(4)
                .truncationMode(.head)
                .frame(maxWidth: .infinity, minHeight: 100, alignment: .bottom)
            micButton
            VStack(spacing: 8) {
                Text(stateWord)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if let notice = voice.notice {
                    Text(notice)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                    if voice.noticeNeedsSettings {
                        Button("Einstellungen öffnen") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        .font(.footnote)
                        .frame(minHeight: 44)
                    }
                }
            }
            Spacer()
            Button { dismiss() } label: {
                Text("Beenden").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .task { if voice.autostart { await voice.begin() } }
        .onDisappear { voice.end() }
    }

    private var micButton: some View {
        Button(action: voice.toggle) {
            ZStack {
                Circle()
                    .stroke(Color.accentColor.opacity(0.35), lineWidth: 6)
                    .frame(width: 120, height: 120)
                    .scaleEffect(ringScale)
                    .opacity(listening ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: ringScale)
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 120, height: 120)
                icon
                    .font(.largeTitle)
                    .foregroundStyle(.white)
            }
            .frame(width: 170, height: 170)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(voice.state == .idle ? "Sprachmodus fortsetzen" : "Sprachmodus pausieren")
        .accessibilityValue(stateWord)
    }

    @ViewBuilder private var icon: some View {
        switch voice.state {
        case .idle: Image(systemName: "mic.slash.fill")
        case .listening, .hearing: Image(systemName: "mic.fill")
        case .sending, .waiting: ProgressView().tint(.white).controlSize(.large)
        case .speaking: Image(systemName: "speaker.wave.2.fill")
        case .failed: Image(systemName: "exclamationmark.triangle.fill")
        }
    }

    private var listening: Bool {
        switch voice.state {
        case .listening, .hearing: return true
        default: return false
        }
    }

    /// Calm ring while listening; it follows the level while speech is heard (static with Reduce Motion).
    private var ringScale: CGFloat {
        guard case .hearing = voice.state, !reduceMotion else { return 1.1 }
        return 1.08 + CGFloat(voice.level) * 0.3
    }

    private var stateWord: String {
        switch voice.state {
        case .idle:
            if voice.running { return "Pausiert" }
            if voice.notice != nil { return "Nicht bereit" }
            return voice.autostart ? "Starte …" : "Tippe zum Zuhören"
        case .listening, .hearing: return "Ich höre zu"
        case .sending: return "Sende …"
        case .waiting: return "Nod denkt nach …"
        case .speaking: return "Nod spricht"
        case .failed(let reason):
            return VoiceController.plainNotes.contains(reason) ? reason : "Nicht gesendet: \(reason)"
        }
    }
}
