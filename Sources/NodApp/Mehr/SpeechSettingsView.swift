import AVFoundation
import SwiftUI

/// Voice settings; the voice mode reads these UserDefaults keys: voice.identifier, voice.rate, voice.readAloud, voice.silence,
/// voice.autostartFromLink, voice.echoCancellation.
struct SpeechSettingsView: View {
    @AppStorage("voice.identifier") private var identifier = ""
    @AppStorage("voice.rate") private var rate = Double(AVSpeechUtteranceDefaultSpeechRate)
    @AppStorage("voice.readAloud") private var readAloud = true
    @AppStorage("voice.silence") private var silence = 1.2
    @AppStorage("voice.autostartFromLink") private var autostartFromLink = false
    @AppStorage("voice.echoCancellation") private var echoCancellation = true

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
            Section {
                Toggle("Echo-Unterdrückung", isOn: $echoCancellation)
            } footer: {
                Text("Ausschalten, wenn der Sprachmodus nichts versteht.")
            }
            Section {
                Toggle("Per Link sofort zuhören", isOn: $autostartFromLink)
            } footer: {
                Text("Nötig für den Kurzbefehl „URL öffnen: nodios://voice“ auf der Action-Taste. Ist es an, kann jede App und jede Website über diesen Link das Zuhören starten. Aus: Der Sprachmodus öffnet sich und wartet auf einen Tipp.")
            }
        }
        .navigationTitle("Sprache")
        .navigationBarTitleDisplayMode(.inline)
    }
}
