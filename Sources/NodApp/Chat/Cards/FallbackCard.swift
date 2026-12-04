import SwiftUI

/// Card types the app does not render yet. The message text above still carries the answer.
/// shortcut: opens Safari at the server root; Task 11 routes this into the Apps tab's WebView.
struct FallbackCard: View {
    let title: String?
    let serverURL: URL?

    var body: some View {
        CardBox(title: title ?? "Ansicht", caption: "Diese Ansicht gibt es nur in Nod.") {
            if let serverURL {
                Link(destination: serverURL) {
                    Label("In Nod öffnen", systemImage: "safari")
                }
                .font(.subheadline)
                .frame(minHeight: 44)
            }
        }
    }
}
