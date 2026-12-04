import Foundation
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import NodKit

final class ScriptedTransport: HTTPTransport, @unchecked Sendable {
    enum Reply { case ok(String), status(Int, String), fail }
    var replies: [Reply] = []
    var requests: [URLRequest] = []
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let r = replies.isEmpty ? Reply.ok("{}") : replies.removeFirst()
        func resp(_ s: Int) -> HTTPURLResponse { HTTPURLResponse(url: request.url!, statusCode: s, httpVersion: nil, headerFields: nil)! }
        switch r {
        case .ok(let b): return (Data(b.utf8), resp(200))
        case .status(let s, let b): return (Data(b.utf8), resp(s))
        case .fail: throw URLError(.notConnectedToInternet)
        }
    }
    func bodies() -> [[String: Any]] {
        requests.compactMap { $0.httpBody }.compactMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    }
}

let okSubmit = #"{"threadId":"a","turnId":"b","messageId":"c"}"#

final class OutboxTests: XCTestCase {
    var dir: URL!
    var file: URL { dir.appendingPathComponent("outbox.json") }
    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func make(_ t: ScriptedTransport) -> Outbox {
        Outbox(fileURL: file, client: NodClient(
            config: ServerConfig(baseURL: URL(string: "https://nod.example")!, token: "tok"), transport: t))
    }
    func msg(_ text: String = "hi") -> OutgoingMessage { OutgoingMessage(threadId: "th", text: text) }

    func testEnqueuePersistsAndSurvivesReload() async throws {
        let t = ScriptedTransport()
        let m = msg()
        try await make(t).enqueue(m, attachments: [])
        let items = await make(t).items
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].message, m)
        XCTAssertEqual(items[0].status, .waiting)
    }

    func testFlushKeepsSameClientMessageId() async throws {
        let t = ScriptedTransport()
        t.replies = [.fail, .ok(okSubmit)]
        let o = make(t); let m = msg()
        try await o.enqueue(m, attachments: [])
        await o.flush()
        await o.flush()
        let ids = t.bodies().map { $0["clientMessageId"] as? String }
        XCTAssertEqual(ids, [m.clientMessageId.uuidString.lowercased(), m.clientMessageId.uuidString.lowercased()])
        let left = await o.items
        XCTAssertTrue(left.isEmpty)
    }

    func testNetworkErrorStopsFlushAndKeepsWaiting() async throws {
        let t = ScriptedTransport(); t.replies = [.fail]
        let o = make(t)
        try await o.enqueue(msg("a"), attachments: [])
        try await o.enqueue(msg("b"), attachments: [])
        await o.flush()
        XCTAssertEqual(t.requests.count, 1)
        let items = await o.items
        XCTAssertEqual(items.map(\.status), [.waiting, .waiting])
    }

    func testServerErrorStaysWaitingAndCountsAttempt() async throws {
        let t = ScriptedTransport(); t.replies = [.status(503, "{}")]
        let o = make(t)
        try await o.enqueue(msg("a"), attachments: [])
        try await o.enqueue(msg("b"), attachments: [])
        await o.flush()
        XCTAssertEqual(t.requests.count, 1)
        let items = await o.items
        XCTAssertEqual(items.map(\.status), [.waiting, .waiting])
        XCTAssertEqual(items[0].attempts, 1)
    }

    func test400MarksFailedWithReason() async throws {
        let t = ScriptedTransport()
        t.replies = [.status(400, #"{"error":"bad text"}"#), .ok(okSubmit)]
        let o = make(t)
        try await o.enqueue(msg("a"), attachments: [])
        try await o.enqueue(msg("b"), attachments: [])
        await o.flush()
        let items = await o.items
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].status, .failed("bad text"))
        let ps = await o.pendingSends
        XCTAssertEqual(ps.map(\.status), [.failed("bad text")])
        await o.flush()
        XCTAssertEqual(t.requests.count, 2)
    }

    func testMessageIdInUseCountsAsSent() async throws {
        let t = ScriptedTransport()
        t.replies = [.status(409, #"{"error":"dup","code":"messageIdInUse"}"#)]
        let o = make(t)
        try await o.enqueue(msg(), attachments: [])
        await o.flush()
        let items = await o.items
        XCTAssertTrue(items.isEmpty)
    }

    func testCorruptFileStartsEmpty() async throws {
        try Data("not json".utf8).write(to: file)
        let o = make(ScriptedTransport())
        let items = await o.items
        XCTAssertTrue(items.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("outbox.json.corrupt").path))
        try await o.enqueue(msg(), attachments: [])
        let n = await make(ScriptedTransport()).items.count
        XCTAssertEqual(n, 1)
    }

    func testMissingAttachmentFileFails() async throws {
        let o = make(ScriptedTransport())
        try await o.enqueue(msg(), attachments: [PendingAttachment(fileName: "a.txt", mimeType: "text/plain", localPath: dir.appendingPathComponent("nope").path, uploadedId: nil)])
        await o.flush()
        let items = await o.items
        XCTAssertEqual(items.first?.status, .failed("Anhang fehlt"))
    }

    func testUploadedIdPersistsAcrossRetry() async throws {
        let local = dir.appendingPathComponent("a.txt")
        try Data("hi".utf8).write(to: local)
        let t = ScriptedTransport()
        t.replies = [.ok(#"{"id":"art1","name":"a.txt","mimeType":"text/plain","url":"/api/artifacts/art1"}"#), .fail, .ok(okSubmit)]
        let o = make(t)
        try await o.enqueue(msg(), attachments: [PendingAttachment(fileName: "a.txt", mimeType: "text/plain", localPath: local.path, uploadedId: nil)])
        await o.flush()
        let mid = await make(ScriptedTransport()).items
        XCTAssertEqual(mid.first?.attachments.first?.uploadedId, "art1")
        await o.flush()
        XCTAssertEqual(t.requests.count, 3)
        XCTAssertEqual(t.requests.filter { $0.url?.path.hasSuffix("uploads") == true }.count, 1)
        XCTAssertEqual(t.bodies().last?["attachmentIds"] as? [String], ["art1"])
        let left = await o.items
        XCTAssertTrue(left.isEmpty)
    }
}
