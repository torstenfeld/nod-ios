import NodKit
import SwiftUI

struct DraftCard: View {
    let draft: Draft
    let serverURL: URL?
    @State private var expanded = false

    private var statusTag: StatusTagView {
        switch draft.status {
        case "sent": StatusTagView(label: "Gesendet", tone: "done")
        case "scheduled": StatusTagView(label: "Geplant", tone: "waiting")
        default: StatusTagView(label: "Entwurf", tone: "new")
        }
    }

    private var rows: [(String, String)] {
        var r: [(String, String)] = []
        if let via = draft.via { r.append(("Über", via)) }
        if let from = draft.from { r.append(("Von", from)) }
        if !draft.to.isEmpty { r.append(("An", draft.to.joined(separator: ", "))) }
        if !draft.cc.isEmpty { r.append(("Cc", draft.cc.joined(separator: ", "))) }
        if let subject = draft.subject { r.append(("Betreff", subject)) }
        if let when = draft.when { r.append(("Wann", when)) }
        return r
    }

    var body: some View {
        CardBox(title: draft.title, caption: draft.caption, sources: draft.sources, serverURL: serverURL) {
            statusTag
            FieldGrid(rows: rows)
            ExpandableText(text: draft.body, lines: 8, expanded: $expanded)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
            ForEach(draft.attachments, id: \.self) { name in
                Label(name, systemImage: "paperclip").font(.subheadline).lineLimit(1)
            }
            if let open = draft.open {
                CardLink(label: "In App öffnen", url: open, serverURL: serverURL)
            }
        }
    }
}
