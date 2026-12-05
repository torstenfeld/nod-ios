import Foundation
import NodKit
import SentrySwift

enum CrashReporter {
    private static let key = "telemetry.crashReports"
    private static let lock = NSLock()
    nonisolated(unsafe) private static var started: (config: TelemetryConfig, release: String)?

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
            if newValue { startIfPossible() } else if SentrySDK.isEnabled { DispatchQueue.global(qos: .utility).async { SentrySDK.close() } }
        }
    }

    static var configured: Bool { remembered?.config.sentryDSN != nil }

    private static var remembered: (config: TelemetryConfig, release: String)? {
        lock.lock(); defer { lock.unlock() }
        return started
    }

    static func start(config: TelemetryConfig, release: String) {
        lock.lock(); started = (config, release); lock.unlock()
        startIfPossible()
    }

    private static func startIfPossible() {
        guard enabled, !SentrySDK.isEnabled, let (config, release) = remembered, let dsn = config.sentryDSN else { return }
        SentrySDK.start { options in
            options.dsn = dsn
            options.releaseName = release
            options.environment = config.environment
            options.sendDefaultPii = false
            options.enableNetworkTracking = false
            options.enableNetworkBreadcrumbs = false
            options.enableCaptureFailedRequests = false
            options.enableSwizzling = false
            options.tracesSampleRate = 0
            options.enableAutoSessionTracking = false
            options.beforeSend = { event in
                guard CrashReporter.enabled else { return nil }
                event.request = nil
                event.user = nil
                return event
            }
        }
    }

    static func captureTest() {
        let stamp = ISO8601DateFormatter().string(from: Date())
        SentrySDK.capture(error: NSError(domain: "NodiOS.SentryTest", code: 1,
                                         userInfo: [NSLocalizedDescriptionKey: "Testfehler \(stamp)"]))
    }
}
