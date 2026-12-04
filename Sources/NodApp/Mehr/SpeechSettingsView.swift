import AVFoundation
import SwiftUI

/// Voice settings; the voice mode reads these UserDefaults keys: voice.identifier, voice.rate, voice.readAloud, voice.silence.
struct SpeechSettingsView: View {
    @AppStorage("voice.identifier") private var identifier = ""
    @AppStorage("voice.rate") private var rate = Double(AVSpeechUtteranceDefaultSpeechRate)
    @AppStorage("voice.readAloud") private var readAloud = false
    @AppStorage("voice.silence") private var silence = 1.2

    private let voices = AVSpeechSynthesisVoice.speechVoices()
        .filter { $0.language.hasPrefix("de") }
        .sorted { $0.name < $1.name }

    var body: some View {
        Form {
            Section {
                Toggle("Antworten vorlesen", isOn: $readAloud)
            }
            Section("Stimme") {
                Picker("Stimme", selection: $identifier) {
                    Text("Standard").tag("")
                    ForEach(voices, id: \.identifier) { Text($0.name).tag($0.identifier) }
                }
                VStack(alignment: .leading) {
                    Text("Tempo")
                    Slider(value: $rate, in: Double(AVSpeechUtteranceMinimumSpeechRate)...Double(AVSpeechUtteranceMaximumSpeechRate))
                        .accessibilityLabel("Sprechtempo")
                }
            }
            Section {
                Stepper(value: $silence, in: 0.5...3, step: 0.1) {
                    Text("Pause bis zum Senden: \(silence, specifier: "%.1f") s")
                }
            } footer: {
                Text("So lange muss es still sein, bevor der Sprachmodus deine Nachricht abschickt.")
            }
        }
        .navigationTitle("Sprache")
        .navigationBarTitleDisplayMode(.inline)
    }
}
