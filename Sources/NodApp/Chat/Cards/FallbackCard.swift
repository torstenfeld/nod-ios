import SwiftUI

/// Card types the app does not render yet. The message text above still carries the answer;
/// "In Nod öffnen" pushes the embedded Nod page (Task 11's NodWebScreen) at "/".
struct FallbackCard: View {
    let title: String?

    var body: some View {
        CardBox(title: title ?? "Ansicht", caption: "Diese Ansicht gibt es nur in Nod.") {
            NavigationLink {
                NodWebScreen(path: "/", title: "Nod")
            } label: {
                Label("In Nod öffnen", systemImage: "arrow.up.forward.app")
            }
            .font(.subheadline)
            .frame(minHeight: 44)
        }
    }
}
