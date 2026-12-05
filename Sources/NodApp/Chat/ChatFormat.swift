import Foundation
import NodKit

@MainActor
enum ChatFormat {
    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let plain = Date.ISO8601FormatStyle()

    /// "Heute, 14:05" / "Gestern, 09:12" / "01.12.2026, 14:00"
    private static let relative: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateStyle = .medium
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return f
    }()

    static func date(_ iso: String) -> Date? {
        (try? fractional.parse(iso)) ?? (try? plain.parse(iso))
    }

    static func relative(_ iso: String) -> String? {
        date(iso).map { relative.string(from: $0) }
    }

    /// A timestamp above the first message and wherever the conversation paused for more than 10 minutes.
    static func gapTimestamp(_ messages: [Message], at index: Int) -> String? {
        guard let current = date(messages[index].createdAt) else { return nil }
        if index > 0, let previous = date(messages[index - 1].createdAt),
           current.timeIntervalSince(previous) <= 600 {
            return nil
        }
        return relative.string(from: current)
    }
}
