import SwiftUI

/// „Alles in Ordnung?“ nach einem wahrscheinlichen Sturz: Entwarnung, Notrufnummern, Standort.
struct FallAlertView: View {
    let alert: FallDetector.Alert
    /// Antwortet man nicht, sieht es die Crew.
    var sharesWithCrew = false
    let dismiss: () -> Void

    private var locationText: String {
        let lat = String(format: "%.5f", alert.coordinate.latitude)
        let lon = String(format: "%.5f", alert.coordinate.longitude)
        return "Mein Standort: \(lat), \(lon) – https://maps.apple.com/?ll=\(lat),\(lon)"
    }

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "figure.fall")
                .font(.system(size: 56, weight: .light)).foregroundStyle(Theme.danger)
            Text("Alles in Ordnung?").appText(.title).foregroundStyle(Theme.textPrimary)
                .accessibilityIdentifier("fall.sheet")
            Text("Um \(alert.time.formatted(date: .omitted, time: .shortened)) hast du aus \(Format.speed(alert.speedBefore)) abrupt angehalten und dich danach kaum bewegt.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button(action: dismiss) {
                Label("Mir geht's gut", systemImage: "checkmark")
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("fall.ok")
            if sharesWithCrew {
                Text("Antwortest du nicht, bekommt deine Crew nach 90 Sekunden einen Hinweis mit deinem Standort (wenn Netz da ist).")
                    .font(.footnote).multilineTextAlignment(.center).foregroundStyle(Theme.textSecondary)
            }
            VStack(spacing: 8) {
                ForEach(EmergencyNumbers.all, id: \.number) { entry in
                    Link(destination: URL(string: "tel:\(entry.number)")!) {
                        Label("\(entry.title) \(entry.number)", systemImage: "phone.fill")
                            .frame(maxWidth: .infinity).padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered).tint(Theme.danger)
                }
                ShareLink(item: locationText) {
                    Label("Standort senden", systemImage: "location.fill").frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
            }
            Text("Koordinaten: \(String(format: "%.5f, %.5f", alert.coordinate.latitude, alert.coordinate.longitude))")
                .font(.footnote.monospacedDigit()).foregroundStyle(.secondary).textSelection(.enabled)
        }
        .padding(24)
    }
}
