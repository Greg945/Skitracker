import SwiftUI

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        NavigationStack {
            Form {
                Section("Tracking") {
                    LabeledContent("Start", value: "Von Hand")
                    LabeledContent("Akku-Profil", value: "Ausgewogen")
                    Text("Akku-Profile und Auto-Start kommen in Phase 5.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Berechtigungen") {
                    LabeledContent("Standort", value: environment.permissions.location.title)
                    LabeledContent("Bewegung & Fitness", value: environment.permissions.motionTitle)
                }
                Section("Diagnose") {
                    NavigationLink("Sensoren & Replay") { SensorDebugView() }
                        .accessibilityIdentifier("settings.diagnostics")
                }
                Section("Info") {
                    LabeledContent("Version", value: Bundle.main.versionString)
                    Text("Kartendaten © OpenStreetMap-Mitwirkende, aufbereitet von OpenSkiMap (ODbL).")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Einstellungen")
        }
    }
}

extension Bundle {
    var versionString: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

#Preview {
    SettingsView()
        .environment(AppEnvironment.preview)
}
