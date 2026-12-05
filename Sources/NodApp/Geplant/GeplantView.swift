import NodKit
import SwiftUI

@MainActor
enum ServerDate {
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let plain = ISO8601DateFormatter()

    static func parse(_ raw: String) -> Date? { fractional.date(from: raw) ?? plain.date(from: raw) }

    private static let de = Locale(identifier: "de_DE")
    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = de
        f.unitsStyle = .short
        return f
    }()
    private static func formatter(_ template: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = de
        f.setLocalizedDateFormatFromTemplate(template)
        return f
    }
    private static let weekdayTime = formatter("EEEHHmm")
    private static let dayTime = formatter("EEEdMMHHmm")

    /// Near times relative ("in 2 Std."), later ones as weekday + time; unparseable input is shown raw.
    static func label(_ raw: String, now: Date = Date()) -> String {
        guard let date = parse(raw) else { return raw }
        let delta = date.timeIntervalSince(now)
        if abs(delta) < 12 * 3600 { return relative.localizedString(for: date, relativeTo: now) }
        if delta < 0 { return dayTime.string(from: date) }
        return (delta < 6 * 86400 ? weekdayTime : dayTime).string(from: date)
    }
}

struct GeplantView: View {
    @EnvironmentObject private var model: AppModel
    @State private var fetched = false
    @State private var error: String?

    private var tasks: [NodTask] { model.scheduled?.tasks ?? [] }
    private var schedules: [Schedule] { model.scheduled?.schedules ?? [] }
    private var loaded: Bool { fetched || model.scheduled != nil }

    private var running: [NodTask] {
        tasks.filter { [.working, .needsYou, .waiting].contains($0.status) }
    }
    private var upcoming: [Schedule] {
        schedules.filter { $0.nextRun != nil || !$0.enabled }.sorted { a, b in
            switch (a.nextRun.flatMap(ServerDate.parse), b.nextRun.flatMap(ServerDate.parse)) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            default: return false
            }
        }
    }
    private var recent: [Schedule] {
        schedules.filter { $0.lastRun != nil }
            .sorted { (ServerDate.parse($0.lastRun!.createdAt) ?? .distantPast) > (ServerDate.parse($1.lastRun!.createdAt) ?? .distantPast) }
            .prefix(10).map { $0 }
    }

    var body: some View {
        NavigationStack {
            Group {
                if loaded && running.isEmpty && upcoming.isEmpty && recent.isEmpty {
                    List { empty }.listStyle(.insetGrouped)
                } else {
                    list
                }
            }
            .navigationTitle("Geplant")
            .refreshable { await load() }
            .task(id: model.scheduledRevision) { await load() }
        }
    }

    @ViewBuilder private var empty: some View {
        Group {
            if #available(iOS 17, *) {
                ContentUnavailableView("Noch nichts geplant", systemImage: "calendar.badge.clock",
                                       description: Text("Sag Nod im Chat, was regelmäßig passieren soll."))
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "calendar.badge.clock").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Noch nichts geplant").font(.headline)
                    Text("Sag Nod im Chat, was regelmäßig passieren soll.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(.vertical, 40)
            }
        }
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
    }

    private var list: some View {
        List {
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.red)
            }
            if !running.isEmpty {
                Section("Läuft gerade") {
                    ForEach(running) { task in
                        HStack(spacing: 12) {
                            Image(systemName: task.status == .working ? "gearshape.2" : "person.crop.circle.badge.questionmark")
                                .foregroundStyle(.tint)
                                .accessibilityLabel(task.status == .working ? "Arbeitet" : "Wartet auf dich")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(task.title).font(.body)
                                if let now = task.question ?? task.now {
                                    Text("Jetzt: \(now)").font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                        }
                    }
                }
            }
            if !upcoming.isEmpty {
                Section("Als Nächstes") {
                    ForEach(upcoming) { s in
                        NavigationLink(destination: ScheduleDetailView(schedule: s)) {
                        HStack(spacing: 12) {
                            if !s.enabled {
                                Image(systemName: "pause.circle").accessibilityLabel("Pausiert")
                            }
                            Text(s.title).font(.body)
                            Spacer()
                            if let next = s.nextRun {
                                Text(ServerDate.label(next)).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(s.enabled ? Color.primary : Color.secondary)
                        }
                    }
                }
            }
            if !recent.isEmpty {
                Section("Zuletzt") {
                    ForEach(recent) { s in
                        if let run = s.lastRun {
                            NavigationLink(destination: ScheduleDetailView(schedule: s)) {
                            HStack(spacing: 12) {
                                Image(systemName: run.status == .succeeded ? "checkmark.circle" : "xmark.circle")
                                    .foregroundStyle(run.status == .succeeded ? Color.green : Color.red)
                                    .accessibilityLabel(run.status == .succeeded ? "Erfolgreich" : "Fehlgeschlagen")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.title).font(.body)
                                    if let line = run.error ?? run.messagePreview {
                                        Text(line).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                Spacer()
                                Text(ServerDate.label(run.createdAt)).font(.subheadline).foregroundStyle(.secondary)
                            }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func load() async {
        do {
            try await model.refreshScheduled()
            if Task.isCancelled { return }
            error = nil
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { return }
            self.error = AppModel.describe(error)
        }
        fetched = true
    }
}
