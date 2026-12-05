import SwiftUI

struct AnalyticsConsentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "chart.bar.xaxis").font(.largeTitle).foregroundStyle(.tint)
            Text("Nutzungsstatistik").font(.title2.bold())
            Text("Nod iOS kann Nutzungsdaten (welche Funktionen du nutzt) mit einer zufälligen Installationskennung senden. Sie gehen an den eigenen OpenPanel-Server des Entwicklers (gehostet in der EU, Details in der Datenschutzerklärung) und werden nicht weitergegeben. Keine Nachrichteninhalte, keine Server-Adresse. Beim Abschalten wird die Kennung gelöscht. Du kannst das jederzeit unter Mehr › Datenschutz abschalten.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
            Button { model.setAnalyticsConsent(true) } label: { Text("Erlauben").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            Button("Nein danke") { model.setAnalyticsConsent(false) }
        }
        .padding(24)
        .padding(.top, 24)
        .interactiveDismissDisabled()
    }
}
