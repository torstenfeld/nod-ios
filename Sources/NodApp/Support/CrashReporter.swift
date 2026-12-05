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
            options.tracesSampleRate = 1.0
            options.enableFileIOTracing = false
            options.enableCoreDataTracing = false
            options.enableAutoPerformanceTracing = false
            options.enableAutoSessionTracking = false
            options.beforeSend = { event in
                guard CrashReporter.enabled else { return nil }
                event.request = nil
                event.user = nil
                return event
            }
        }
    }

    struct SpanBox: @unchecked Sendable { let span: Span? }

    static func begin(_ name: String, operation: String) -> Span? {
        guard enabled, SentrySDK.isEnabled else { return nil }
        return SentrySDK.startTransaction(name: name, operation: operation)
    }

    // No beforeSendTransaction under NoUIFramework: an unfinished transaction is never sent, so opt-out means not finishing.
    static func finish(_ span: Span?, _ status: SentrySpanStatus) {
        if enabled { span?.finish(status: status) }
    }

    nonisolated(nonsending) static func measure<T>(_ name: String, operation: String, _ body: (Span?) async throws -> T) async rethrows -> T {
        let span = begin(name, operation: operation)
        do {
            let result = try await body(span)
            finish(span, .ok)
            return result
        } catch {
            finish(span, .internalError)
            throw error
        }
    }

    nonisolated(nonsending) static func child<T>(_ span: Span?, _ description: String, operation: String, _ body: () async throws -> T) async rethrows -> T {
        guard let child = span?.startChild(operation: operation, description: description) else { return try await body() }
        do {
            let result = try await body()
            child.finish(status: .ok)
            return result
        } catch {
            child.finish(status: .internalError)
            throw error
        }
    }

    static func captureTest() {
        let stamp = ISO8601DateFormatter().string(from: Date())
        SentrySDK.capture(error: NSError(domain: "NodiOS.SentryTest", code: 1,
                                         userInfo: [NSLocalizedDescriptionKey: "Testfehler \(stamp)"]))
    }
}
