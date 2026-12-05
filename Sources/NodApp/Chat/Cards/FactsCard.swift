import NodKit
import SwiftUI

struct FactsCard: View {
    let facts: Facts
    let serverURL: URL?

    var body: some View {
        CardBox(title: facts.title, caption: facts.caption, sources: facts.sources, serverURL: serverURL) {
            if facts.status != nil || facts.reference != nil {
                HStack {
                    if let status = facts.status { StatusTagView(tag: status) }
                    Spacer()
                    if let ref = facts.reference {
                        Text("\(ref.label) \(ref.value)")
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            if !facts.stats.isEmpty {
                FlowLayout(spacing: 16) {
                    ForEach(Array(facts.stats.enumerated()), id: \.offset) { _, stat in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(stat.value).font(.title3.bold()).monospacedDigit()
                            Text(stat.label).font(.footnote).foregroundStyle(.secondary)
                            if let sub = stat.sub { Text(sub).font(.footnote).foregroundStyle(.secondary) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if !facts.items.isEmpty {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
                    ForEach(Array(facts.items.enumerated()), id: \.offset) { _, fact in
                        GridRow {
                            Text(fact.label).foregroundStyle(.secondary)
                            Text(fact.value)
                                .bold(fact.strong == true)
                                .textSelection(.enabled)
                        }
                    }
                }
                .font(.subheadline)
            }
            if let action = facts.action {
                CardLink(label: action.label ?? "Öffnen", url: action.url, serverURL: serverURL)
            }
            if let note = facts.note {
                Text(note).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}
