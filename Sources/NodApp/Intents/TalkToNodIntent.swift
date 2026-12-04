import AppIntents
import SwiftUI

/// Opens the voice sheet; set by the intent (even on a cold start), the composer's mic button and `nodios://voice`.
@MainActor
final class VoiceLaunch: ObservableObject {
    static let shared = VoiceLaunch()
    @Published var open = false
    /// Listen right away. False for links unless "Per Link sofort zuhören" is on: any app or website can open a link.
    private(set) var autostart = true

    func show(autostart: Bool) {
        guard !open else { return }
        self.autostart = autostart
        open = true
    }
}

struct TalkToNodIntent: AppIntent {
    static let title: LocalizedStringResource = "Mit Nod sprechen"
    static let description = IntentDescription("Öffnet Nod iOS direkt im Sprachmodus.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        VoiceLaunch.shared.show(autostart: true)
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
