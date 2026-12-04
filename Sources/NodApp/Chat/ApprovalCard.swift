import NodKit
import SwiftUI

/// The app's signature: Nod stops and asks. The only element with a strong accent.
/// Server state wins; local state only covers the request in flight and its immediate result.
struct ApprovalCard: View {
    let approval: Approval
    let answer: (Bool) async -> ApprovalResult

    @State private var inFlight: Bool?
    @State private var result: (approved: Bool, outcome: ApprovalResult)?
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(approval.title).font(.headline)
            } icon: {
                Image(systemName: "hand.raised").foregroundStyle(.tint)
            }
            if !approval.app.isEmpty {
                Text(approval.app).font(.subheadline).foregroundStyle(.secondary)
            }
            if !approval.fields.isEmpty {
                FieldGrid(rows: approval.fields.map { ($0.label, $0.value) })
            }
            if let body = approval.body, !body.isEmpty {
                ExpandableText(text: body, lines: 6, expanded: $expanded)
            }
            if let question = approval.cardQuestion, !question.isEmpty {
                Text(question).font(.subheadline)
            }
            footer
            if let failure = approval.failure, !failure.isEmpty {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.accentColor.opacity(0.25)))
    }

    @ViewBuilder private var footer: some View {
        if approval.state != .pending {
            ServerOutcome(state: approval.state, app: approval.app)
        } else if let result, result.outcome == .sent {
            EndState(text: result.approved ? "Freigegeben" : "Abgelehnt",
                     symbol: result.approved ? "checkmark.circle.fill" : "xmark.circle",
                     color: result.approved ? .green : .secondary)
        } else if let result, result.outcome == .alreadyHandled {
            EndState(text: "Bereits erledigt", symbol: "checkmark.circle", color: .secondary)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if case .failed(let reason)? = result?.outcome {
                    Label(reason, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                HStack(spacing: 10) {
                    Button { decide(false) } label: { buttonLabel("Ablehnen", busy: inFlight == false) }
                        .buttonStyle(.bordered)
                    Button { decide(true) } label: { buttonLabel("Freigeben", busy: inFlight == true) }
                        .buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
                .disabled(inFlight != nil)
            }
        }
    }

    private func buttonLabel(_ title: String, busy: Bool) -> some View {
        ZStack {
            Text(title).opacity(busy ? 0 : 1)
            if busy { ProgressView() }
        }
        .frame(maxWidth: .infinity, minHeight: 22)
    }

    private func decide(_ approved: Bool) {
        guard inFlight == nil else { return }
        inFlight = approved
        Task {
            let outcome = await answer(approved)
            result = (approved: approved, outcome: outcome)
            inFlight = nil
        }
    }
}

private struct ServerOutcome: View {
    let state: ApprovalState
    let app: String

    var body: some View {
        switch state {
        case .working:
            HStack(spacing: 8) {
                ProgressView()
                Text("Wird ausgeführt …")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        case .done:
            EndState(text: "Freigegeben", symbol: "checkmark.circle.fill", color: .green)
        case .declined:
            EndState(text: "Abgelehnt", symbol: "xmark.circle", color: .secondary)
        case .expired:
            EndState(text: "Abgelaufen", symbol: "clock.badge.xmark", color: .secondary)
        case .uncertain:
            EndState(text: app.isEmpty ? "Unklar, ob es geklappt hat – bitte prüfen"
                                       : "Unklar, ob es geklappt hat – bitte in \(app) prüfen",
                     symbol: "questionmark.circle", color: .orange)
        case .pending, .unknown:
            EndState(text: "Status unbekannt", symbol: "questionmark.circle", color: .secondary)
        }
    }
}

private struct EndState: View {
    let text: String
    let symbol: String
    let color: Color

    var body: some View {
        Label {
            Text(text).foregroundStyle(.primary)
        } icon: {
            Image(systemName: symbol).foregroundStyle(color)
        }
        .font(.subheadline.bold())
    }
}

/// Label/value pairs in two columns.
struct FieldGrid: View {
    let rows: [(String, String)]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    Text(row.0).foregroundStyle(.secondary)
                    Text(row.1).textSelection(.enabled)
                }
            }
        }
        .font(.subheadline)
    }
}

/// Long text cut to `lines`, with "Mehr"/"Weniger".
struct ExpandableText: View {
    let text: String
    let lines: Int
    @Binding var expanded: Bool

    private var isLong: Bool { text.count > 280 || text.components(separatedBy: "\n").count > lines }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(.subheadline)
                .lineLimit(expanded ? nil : lines)
                .textSelection(.enabled)
            if isLong {
                Button(expanded ? "Weniger" : "Mehr") { expanded.toggle() }
                    .font(.subheadline)
                    .frame(minHeight: 44)
            }
        }
    }
}
