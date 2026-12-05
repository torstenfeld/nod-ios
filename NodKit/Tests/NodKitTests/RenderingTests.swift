import Foundation
import XCTest
@testable import NodKit

final class RenderingTests: XCTestCase {
    func testMarkdownBlocksFromAChatAnswer() {
        let text = """
        Ob es klappt, sehe ich erst beim nächsten
        Lauf, am **Sa, 5 Dez 2026, 17:30**.

        ## Nächste Schritte
        - Modell prüfen
          - Format checken
        2) Lauf abwarten

        ```
        let x = 1
        - kein Listenpunkt
        ```
        ---
        """
        XCTAssertEqual(MarkdownBlock.parse(text), [
            .paragraph("Ob es klappt, sehe ich erst beim nächsten\nLauf, am **Sa, 5 Dez 2026, 17:30**."),
            .heading("Nächste Schritte"),
            .bullet(marker: "•", text: "Modell prüfen", level: 0),
            .bullet(marker: "•", text: "Format checken", level: 1),
            .bullet(marker: "2.", text: "Lauf abwarten", level: 0),
            .code("let x = 1\n- kein Listenpunkt"),
            .rule,
        ])
    }

    func testUnclosedCodeFenceKeepsText() {
        XCTAssertEqual(MarkdownBlock.parse("```\nstreaming"), [.code("streaming")])
    }

    func testSafeLinkFiltersSchemesAndResolvesRelative() {
        let base = URL(string: "https://nod.example")!
        XCTAssertNil(SafeLink.resolve("javascript:alert(1)", base: base))
        XCTAssertNil(SafeLink.resolve("file:///etc/passwd", base: base))
        XCTAssertEqual(SafeLink.resolve("/tasks", base: base)?.absoluteString, "https://nod.example/tasks")
        XCTAssertNil(SafeLink.resolve("/tasks", base: nil))
        XCTAssertEqual(SafeLink.resolve("https://x.example/a", base: nil)?.absoluteString, "https://x.example/a")
        XCTAssertNotNil(SafeLink.resolve("mailto:a@b.example", base: nil))
    }

    func testAnswerTextLikeWebUI() throws {
        let json = #"{"multiple":true,"options":[{"id":"a","label":"Ja","description":"ja"},{"id":"b","label":"Später","description":"Morgen früh"}]}"#
        let choices = try JSONDecoder().decode(AnswerChoices.self, from: Data(json.utf8))
        XCTAssertEqual(choices.answerText(optionIds: ["a", "b"]), "Ja\nSpäter: Morgen früh")
    }
}
