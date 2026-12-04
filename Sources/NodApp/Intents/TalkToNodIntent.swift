import AppIntents
import SwiftUI

/// Opens the voice sheet; set by the intent (even on a cold start) and by the composer's mic button.
@MainActor
final class VoiceLaunch: ObservableObject {
    static let shared = VoiceLaunch()
    @Published var open = false
}

struct TalkToNodIntent: AppIntent {
    static let title: LocalizedStringResource = "Mit Nod sprechen"
    static let description = IntentDescription("Öffnet Nod iOS direkt im Sprachmodus.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        VoiceLaunch.shared.open = true
        return .result()
    }
}

struct NodShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TalkToNodIntent(),
            phrases: ["Frag \(.applicationName)", "Mit \(.applicationName) sprechen"],
            shortTitle: "Mit Nod sprechen",
            systemImageName: "mic.fill")
    }
}
