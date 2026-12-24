import SwiftUI

/// „Alles in Ordnung?“ nach einem wahrscheinlichen Sturz: Entwarnung, Notrufnummern, Standort.
struct FallAlertView: View {
    let alert: FallDetector.Alert
    /// Antwortet man nicht, sieht es die Crew.
    var sharesWithCrew = false
    let dismiss: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "figure.fall")
                    .font(.system(size: 56, weight: .bold)).foregroundStyle(Theme.danger)
                Text("Alles in Ordnung?").appText(.title).foregroundStyle(Theme.textPrimary)
                    .accessibilityIdentifier("fall.sheet")
                Text("Um \(alert.time.formatted(date: .omitted, time: .shortened)) hast du aus \(Format.speed(alert.speedBefore)) abrupt angehalten und dich danach kaum bewegt.")
                    .multilineTextAlignment(.center).foregroundStyle(Theme.textSecondary)
                Button(action: dismiss) {
                    Label("Mir geht's gut", systemImage: "checkmark")
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("fall.ok")
                if sharesWithCrew {
                    Text("Antwortest du nicht, bekommt deine Crew nach 90 Sekunden einen Hinweis mit deinem Standort (wenn Netz da ist).")
                        .font(.footnote).multilineTextAlignment(.center).foregroundStyle(Theme.textSecondary)
                }
                EmergencyPanel(point: alert.coordinate, time: alert.time)
            }
            .padding(24)
        }
    }
}
