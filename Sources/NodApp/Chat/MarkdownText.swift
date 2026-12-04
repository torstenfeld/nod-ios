import Foundation
import SwiftUI

/// Block-level Markdown the way chat answers use it: paragraphs, headings, lists, code fences, rules.
/// Inline styling (bold, italic, code, links) comes from `AttributedString(markdown:)`.
struct MarkdownText: View {
    let blocks: [MarkdownBlock]
    /// Appended to the last text block (the streaming cursor).
    var suffix: Text?

    init(_ text: String, suffix: Text? = nil) {
        blocks = MarkdownBlock.parse(text)
        self.suffix = suffix
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                let isLast = index == blocks.count - 1
                switch block {
                case .paragraph(let s):
                    text(s, isLast: isLast)
                case .heading(let s):
                    text(s, isLast: isLast).font(.headline)
                case .bullet(let marker, let s, let level):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(marker).monospacedDigit()
                        text(s, isLast: isLast)
                    }
                    .padding(.leading, CGFloat(level) * 16)
                case .code(let s):
                    Text(s)
                        .font(.system(.callout, design: .monospaced))
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                case .rule:
                    Divider()
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ s: String, isLast: Bool) -> Text {
        let base = Text(Self.inline(s))
        guard isLast, let suffix else { return base }
        return Text("\(base)\(suffix)")
    }

    static func inline(_ s: String) -> AttributedString {
        var out = (try? AttributedString(
            markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
        linkBareURLs(&out)
        return out
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// Models often write plain URLs; make them tappable like Messages does.
    private static func linkBareURLs(_ s: inout AttributedString) {
        guard let detector else { return }
        let plain = String(s.characters)
        for match in detector.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)) {
            guard let url = match.url, let range = Range(match.range, in: s), s[range].link == nil else { continue }
            s[range].link = url
        }
    }
}

enum MarkdownBlock: Equatable {
    case paragraph(String)
    case heading(String)
    case bullet(marker: String, text: String, level: Int)
    case code(String)
    case rule

    static func parse(_ text: String) -> [MarkdownBlock] {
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
