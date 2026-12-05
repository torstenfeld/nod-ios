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
                     ? "Anonyme Nutzungsdaten gehen an den eigenen OpenPanel-Server des Entwicklers. Keine Nachrichteninhalte."
                     : "Nicht konfiguriert in diesem Build.")
            }
            Section {
                if CrashReporter.configured {
                    Toggle("Absturzberichte", isOn: $crashReports)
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
                     ? "Absturzberichte gehen an Sentry. Sie enthalten keine Nachrichten, keine Server-Adresse und keine Nutzer-ID; für die Absturzstatistik nutzt Sentry eine zufällige Installationskennung."
                     : "Nicht konfiguriert in diesem Build.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Datenschutz")
        .navigationBarTitleDisplayMode(.inline)
    }
}
