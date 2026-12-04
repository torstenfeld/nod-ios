import Foundation

/// Block-level Markdown as chat answers use it; inline styling is left to the renderer.
public enum MarkdownBlock: Equatable, Sendable {
    case paragraph(String)
    case heading(String)
    case bullet(marker: String, text: String, level: Int)
    case code(String)
    case rule

    public static func parse(_ text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var code: [String]?

        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
        }

        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if let open = code {
                    blocks.append(.code(open.joined(separator: "\n")))
                    code = nil
                } else {
                    flush()
                    code = []
                }
                continue
            }
            if code != nil { code?.append(raw); continue }
            if line.isEmpty { flush(); continue }
            if ["---", "***", "___"].contains(line) { flush(); blocks.append(.rule); continue }
            if let heading = line.firstMatch(#"^#{1,6}\s+"#) {
                flush(); blocks.append(.heading(String(line.dropFirst(heading.count)))); continue
            }
            let level = (raw.prefix { $0 == " " }.count) / 2
            if let bullet = line.firstMatch(#"^[-*+•]\s+"#) {
                flush(); blocks.append(.bullet(marker: "•", text: String(line.dropFirst(bullet.count)), level: level)); continue
            }
            if let number = line.firstMatch(#"^\d{1,3}[.)]\s+"#) {
                flush()
                let marker = number.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ")", with: ".")
                blocks.append(.bullet(marker: marker, text: String(line.dropFirst(number.count)), level: level))
                continue
            }
            paragraph.append(line)
        }
        if let open = code { blocks.append(.code(open.joined(separator: "\n"))) }
        flush()
        return blocks
    }
}

private extension String {
    func firstMatch(_ pattern: String) -> String? {
        range(of: pattern, options: .regularExpression).map { String(self[$0]) }
    }
}
