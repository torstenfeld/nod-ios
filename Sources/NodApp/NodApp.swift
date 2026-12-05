import NodKit
import SwiftUI

@main
struct NodApp: App {
    @StateObject private var model = AppModel()

    init() {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        let release = "de.torstenfeld.nodios@\(short)+\(build)"
        CrashReporter.start(config: TelemetryConfig(info: info), release: release)
    }

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model)
        }
    }
}
