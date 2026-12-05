import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum AnalyticsConsent: String, Sendable { case unknown, granted, denied }

public protocol ConsentStore: AnyObject, Sendable {
    func string(forKey: String) -> String?
    func set(_ value: String?, forKey: String)
}

public final class UserDefaultsConsentStore: ConsentStore, @unchecked Sendable {
    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    public func string(forKey key: String) -> String? { defaults.string(forKey: key) }
    public func set(_ value: String?, forKey key: String) { defaults.set(value, forKey: key) }
}

public final class Analytics: @unchecked Sendable {
    private static let consentKey = "telemetry.consent"
    private static let installKey = "telemetry.installId"

    private let config: TelemetryConfig
    private let store: ConsentStore
    private let transport: HTTPTransport
    private let globals: [String: AnalyticsValue]
    private let lock = NSLock()

    var beforeSend: (@Sendable () async -> Void)?  // tests only

    public init(config: TelemetryConfig, store: ConsentStore, transport: HTTPTransport = URLSessionTransport(),
                globals: [String: AnalyticsValue]) {
        self.config = config
        self.store = store
        self.transport = transport
        self.globals = globals
    }

    public var consent: AnalyticsConsent {
        lock.lock(); defer { lock.unlock() }
        return store.string(forKey: Self.consentKey).flatMap(AnalyticsConsent.init(rawValue:)) ?? .unknown
    }

    public var needsConsent: Bool { config.analyticsConfigured && consent == .unknown }

    public func setConsent(_ granted: Bool) {
        lock.lock(); defer { lock.unlock() }
        store.set(granted ? "granted" : "denied", forKey: Self.consentKey)
        if granted {
            if store.string(forKey: Self.installKey) == nil { store.set(UUID().uuidString, forKey: Self.installKey) }
        } else {
            store.set(nil, forKey: Self.installKey)
        }
    }

    public var installID: String? {
        lock.lock(); defer { lock.unlock() }
        return store.string(forKey: Self.installKey)
    }

    private func snapshot() -> (granted: Bool, install: String?) {
        lock.lock(); defer { lock.unlock() }
        return (store.string(forKey: Self.consentKey) == "granted", store.string(forKey: Self.installKey))
    }

    @discardableResult
    public func track(_ event: AnalyticsEvent) -> Task<Void, Never>? {
        guard let base = config.openPanelURL, let cid = config.clientID,
              case let (granted, id) = snapshot(), granted, let profile = id else { return nil }
        var props = globals
        props.merge(event.properties) { _, new in new }
        var req = URLRequest(url: base.appendingPathComponent("track"))
        req.httpMethod = "POST"
        req.setValue(cid, forHTTPHeaderField: "openpanel-client-id")
        if let secret = config.clientSecret { req.setValue(secret, forHTTPHeaderField: "openpanel-client-secret") }
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        if case .string(let v)? = globals["app_version"], case .string(let os)? = globals["os_version"] {
            req.setValue("NodiOS/\(v) (iOS \(os))", forHTTPHeaderField: "user-agent")
        }
        struct Body: Encodable {
            struct Payload: Encodable { let name: String; let profileId: String; let properties: [String: AnalyticsValue] }
            let type = "track"
            let payload: Payload
        }
        req.httpBody = try? JSONEncoder().encode(Body(payload: .init(name: event.name, profileId: profile, properties: props)))
        let transport = transport
        let request = req
        let hook = beforeSend
        return Task { [self] in
            await hook?()
            let now = snapshot()
            guard now.granted, now.install == profile else { return }
            _ = try? await transport.send(request)
        }
    }
}
