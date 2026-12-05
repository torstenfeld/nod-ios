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
    var delay: UInt64 = 0
    /// Runs once, inside the next request (to hold it open).
    var gate: (@Sendable () async -> Void)?
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        if let g = gate { gate = nil; await g() }
        if delay > 0 { try await Task.sleep(nanoseconds: delay) }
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
        t.replies = [.status(409, #"{"error":"This message ID is already in use. Send this as a new message."}"#)]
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
        XCTAssertTrue(FileManager.default.fileExists(atPath: local.path))
        await o.flush()
        XCTAssertFalse(FileManager.default.fileExists(atPath: local.path), "sent: staged file deleted")
        XCTAssertEqual(t.requests.count, 3)
        XCTAssertEqual(t.requests.filter { $0.url?.path.hasSuffix("uploads") == true }.count, 1)
        XCTAssertEqual(t.bodies().last?["attachmentIds"] as? [String], ["art1"])
        let left = await o.items
        XCTAssertTrue(left.isEmpty)
    }

    func testConcurrentFlushSendsOnce() async throws {
        let local = dir.appendingPathComponent("a.txt")
        try Data("hi".utf8).write(to: local)
        let t = ScriptedTransport(); t.delay = 100_000_000
        t.replies = [.ok(#"{"id":"art1","name":"a.txt","mimeType":"text/plain","url":"/api/artifacts/art1"}"#), .ok(okSubmit)]
        let o = make(t)
        try await o.enqueue(msg(), attachments: [PendingAttachment(fileName: "a.txt", mimeType: "text/plain", localPath: local.path)])
        async let a: Void = o.flush()
        async let b: Void = o.flush()
        _ = await (a, b)
        XCTAssertEqual(t.requests.count, 2)
        XCTAssertEqual(t.requests.filter { $0.url?.path.hasSuffix("uploads") == true }.count, 1)
    }

    func testUnreadableFileIsNotOverwritten() async throws {
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        let o = make(ScriptedTransport())
        do { try await o.enqueue(msg(), attachments: []); XCTFail("should throw") } catch {}
        var isDir: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path, isDirectory: &isDir))
        XCTAssertTrue(isDir.boolValue)
    }

    func testRetryMovesFailedToWaiting() async throws {
        let t = ScriptedTransport(); t.replies = [.status(400, #"{"error":"bad"}"#)]
        let o = make(t)
        try await o.enqueue(msg(), attachments: [])
        await o.flush()
        let first = await o.items.first; let id = try XCTUnwrap(first?.id)
        try await o.retry(id: id)
        let s = await o.items.first?.status
        XCTAssertEqual(s, .waiting)
    }

    func testDiscardRemovesItem() async throws {
        let o = make(ScriptedTransport())
        try await o.enqueue(msg(), attachments: [])
        let first = await o.items.first; let id = try XCTUnwrap(first?.id)
        try await o.discard(id: id)
        let items = await o.items
        XCTAssertTrue(items.isEmpty)
        let reloaded = await make(ScriptedTransport()).items
        XCTAssertTrue(reloaded.isEmpty)
    }

    func testSendingItemIsResentAfterRestart() async throws {
        let m = msg()
        try JSONEncoder().encode([OutboxItem(message: m, status: .sending)]).write(to: file)
        let t = ScriptedTransport(); t.replies = [.ok(okSubmit)]
        await make(t).flush()
        XCTAssertEqual(t.bodies().first?["clientMessageId"] as? String, m.clientMessageId.uuidString.lowercased())
    }

    func testEnqueueDuringFlushIsSentByThatFlush() async throws {
        let t = ScriptedTransport(); t.replies = [.ok(okSubmit), .ok(okSubmit)]
        let (started, didStart) = AsyncStream.makeStream(of: Void.self)
        let (release, doRelease) = AsyncStream.makeStream(of: Void.self)
        t.gate = { didStart.yield(); for await _ in release { break } }
        let o = make(t)
        try await o.enqueue(msg("a"), attachments: [])
        async let running: Void = o.flush()
        for await _ in started { break }
        try await o.enqueue(msg("b"), attachments: [])
        await o.flush()  // returns at once: a flush is running
        doRelease.yield()
        await running
        XCTAssertEqual(t.bodies().map { $0["text"] as? String }, ["a", "b"])
        let left = await o.items
        XCTAssertTrue(left.isEmpty)
    }

    func testEnqueueBindsItemToServer() async throws {
        let o = make(ScriptedTransport())
        try await o.enqueue(msg(), attachments: [])
        let items = await o.items
        XCTAssertEqual(items.first?.server, "https://nod.example")
    }

    func testItemForOtherServerIsDroppedWithFiles() async throws {
        let local = dir.appendingPathComponent("a.txt")
        try Data("hi".utf8).write(to: local)
        let foreign = OutboxItem(message: msg("old"), attachments: [PendingAttachment(fileName: "a.txt", mimeType: "text/plain", localPath: local.path)],
                                 server: "https://old.example")
        let mine = OutboxItem(message: msg("new"), server: "https://nod.example")
        try JSONEncoder().encode([foreign, mine]).write(to: file)
        let t = ScriptedTransport(); t.replies = [.ok(okSubmit)]
        let o = make(t)
        await o.flush()
        XCTAssertEqual(t.bodies().map { $0["text"] as? String }, ["new"])
        let left = await o.items
        XCTAssertTrue(left.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: local.path))
    }

    func testOldFileWithoutServerGoesToCurrentServer() async throws {
        let json = #"[{"id":"6F1C2D3E-0000-4000-8000-000000000001","message":{"clientMessageId":"6F1C2D3E-0000-4000-8000-000000000002","threadId":"th","text":"old","attachmentIds":[]},"attachments":[],"status":{"waiting":{}},"attempts":0}]"#
        try Data(json.utf8).write(to: file)
        let t = ScriptedTransport(); t.replies = [.ok(okSubmit)]
        let o = make(t)
        let loaded = await o.items
        XCTAssertEqual(loaded.count, 1)
        XCTAssertNil(loaded.first?.server)
        await o.flush()
        XCTAssertEqual(t.bodies().map { $0["text"] as? String }, ["old"])
    }

    func testDuplicateCountedAsSentDeletesFiles() async throws {
        let local = dir.appendingPathComponent("a.txt")
        try Data("hi".utf8).write(to: local)
        let t = ScriptedTransport()
        t.replies = [.status(409, #"{"error":"This message ID is already in use. Send this as a new message."}"#)]
        let o = make(t)
        try await o.enqueue(msg(), attachments: [PendingAttachment(fileName: "a.txt", mimeType: "text/plain", localPath: local.path, uploadedId: "art1")])
        await o.flush()
        let left = await o.items
        XCTAssertTrue(left.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: local.path))
    }
}
