import SwiftUI

@main
struct NodApp: App {
    @StateObject private var model = AppModel()

    init() {
        CrashReporter.start(config: AppTelemetry.config, release: AppTelemetry.release)
    }

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model)
        }
    }
}
