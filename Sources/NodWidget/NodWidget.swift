import SwiftUI
import WidgetKit

// Static launcher: app and extensions share no storage under xtool's signing, so there is no data to show.
@main
struct NodWidgetBundle: WidgetBundle {
    var body: some Widget { NodLauncherWidget() }
}

struct NodLauncherWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NodLauncher", provider: LaunchProvider()) { _ in LauncherView() }
            .configurationDisplayName("Nod")
            .description("Sprechen, Chat und Geplant mit einem Tipp öffnen.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

struct LaunchEntry: TimelineEntry {
    let date: Date
}

struct LaunchProvider: TimelineProvider {
    func placeholder(in context: Context) -> LaunchEntry { LaunchEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (LaunchEntry) -> Void) {
        completion(LaunchEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LaunchEntry>) -> Void) {
        completion(Timeline(entries: [LaunchEntry(date: .now)], policy: .never))
    }
}

private let voiceURL = URL(string: "nodios://voice")!

struct LauncherView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content.widgetBackground()
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "mic.fill").font(.title2)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Mit Nod sprechen")
            .widgetURL(voiceURL)
        case .systemMedium:
            VStack(alignment: .leading, spacing: 8) {
                Text("Nod").font(.headline)
                HStack(spacing: 8) {
                    Link(destination: voiceURL) { Tile(symbol: "mic.fill", title: "Sprechen") }
                    Link(destination: URL(string: "nodios://chat")!) {
                        Tile(symbol: "bubble.left.and.bubble.right", title: "Chat")
                    }
                    Link(destination: URL(string: "nodios://geplant")!) {
                        Tile(symbol: "calendar.badge.clock", title: "Geplant")
                    }
                }
            }
        default:
            // Small widgets have a single tap target, so only the most-used action.
            VStack(alignment: .leading, spacing: 8) {
                Text("Nod").font(.headline)
                Tile(symbol: "mic.fill", title: "Sprechen")
            }
            .widgetURL(voiceURL)
        }
    }
}

private struct Tile: View {
    let symbol: String
    let title: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title2)
            Text(title).font(.subheadline.weight(.semibold))
        }
        .foregroundStyle(Color.accentColor)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    @ViewBuilder func widgetBackground() -> some View {
        if #available(iOS 17, *) {
            containerBackground(.background, for: .widget)
        } else {
            self
        }
    }
}
