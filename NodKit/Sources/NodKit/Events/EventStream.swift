import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol EventSource: Sendable {
    func events() -> AsyncThrowingStream<NodEvent, Error>
}

public struct BackoffPolicy: Sendable {
    public init() {}

    public func delay(attempt: Int) -> Duration {
        .seconds(min(30, 1 << min(max(attempt, 0), 5)))
    }
}

/// One connection per `events()` call; ends with an error on disconnect. Reconnecting is the caller's job.
public struct URLSessionEventSource: EventSource {
    private let config: ServerConfig

    public init(config: ServerConfig) { self.config = config }

    /// Idle timeout, reset by every received byte: the server's `: keepalive` comes every 15 s, so a dead path
    /// (tailnet gone, no FIN) ends the stream after three missed keepalives and the caller reconnects.
    static let idleTimeout: TimeInterval = 45

    static func request(_ config: ServerConfig) -> URLRequest {
        var req = URLRequest(url: config.baseURL.appendingPathComponent("api/events"))
        req.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.timeoutInterval = idleTimeout
        return req
    }

    public func events() -> AsyncThrowingStream<NodEvent, Error> {
        AsyncThrowingStream { continuation in
            do { try config.validate() } catch { continuation.finish(throwing: error); return }
            let delegate = Delegate(continuation)
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = Self.idleTimeout
            let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
            let task = session.dataTask(with: Self.request(config))
            continuation.onTermination = { _ in task.cancel(); session.invalidateAndCancel() }
            task.resume()
        }
    }

    private final class Delegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        let continuation: AsyncThrowingStream<NodEvent, Error>.Continuation
        var parser = SSEParser()
        var pending = Data()

        init(_ c: AsyncThrowingStream<NodEvent, Error>.Continuation) { continuation = c }

        func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive r: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            if let h = r as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
                continuation.finish(throwing: h.statusCode == 401 ? NodError.unauthorized
                    : NodError.http(status: h.statusCode, reason: HTTPURLResponse.localizedString(forStatusCode: h.statusCode)))
                completionHandler(.cancel)
            } else { completionHandler(.allow) }
        }

        func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            pending.append(data)
            // Only decode up to the last newline so a multi-byte character is never split.
            guard let nl = pending.lastIndex(of: 0x0A) else { return }
            let head = pending[...nl]
            pending = Data(pending[(nl + 1)...])
            for e in parser.feed(String(decoding: head, as: UTF8.self)) { continuation.yield(e) }
        }

        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse,
                        newRequest: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }

        func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            continuation.finish(throwing: error.map { NodError.unreachable($0.localizedDescription) }
                ?? NodError.unreachable("Event stream closed."))
        }
    }
}
