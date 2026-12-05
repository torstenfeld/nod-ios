import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import NodKit

private final class FakeTransport: HTTPTransport, @unchecked Sendable {
    var status = 200
    var body = Data("{}".utf8)
    var last: URLRequest?
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        last = request
        let r = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (body, r)
    }
}

final class NodClientTests: XCTestCase {
    private func make(_ t: FakeTransport) -> NodClient {
        NodClient(config: ServerConfig(baseURL: URL(string: "https://nod.example")!, token: "tok"), transport: t)
    }

    func testSHA1Vector() {
        let hex = SHA1.hash(Array("abc".utf8)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(hex, "a9993e364706816aba3e25717850c26c9cd0d89d")
    }

    func testSetsBearerAndNoOrigin() async throws {
        let t = FakeTransport()
        _ = try await make(t).health()
        XCTAssertEqual(t.last?.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
        XCTAssertNil(t.last?.value(forHTTPHeaderField: "Origin"))
    }

    func testDecodes401AsUnauthorized() async {
        let t = FakeTransport(); t.status = 401
        do { _ = try await make(t).health(); XCTFail() }
        catch { XCTAssertEqual(error as? NodError, .unauthorized) }
    }

    func testKeepsServerReason() async {
        let t = FakeTransport(); t.status = 400
        t.body = Data(#"{"error":"Enter your server authentication token."}"#.utf8)
        do { _ = try await make(t).stop(); XCTFail() }
        catch { XCTAssertEqual(error as? NodError, .http(status: 400, reason: "Enter your server authentication token.")) }
        t.status = 409; t.body = Data(#"{"error":"gone","code":"approval_unavailable"}"#.utf8)
        do { _ = try await make(t).stop(); XCTFail() }
        catch { XCTAssertEqual(error as? NodError, .conflict(code: "approval_unavailable", reason: "gone")) }
    }

    func testApprovalBodyHasTextAndReply() async throws {
        let t = FakeTransport()
        t.body = Data(#"{"threadId":"a","turnId":"b","messageId":"c"}"#.utf8)
        _ = try await make(t).answerApproval(messageId: "m1", approvalId: "ap1", approved: true, threadId: "th")
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(t.last?.httpBody)) as? [String: Any])
        XCTAssertEqual(obj["text"] as? String, "Freigegeben")
        XCTAssertEqual(obj["replyToMessageId"] as? String, "m1")
        XCTAssertEqual((obj["approvalAnswer"] as? [String: Any])?["approved"] as? Bool, true)
        XCTAssertNil(obj["attachmentIds"])
    }

    func testSendWithoutThreadOmitsThreadId() async throws {
        let t = FakeTransport()
        t.body = Data(#"{"threadId":"a","turnId":"b","messageId":"c"}"#.utf8)
        _ = try await make(t).send(OutgoingMessage(threadId: "", text: "hi", attachmentIds: ["u1"]))
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(t.last?.httpBody)) as? [String: Any])
        XCTAssertNil(obj["threadId"])
        XCTAssertEqual(obj["attachmentIds"] as? [String], ["u1"])
    }

    func testApprovalIdIsDeterministicPerDecision() {
        let a = ApprovalID.clientMessageId(approvalId: "x", approved: true)
        XCTAssertEqual(a, ApprovalID.clientMessageId(approvalId: "x", approved: true))
        XCTAssertNotEqual(a, ApprovalID.clientMessageId(approvalId: "x", approved: false))
        XCTAssertEqual(a.uuidString.dropFirst(14).first, "5")
    }

    func testUploadIsMultipartWithFileField() async throws {
        let t = FakeTransport()
        t.body = Data(#"{"id":"1","name":"a.txt","mimeType":"text/plain","url":"/api/artifacts/1"}"#.utf8)
        let art = try await make(t).upload(fileName: "a.txt", mimeType: "text/plain", data: Data("hi".utf8))
        XCTAssertEqual(art.id, "1")
        XCTAssertTrue(t.last?.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
        let body = String(decoding: try XCTUnwrap(t.last?.httpBody), as: UTF8.self)
        XCTAssertTrue(body.contains("name=\"file\"; filename=\"a.txt\""))
    }

    private func url(_ s: String) -> URL { URL(string: s)! }

    func testRejectsPlainHttp() {
        XCTAssertThrowsError(try ServerConfig.validated(baseURL: url("http://nod.example"), token: "t")) {
            guard case NodError.insecureURL = $0 else { return XCTFail() }
        }
    }

    func testAllowsHttpLoopback() throws {
        for h in ["http://localhost:3000", "http://127.0.0.1:3000", "http://[::1]:3000"] {
            _ = try ServerConfig.validated(baseURL: url(h), token: "t")
        }
    }

    func testRejectsCredentialsInURL() {
        for u in ["https://u:p@nod.example", "https://nod.example?x=1", "https://nod.example#f"] {
            XCTAssertThrowsError(try ServerConfig.validated(baseURL: url(u), token: "t"), u)
        }
    }

    func testHttpsAccepted() throws {
        _ = try ServerConfig.validated(baseURL: url("https://nod.example/base"), token: "t")
    }

    func testClientRefusesInsecureConfig() async {
        let t = FakeTransport()
        let c = NodClient(config: ServerConfig(baseURL: url("http://nod.example"), token: "t"), transport: t)
        do { _ = try await c.health(); XCTFail() } catch { XCTAssertNil(t.last) }
    }

    func testAccessRequestRejectsInsecureConfig() {
        let c = NodClient(config: ServerConfig(baseURL: URL(string: "http://nod.example")!, token: "tok"), transport: FakeTransport())
        XCTAssertThrowsError(try c.accessRequest())
    }

    func testDecodes403HostAsHostRejected() async {
        let t = FakeTransport(); t.status = 403; t.body = Data(#"{"error":"This host is not permitted."}"#.utf8)
        do { _ = try await make(t).health(); XCTFail() }
        catch { XCTAssertEqual(error as? NodError, .hostRejected) }
    }

    func testArtifactDataSendsBearer() async throws {
        let t = FakeTransport(); t.body = Data([1, 2, 3])
        let data = try await make(t).artifactData(id: "a1")
        XCTAssertEqual(data, Data([1, 2, 3]))
        XCTAssertEqual(t.last?.url?.path, "/api/artifacts/a1")
        XCTAssertEqual(t.last?.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
    }

    func testQuestionAnswerBodyCarriesChoicesAndReply() async throws {
        let t = FakeTransport()
        t.body = Data(#"{"threadId":"a","turnId":"b","messageId":"c"}"#.utf8)
        _ = try await make(t).answerQuestion(messageId: "m1", choiceIds: ["o1"], text: "Ja", threadId: "th")
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(t.last?.httpBody)) as? [String: Any])
        XCTAssertEqual(obj["text"] as? String, "Ja")
        XCTAssertEqual(obj["replyToMessageId"] as? String, "m1")
        XCTAssertEqual((obj["questionAnswer"] as? [String: Any])?["choiceIds"] as? [String], ["o1"])
        XCTAssertNil(obj["approvalAnswer"])
    }

    func testQuestionAnswerRetryKeepsClientMessageId() async throws {
        let t = FakeTransport()
        t.body = Data(#"{"threadId":"a","turnId":"b","messageId":"c"}"#.utf8)
        let c = make(t)
        func id() throws -> String? {
            let obj = try JSONSerialization.jsonObject(with: XCTUnwrap(t.last?.httpBody)) as? [String: Any]
            return obj?["clientMessageId"] as? String
        }
        _ = try await c.answerQuestion(messageId: "m1", choiceIds: ["o1"], text: "Ja", threadId: "th")
        let first = try id()
        _ = try await c.answerQuestion(messageId: "m1", choiceIds: ["o1"], text: "Ja", threadId: "th")
        XCTAssertEqual(try id(), first)
        XCTAssertEqual(first, ApprovalID.clientMessageId(questionId: "m1", choiceIds: ["o1"]).uuidString.lowercased())
        _ = try await c.answerQuestion(messageId: "m1", choiceIds: ["o2"], text: "Nein", threadId: "th")
        XCTAssertNotEqual(try id(), first)
        // Never the id of an approval with the same id string.
        XCTAssertNotEqual(ApprovalID.clientMessageId(questionId: "x", choiceIds: ["true"]),
                          ApprovalID.clientMessageId(approvalId: "x", approved: true))
    }
}
