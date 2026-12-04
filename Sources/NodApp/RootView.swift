import NodKit
import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            ChatPlaceholderView()
                .tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right") }
            NavigationStack { PlaceholderText("Geplant folgt.").navigationTitle("Geplant") }
                .tabItem { Label("Geplant", systemImage: "calendar.badge.clock") }
            NavigationStack { PlaceholderText("Apps folgt.").navigationTitle("Apps") }
                .tabItem { Label("Apps", systemImage: "square.grid.2x2") }
            NavigationStack { PlaceholderText("Getestet mit \(NodKit.pinnedServerVersion)").navigationTitle("Mehr") }
                .tabItem { Label("Mehr", systemImage: "ellipsis.circle") }
        }
    }
}

struct ChatPlaceholderView: View {
    var body: some View {
        NavigationStack { PlaceholderText("Chat folgt.").navigationTitle("Chat") }
    }
}

struct PlaceholderText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.body)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
    }
}
