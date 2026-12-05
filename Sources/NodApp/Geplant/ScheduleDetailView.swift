import NodKit
import SwiftUI

struct ScheduleDetailView: View {
    let schedule: Schedule

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(schedule.title).font(.title3.weight(.semibold))
                    Text(schedule.enabled ? "Aktiv" : "Pausiert").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Section("Wann") {
                if schedule.kind == .once, let runAt = schedule.runAt {
                    LabeledContent("Einmalig", value: ServerDate.label(runAt))
                } else if let cron = schedule.cron {
                    LabeledContent("Wiederkehrend") { Text(cron).font(.body.monospaced()) }
                    LabeledContent("Zeitzone", value: schedule.timeZone)
                }
                if let next = schedule.nextRun {
                    LabeledContent("Nächster Lauf", value: ServerDate.label(next))
                }
            }
            Section("Auftrag") {
                Text(schedule.prompt).textSelection(.enabled)
            }
            if let run = schedule.lastRun {
                Section("Letzter Lauf") {
                    let ok = run.status == .succeeded
                    Label {
                        Text(ServerDate.label(run.createdAt))
                    } icon: {
                        Image(systemName: ok ? "checkmark.circle" : "xmark.circle")
                            .foregroundStyle(ok ? Color.green : Color.red)
                    }
                    .accessibilityLabel((ok ? "Erfolgreich, " : "Fehlgeschlagen, ") + ServerDate.label(run.createdAt))
                    if let text = run.error ?? run.messageText ?? run.messagePreview {
                        MarkdownText(text).textSelection(.enabled)
                    }
                    if let cost = run.costUsd {
                        LabeledContent("Kosten", value: cost.formatted(.currency(code: "USD")))
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Details")
        .navigationBarTitleDisplayMode(.inline)
    }
}
