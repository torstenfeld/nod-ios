import NodKit
import SwiftUI

/// Result of a scheduled run ("Lauf ausgeführt" / "Lauf fehlgeschlagen") with the next run.
struct ScheduleRunCardView: View {
    let run: ScheduleRunCard
    let serverURL: URL?

    private var failed: Bool { run.outcome == "failed" }

    private var rows: [(String, String)] {
        var r: [(String, String)] = []
        if let due = ChatFormat.relative(run.dueAt) { r.append(("Fällig", due)) }
        if let started = ChatFormat.relative(run.startedAt) { r.append(("Gestartet", started)) }
        if let next = run.nextRunAt.flatMap(ChatFormat.relative) { r.append(("Nächster Lauf", next)) }
        if !run.skipped.isEmpty { r.append(("Übersprungen", "\(run.skipped.count)×")) }
        return r
    }

    var body: some View {
        CardBox(title: run.title, caption: run.caption, sources: run.sources, serverURL: serverURL) {
            Label {
                Text(failed ? "Lauf fehlgeschlagen" : "Lauf ausgeführt")
            } icon: {
                Image(systemName: failed ? "xmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(failed ? Color.red : Color.green)
            }
            .font(.subheadline.bold())
            FieldGrid(rows: rows)
            if let reason = run.reason {
                Text(reason).font(.footnote).foregroundStyle(failed ? .red : .secondary)
            }
        }
    }
}
