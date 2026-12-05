import Foundation

public enum AnalyticsValue: Sendable, Equatable, Encodable {
    case string(String), int(Int), bool(Bool)

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        }
    }
}

public enum AnalyticsEvent: Sendable, Equatable {
    public enum MessageSource: String, Sendable { case text, voice }
    public enum DeeplinkTarget: String, Sendable { case voice, chat, geplant, other }
    public enum Tab: String, Sendable { case chat, geplant, apps, mehr }
    public enum SendFailure: String, Sendable { case offline, unauthorized, server, other }

    case appOpened
    case onboardingCompleted
    case messageSent(source: MessageSource, attachments: Int)
    case approvalAnswered(approved: Bool, ok: Bool)
    case voiceSessionEnded(durationSeconds: Int, turns: Int)
    case deeplinkOpened(target: DeeplinkTarget)
    case tabViewed(Tab)
    case sendFailed(SendFailure)

    public var name: String {
        switch self {
        case .appOpened: "app_opened"
        case .onboardingCompleted: "onboarding_completed"
        case .messageSent: "message_sent"
        case .approvalAnswered: "approval_answered"
        case .voiceSessionEnded: "voice_session_ended"
        case .deeplinkOpened: "deeplink_opened"
        case .tabViewed: "tab_viewed"
        case .sendFailed: "send_failed"
        }
    }

    public var properties: [String: AnalyticsValue] {
        switch self {
        case .appOpened, .onboardingCompleted: [:]
        case .messageSent(let s, let n): ["source": .string(s.rawValue), "attachments": .int(n)]
        case .approvalAnswered(let a, let ok): ["approved": .bool(a), "ok": .bool(ok)]
        case .voiceSessionEnded(let d, let t): ["duration_s": .int(d), "turns": .int(t)]
        case .deeplinkOpened(let t): ["target": .string(t.rawValue)]
        case .tabViewed(let t): ["tab": .string(t.rawValue)]
        case .sendFailed(let r): ["reason": .string(r.rawValue)]
        }
    }
}

public extension AnalyticsEvent.SendFailure {
    init(error: Error) {
        switch error {
        case NodError.unauthorized: self = .unauthorized
        case NodError.http(let status, _) where status >= 500: self = .server
        case let e as URLError where [.notConnectedToInternet, .networkConnectionLost, .timedOut,
                                      .cannotConnectToHost, .cannotFindHost].contains(e.code): self = .offline
        default: self = .other
        }
    }
}
