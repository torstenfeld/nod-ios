import NodKit
import SwiftUI

struct PrivacySettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var crashReports = CrashReporter.enabled
    @State private var testSent = false
    private let config = AppTelemetry.config

    var body: some View {
        List {
            Section {
                if config.analyticsConfigured {
                    Toggle("Nutzungsstatistik", isOn: Binding(
                        get: { model.analyticsConsent == .granted },
                        set: { model.setAnalyticsConsent($0) }))
                }
            } footer: {
                Text(config.analyticsConfigured
                     ? "Nutzungsdaten (welche Funktionen du nutzt) mit einer zufälligen Installationskennung gehen an den eigenen OpenPanel-Server des Entwicklers. Keine Nachrichteninhalte, keine Server-Adresse. Beim Abschalten wird die Kennung gelöscht."
                     : "Nicht konfiguriert in diesem Build.")
            }
            Section {
                if CrashReporter.configured {
                    Toggle("Absturz- und Leistungsdaten", isOn: $crashReports)
                        .onChange(of: crashReports) { CrashReporter.enabled = $0 }
                    if crashReports {
                        Button("Testfehler an Sentry senden") {
                            CrashReporter.captureTest()
                            testSent = true
                        }
                        if testSent { Text("Testfehler gesendet.").font(.footnote).foregroundStyle(.secondary) }
                    }
                }
            } footer: {
                Text(CrashReporter.configured
                     ? "Absturzberichte und Ladezeiten von Chat, Geplant und Web-Seiten gehen an Sentry (EU). Sie enthalten keine Nachrichten, keine Adressen und keine Inhalte. Absturzberichte werden vor dem Senden von Nutzerkennungen befreit."
                     : "Nicht konfiguriert in diesem Build.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Datenschutz")
        .navigationBarTitleDisplayMode(.inline)
    }
}
