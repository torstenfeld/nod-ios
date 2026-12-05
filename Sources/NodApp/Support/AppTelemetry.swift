import Foundation
import NodKit

enum AppTelemetry {
    static let config = TelemetryConfig(info: Bundle.main.infoDictionary)
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    static let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
    static var release: String { "de.torstenfeld.nodios@\(version)+\(build)" }
}
