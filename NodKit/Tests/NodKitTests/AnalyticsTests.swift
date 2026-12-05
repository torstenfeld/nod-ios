import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import NodKit

private final class MemStore: ConsentStore, @unchecked Sendable {
    var values: [String: String] = [:]
    func string(forKey key: String) -> String? { values[key] }
    func set(_ value: String?, forKey key: String) { values[key] = value }
}

private final class RecordingTransport: HTTPTransport, @unchecked Sendable {
    var requests: [URLRequest] = []
    var fail = false
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        if fail { throw URLError(.notConnectedToInternet) }
        return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

final class AnalyticsTests: XCTestCase {
    private let info: [String: Any] = ["NodTelemetry": [
        "OpenPanelURL": "op.example.org", "OpenPanelClientID": "cid", "OpenPanelClientSecret": "sec",
        "SentryDSN": "", "Environment": "testflight"]]

    private func make(info: [String: Any]?? = nil, store: MemStore = MemStore(), transport: RecordingTransport = RecordingTransport(),
                      globals: [String: AnalyticsValue] = ["app_version": .string("1.2"), "os_version": .string("18.1"), "env": .string("testflight")]) -> Analytics {
        Analytics(config: TelemetryConfig(info: info ?? self.info), store: store, transport: transport, globals: globals)
    }

    func testConfigParsesAndNormalizes() {
        let c = TelemetryConfig(info: info)
        XCTAssertEqual(c.openPanelURL, URL(string: "https://op.example.org"))
        XCTAssertEqual(c.clientID, "cid")
        XCTAssertEqual(c.clientSecret, "sec")
        XCTAssertNil(c.sentryDSN)
        XCTAssertEqual(c.environment, "testflight")
        XCTAssertTrue(c.analyticsConfigured)
    }

    func testConfigMissingOrInsecure() {
        let c = TelemetryConfig(info: nil)
        XCTAssertNil(c.openPanelURL); XCTAssertNil(c.clientID); XCTAssertNil(c.clientSecret); XCTAssertNil(c.sentryDSN)
        XCTAssertEqual(c.environment, "dev")
        XCTAssertFalse(c.analyticsConfigured)
        XCTAssertNil(TelemetryConfig(info: ["NodTelemetry": ["OpenPanelURL": "http://op.example.org"]]).openPanelURL)
    }

    func testNoConsentNoRequest() {
        let t = RecordingTransport()
        let a = make(transport: t)
        XCTAssertNil(a.track(.appOpened))
        XCTAssertEqual(t.requests.count, 0)
        XCTAssertTrue(a.needsConsent)
        XCTAssertEqual(a.consent, .unknown)
    }

    func testUnconfiguredNeverAsks() {
        let t = RecordingTransport(); let s = MemStore()
        let a = make(info: .some(nil), store: s, transport: t)
        XCTAssertFalse(a.needsConsent)
        a.setConsent(true)
        XCTAssertNil(a.track(.appOpened))
        XCTAssertEqual(t.requests.count, 0)
    }

    func testGrantedRequestShape() async throws {
        let t = RecordingTransport()
        let a = make(transport: t)
        a.setConsent(true)
        await a.track(.messageSent(source: .voice, attachments: 2))?.value
        XCTAssertEqual(t.requests.count, 1)
        let r = t.requests[0]
        XCTAssertEqual(r.httpMethod, "POST")
        XCTAssertEqual(r.url?.absoluteString, "https://op.example.org/track")
        XCTAssertEqual(r.value(forHTTPHeaderField: "openpanel-client-id"), "cid")
        XCTAssertEqual(r.value(forHTTPHeaderField: "openpanel-client-secret"), "sec")
        XCTAssertEqual(r.value(forHTTPHeaderField: "content-type"), "application/json")
        XCTAssertEqual(r.value(forHTTPHeaderField: "user-agent"), "NodiOS/1.2 (iOS 18.1)")
        XCTAssertNil(r.value(forHTTPHeaderField: "Authorization"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(r.httpBody)) as? [String: Any])
        XCTAssertEqual(json["type"] as? String, "track")
        let p = try XCTUnwrap(json["payload"] as? [String: Any])
        XCTAssertEqual(p["name"] as? String, "message_sent")
        XCTAssertEqual(p["profileId"] as? String, a.installID)
        let props = try XCTUnwrap(p["properties"] as? [String: Any])
        XCTAssertEqual(props["source"] as? String, "voice")
        XCTAssertEqual(props["attachments"] as? Int, 2)
        XCTAssertEqual(props["env"] as? String, "testflight")
        XCTAssertEqual(props["app_version"] as? String, "1.2")
    }

    func testWithdrawDeletesInstallID() {
        let s = MemStore()
        let a = make(store: s)
        a.setConsent(true)
        XCTAssertNotNil(a.installID)
        a.setConsent(false)
        XCTAssertNil(a.installID)
        XCTAssertNil(s.values["telemetry.installId"])
        XCTAssertEqual(a.consent, .denied)
        XCTAssertNil(a.track(.appOpened))
    }

    func testNothingStoredBeforeConsent() {
        let s = MemStore()
        let a = make(store: s)
        _ = a.track(.appOpened); _ = a.installID
        XCTAssertTrue(s.values.isEmpty)
    }

    func testEventNames() {
        XCTAssertEqual(AnalyticsEvent.appOpened.name, "app_opened")
        XCTAssertEqual(AnalyticsEvent.onboardingCompleted.name, "onboarding_completed")
        XCTAssertEqual(AnalyticsEvent.messageSent(source: .text, attachments: 0).name, "message_sent")
        XCTAssertEqual(AnalyticsEvent.approvalAnswered(approved: true, ok: true).name, "approval_answered")
        XCTAssertEqual(AnalyticsEvent.voiceSessionEnded(durationSeconds: 5, turns: 1).name, "voice_session_ended")
        XCTAssertEqual(AnalyticsEvent.deeplinkOpened(target: .voice).name, "deeplink_opened")
        XCTAssertEqual(AnalyticsEvent.tabViewed(.geplant).name, "tab_viewed")
        XCTAssertEqual(AnalyticsEvent.sendFailed(.offline).name, "send_failed")
        XCTAssertEqual(AnalyticsEvent.voiceSessionEnded(durationSeconds: 5, turns: 1).properties,
                       ["duration_s": .int(5), "turns": .int(1)])
        XCTAssertEqual(AnalyticsEvent.sendFailed(.offline).properties, ["reason": .string("offline")])
    }

    func testTransportErrorSwallowed() async {
        let t = RecordingTransport(); t.fail = true
        let a = make(transport: t)
        a.setConsent(true)
        await a.track(.appOpened)?.value
        XCTAssertEqual(t.requests.count, 1)
    }

    func testConsentWithdrawnBetweenBuildAndSendDropsEvent() async {
        let t = RecordingTransport()
        let a = make(store: MemStore(), transport: t)
        a.setConsent(true)
        a.beforeSend = { a.setConsent(false) }
        await a.track(.appOpened)?.value
        XCTAssertEqual(t.requests.count, 0)
    }

    func testSendFailureFromError() {
        typealias F = AnalyticsEvent.SendFailure
        XCTAssertEqual(F(error: NodError.unauthorized), .unauthorized)
        XCTAssertEqual(F(error: URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(F(error: URLError(.timedOut)), .offline)
        XCTAssertEqual(F(error: URLError(.cannotFindHost)), .offline)
        XCTAssertEqual(F(error: NodError.http(status: 503, reason: "x")), .server)
        XCTAssertEqual(F(error: NodError.http(status: 400, reason: "x")), .other)
        XCTAssertEqual(F(error: NodError.hostRejected), .other)
        XCTAssertEqual(F(error: URLError(.badURL)), .other)
    }
}
