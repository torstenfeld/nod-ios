import NodKit
import SwiftUI

struct ItemsCard: View {
    let items: Items
    let serverURL: URL?

    var body: some View {
        CardBox(title: items.title, caption: items.caption ?? items.label, sources: items.sources, serverURL: serverURL) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.items.enumerated()), id: \.offset) { index, item in
                    if index > 0 { Divider().padding(.vertical, 8) }
                    ItemRow(item: item, rank: items.ranked == true ? index + 1 : nil, serverURL: serverURL)
                }
            }
            if let pick = items.pick {
                Text(pick.question).font(.subheadline)
            }
            if let note = items.note {
                Text(note).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

private struct ItemRow: View {
    let item: Items.Item
    let rank: Int?
    let serverURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let rank {
                    Text("\(rank).").font(.subheadline.bold()).monospacedDigit().foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.title).font(.subheadline.bold())
                        if let badge = item.badge {
                            Text(badge)
                                .font(.footnote)
                                .padding(.horizontal, 6)
                                .background(Color(.tertiarySystemFill), in: Capsule())
                        }
                    }
                    if let sub = item.sub { Text(sub).font(.footnote).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 8)
                if item.value != nil || item.status != nil {
                    VStack(alignment: .trailing, spacing: 2) {
                        if let value = item.value { Text(value).font(.subheadline.bold()).monospacedDigit() }
                        if let valueSub = item.valueSub { Text(valueSub).font(.footnote).foregroundStyle(.secondary) }
                        if let status = item.status { StatusTagView(tag: status) }
                    }
                }
            }
            if !item.tags.isEmpty {
                Text(item.tags.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
            }
            if let warning = item.warning {
                Label(warning, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
            }
            if let detail = item.detail { Text(detail).font(.footnote) }
            if !item.facts.isEmpty {
                FieldGrid(rows: item.facts.map { ($0.label, $0.value) })
            }
            if let url = item.url {
                CardLink(label: "Öffnen", url: url, serverURL: serverURL)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// `schedule` presentation: time slots grouped by day.
struct ScheduleListCard: View {
    let schedule: ScheduleList
    let serverURL: URL?

    var body: some View {
        CardBox(title: schedule.title, caption: schedule.caption, sources: schedule.sources, serverURL: serverURL) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(schedule.items.enumerated()), id: \.offset) { index, entry in
                    if let day = entry.day, index == 0 || schedule.items[index - 1].day != day {
                        Text(day)
                            .font(.subheadline.bold())
                            .padding(.top, index == 0 ? 0 : 6)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(entry.end.map { "\(entry.start)–\($0)" } ?? entry.start)
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 84, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title)
                                .font(.subheadline)
                                .foregroundStyle(entry.quiet == true ? .secondary : .primary)
                            if let detail = entry.detail {
                                Text(detail).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        if entry.clash == true {
                            Spacer(minLength: 4)
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .accessibilityLabel("Überschneidung")
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if let note = schedule.note {
                Text(note).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}
