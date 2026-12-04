import Foundation

public struct SSEParser: Sendable {
    private var buffer = ""
    private var carriedCR = false

    public init() {}

    public mutating func feed(_ chunk: String) -> [NodEvent] {
        var text = (carriedCR ? "\r" : "") + chunk
        carriedCR = text.hasSuffix("\r")
        if carriedCR { text.removeLast() }
        buffer += text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var out: [NodEvent] = []
        while let r = buffer.range(of: "\n\n") {
            let block = buffer[..<r.lowerBound]
            buffer.removeSubrange(..<r.upperBound)
            let data = block.split(separator: "\n", omittingEmptySubsequences: false)
                .filter { $0.hasPrefix("data:") }
                .map { $0.dropFirst(5).drop { $0 == " " } }
                .joined(separator: "\n")
            if !data.isEmpty { out.append(Self.decode(data)) }
        }
        return out
    }

    private struct DeltaWire: Decodable {
        var threadId: String, turnId: String, text: String
        var streamId: String?
        var done: Bool?
    }
    private struct ActivityItems: Decodable { @LenientArray var items: [Activity] }
    private struct TraceWire: Decodable { var turnId: String }

    static func decode(_ raw: String) -> NodEvent {
        let d = Data(raw.utf8)
        let dec = JSONDecoder()
        guard let type = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["type"] as? String
        else { return .unknown(raw) }
        switch type {
        case "refresh": return .refresh
        case "working": return .working
        case "delta":
            guard let w = try? dec.decode(DeltaWire.self, from: d) else { return .unknown(raw) }
            return .delta(Delta(threadId: w.threadId, turnId: w.turnId, text: w.text, streamId: w.streamId, done: w.done ?? false))
        case "activity":
            guard let w = try? dec.decode(ActivityItems.self, from: d) else { return .unknown(raw) }
            return .activity(w.items)
        case "trace":
            guard let w = try? dec.decode(TraceWire.self, from: d) else { return .unknown(raw) }
            return .trace(turnId: w.turnId)
        default: return .unknown(raw)
        }
    }
}
