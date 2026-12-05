import Foundation

public struct TelemetryConfig: Sendable, Equatable {
    public var openPanelURL: URL?
    public var clientID: String?
    public var clientSecret: String?
    public var sentryDSN: String?
    public var environment: String

    public init(info: [String: Any]?) {
        let d = info?["NodTelemetry"] as? [String: Any]
        func str(_ key: String) -> String? {
            guard let s = (d?[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
            return s
        }
        openPanelURL = str("OpenPanelURL").flatMap(Self.httpsURL)
        clientID = str("OpenPanelClientID")
        clientSecret = str("OpenPanelClientSecret")
        sentryDSN = str("SentryDSN")
        environment = str("Environment") ?? "dev"
    }

    public var analyticsConfigured: Bool { openPanelURL != nil && clientID != nil }

    private static func httpsURL(_ raw: String) -> URL? {
        let s = raw.contains("://") ? raw : "https://" + raw
        guard let u = URL(string: s), u.scheme?.lowercased() == "https", u.host?.isEmpty == false else { return nil }
        return u
    }
}
