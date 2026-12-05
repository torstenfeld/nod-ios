import NodKit
import SwiftUI

/// Capsule buttons under a question. Single choice sends on tap; multiple choice toggles and sends with "Auswahl senden".
/// Answered questions show the chosen options only, without buttons.
struct AnswerChoicesView: View {
    let choices: AnswerChoices
    let live: Bool
    let selected: [String]
    let choose: ([String]) async -> String?

    @State private var picked: Set<String> = []
    @State private var sending = false
    @State private var sent = false
    @State private var error: String?

    private var active: Bool { live && !sent }

    var body: some View {
        if active || !selected.isEmpty || sent {
            VStack(alignment: .leading, spacing: 8) {
                FlowLayout(spacing: 8) {
                    ForEach(visibleOptions) { option in
                        pill(option)
                    }
                }
                if active && choices.multiple {
                    Button(action: { submit(Array(picked)) }) {
                        Text("Auswahl senden")
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .disabled(picked.isEmpty || sending)
                }
                if sending { ProgressView() }
                if let error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private var visibleOptions: [AnswerChoice] {
        if active { return choices.options }
        let chosen = sent ? picked : Set(selected)
        return choices.options.filter { chosen.contains($0.id) }
    }

    @ViewBuilder private func pill(_ option: AnswerChoice) -> some View {
        let on = picked.contains(option.id) || (!active && (selected.contains(option.id) || sent))
        let button = Button { tap(option) } label: {
            Label {
                Text(option.label).multilineTextAlignment(.leading)
            } icon: {
                if on { Image(systemName: "checkmark") }
            }
            .frame(minHeight: 30)
        }
        .buttonBorderShape(.capsule)
        .disabled(!active || sending)
        .accessibilityHint(option.description ?? "")
        .accessibilityAddTraits(on ? .isSelected : [])
        if on {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private func tap(_ option: AnswerChoice) {
        guard active, !sending else { return }
        if choices.multiple {
            if picked.contains(option.id) { picked.remove(option.id) } else { picked.insert(option.id) }
        } else {
            picked = [option.id]
            submit([option.id])
        }
    }

    private func submit(_ ids: [String]) {
        guard !ids.isEmpty, !sending else { return }
        sending = true
        error = nil
        Task {
            if let failure = await choose(ids) {
                error = failure
                if !choices.multiple { picked = [] }
            } else {
                sent = true
            }
            sending = false
        }
    }
}

/// Left-aligned wrapping row (iOS 16 `Layout`).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil))
            if !rows[rows.count - 1].indices.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
