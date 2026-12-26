import SwiftUI
import UIKit

/// Notfall: wo du bist (in Worten und Koordinaten) und wen du anrufst. Jederzeit über den Knopf auf „Heute“ oder Siri.
struct EmergencyView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    if let fix = environment.emergencyFix {
                        EmergencyPanel(point: fix.point, altitude: fix.altitude, accuracy: fix.accuracy, time: fix.time,
                                       warnsWhenStale: true)
                    } else {
                        Banner(text: environment.compass.isDenied
                               ? String(localized: "Kein Zugriff auf den Standort. Gib die Pistennummer vom nächsten Schild durch.")
                               : String(localized: "Standort wird gesucht …"), systemImage: "location.slash", tint: Theme.danger)
                        EmergencyCalls(place: nil)
                    }
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        Text("Am Telefon").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                        Text("1. Wo genau? Den Text oben vorlesen.\n2. Was ist passiert, wie viele sind verletzt?\n3. Dranbleiben, bis die Leitstelle auflegt.")
                        Text("Unfallstelle absichern: gekreuzte Ski ein Stück oberhalb in den Schnee stecken.")
                    }
                    .font(.subheadline).foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                }
                .padding(Spacing.l)
            }
            .background(Theme.page)
            .navigationTitle("Notfall")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() }.accessibilityIdentifier("emergency.done") } }
        }
        .onAppear { environment.compass.start() }
        .onDisappear { environment.compass.stop() }
        .accessibilityIdentifier("emergency.screen")
    }
}

/// Ort in Worten, Koordinaten, Nummern und Verschicken. Auch im Sturz-Hinweis.
struct EmergencyPanel: View {
    @Environment(AppEnvironment.self) private var environment
    let point: GeoPoint
    var altitude: Double?
    var accuracy: Double?
    let time: Date
    /// Warnt oben, wenn der Standort veraltet ist. Beim Sturz-Hinweis nicht: Dort ist der Ort des Sturzes gemeint.
    var warnsWhenStale = false
    @State private var copied = false

    var body: some View {
        let place = environment.emergencyLocator?.place(at: point)
        TimelineView(.periodic(from: .now, by: 5)) { context in panel(place: place, now: context.date) }
            .sensoryFeedback(.success, trigger: copied) { _, new in new }
    }

    private func panel(place: EmergencyLocator.Place?, now: Date) -> some View {
        let seconds = now.timeIntervalSince(time)
        let isStale = seconds > EmergencyLocator.staleAfter
        let message = EmergencyLocator.message(at: point, place: place, altitude: altitude, accuracy: accuracy, time: time,
                                               age: isStale ? age(seconds) : nil)
        return VStack(alignment: .leading, spacing: Spacing.l) {
            if isStale, warnsWhenStale {
                Banner(text: String(localized: "Dieser Standort ist \(age(seconds)) alt und zeigt nicht, wo du jetzt bist. Geh wenn möglich ins Freie, dann kommt ein neuer."),
                       systemImage: "exclamationmark.triangle.fill", tint: Theme.danger)
                    .accessibilityIdentifier("emergency.stale")
            }
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text(place?.piste ?? String(localized: "Keine Piste in der Nähe")).appText(.title).foregroundStyle(Theme.textPrimary)
                    .accessibilityIdentifier("emergency.place")
                if let station = place?.station { Text(station).font(.headline).foregroundStyle(Theme.textPrimary) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(EmergencyLocator.decimal(point)).font(.body.weight(.semibold))
                    Text(EmergencyLocator.degrees(point))
                    Text(quality(now: now))
                }
                .font(.subheadline).monospacedDigit().foregroundStyle(Theme.textSecondary)
                .textSelection(.enabled)
                HStack(spacing: Spacing.l) {
                    ShareLink(item: message) { Label("Standort senden", systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("emergency.share")
                    Button { UIPasteboard.general.string = message; copied = true } label: {
                        Label(copied ? "Kopiert" : "Kopieren", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                }
                .font(.subheadline.weight(.bold)).foregroundStyle(Theme.accentText)
                .frame(minHeight: 44)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            EmergencyCalls(place: place)
        }
    }

    private func quality(now: Date) -> String {
        var parts: [String] = []
        if let altitude { parts.append(Format.altitude(altitude)) }
        if let accuracy { parts.append("± \(Int(accuracy.rounded())) m") }
        let seconds = now.timeIntervalSince(time)
        parts.append(seconds < 10 ? String(localized: "gerade eben") : String(localized: "vor \(age(seconds))"))
        return parts.joined(separator: " · ")
    }

    /// Alter des Standorts: „40 s“, „5 min“, „14 h 14 min“, nie wie eine Uhrzeit.
    private func age(_ seconds: TimeInterval) -> String {
        seconds < 60 ? "\(Int(seconds)) s" : Format.hoursMinutes(seconds)
    }
}

/// Anrufen: die zuständige Pistenrettung groß, der Rest darunter.
struct EmergencyCalls: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openURL) private var openURL
    let place: EmergencyLocator.Place?

    var body: some View {
        let contacts = environment.emergencyLocator?.contacts(for: place) ?? EmergencyContact.general
        VStack(spacing: Spacing.m) {
            ForEach(Array(contacts.enumerated()), id: \.element.id) { i, contact in
                if i == 0 {
                    Button { call(contact) } label: { label(contact) }.buttonStyle(PrimaryButtonStyle(fill: Theme.ink))
                        .accessibilityIdentifier("emergency.call")
                } else {
                    Button { call(contact) } label: { label(contact) }.buttonStyle(SecondaryButtonStyle())
                }
            }
        }
    }

    private func label(_ c: EmergencyContact) -> some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "phone.fill")
            // Passt beides nicht nebeneinander, steht die Nummer darunter: nie abgeschnitten
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.s) {
                    Text(c.title)
                    Spacer(minLength: Spacing.s)
                    Text(c.number).monospacedDigit()
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(c.title)
                    Text(c.number).monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .minimumScaleFactor(0.6)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, Spacing.l)
    }

    private func call(_ c: EmergencyContact) { if let url = c.url { openURL(url) } }
}

/// Runder Knopf auf der Karte.
struct EmergencyButton: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Button { environment.router.showsEmergency = true } label: {
            Image(systemName: "cross.case.fill").foregroundStyle(Theme.danger)
        }
        .buttonStyle(RoundIconButtonStyle())
        .accessibilityLabel("Notfall")
        .accessibilityIdentifier("today.emergency")
    }
}

extension AppEnvironment {
    /// Neueste bekannte Position mit Höhe und Genauigkeit: aus der Aufnahme oder vom Kompass, je nachdem, was frischer ist.
    /// Nie aus einem Replay: Das wäre ein falscher Ort.
    var emergencyFix: (point: GeoPoint, altitude: Double?, accuracy: Double?, time: Date)? {
        let recorded = tracking.isRecording && settings.replayFileName == nil ? tracking.sensors.location : nil
        if let l = compass.location, let t = compass.updated, recorded.map({ t > $0.timestamp }) ?? true {
            return (l, compass.altitude, compass.accuracy, t)
        }
        return recorded.map { ($0.coordinate, tracking.metrics.currentAltitude ?? $0.altitude, $0.horizontalAccuracy, $0.timestamp) }
    }
}

#Preview { EmergencyView().environment(AppEnvironment.preview) }
