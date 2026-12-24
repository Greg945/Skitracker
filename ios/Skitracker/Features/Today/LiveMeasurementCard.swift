import SwiftUI

/// Messwerte der laufenden Aufnahme auf der großen Tafel: wie gut das GPS gerade ist und was die Auswertung damit macht.
struct LiveMeasurementCard: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let tracking: TrackingService = environment.tracking, snap = tracking.sensors, m = tracking.metrics
        let fix = snap.location
        FoldCard("Messung", summary: fix.map { "± \(Int($0.horizontalAccuracy.rounded())) m · \(Self.rate(snap.locationInterval))" },
                 identifier: "today.measurement") {
            StatGrid {
                StatCell(title: "GPS-Genauigkeit", value: fix.map { "± \(Int($0.horizontalAccuracy.rounded())) m" } ?? "–",
                         detail: fix?.verticalAccuracy.map { "vertikal ± \(Int($0.rounded())) m" })
                StatCell(title: "Letzter Punkt", value: snap.locationAge.map { "vor \(Int($0)) s" } ?? "–", detail: Self.rate(snap.locationInterval))
                StatCell(title: "Doppler-Tempo", value: Format.speed(fix?.speed), detail: fix?.speedAccuracy.map { "± \(Format.speed($0))" })
                StatCell(title: "Höhenquelle", value: m.altitudeSource.map(SensorInspectorView.sourceName) ?? "–",
                         detail: m.barometerSlope.map { "k = " + $0.formatted(.number.precision(.fractionLength(2))) })
                StatCell(title: "Punkte", value: m.pointCount.formatted(), detail: "\(m.rejectedCount) Orte verworfen")
                StatCell(title: "Tempo-Sprünge", value: "\(tracking.rejectedSpeedCount)", detail: "nicht gezählt")
            }
            NavigationLink { SensorInspectorView() } label: { Label("Alle Sensoren live", systemImage: "waveform.path.ecg") }
                .font(.subheadline.weight(.bold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
        }
    }

    private static func rate(_ interval: TimeInterval?) -> String {
        SensorSnapshot.rate(interval).map { $0.formatted(.number.precision(.fractionLength(1))) + " Hz" } ?? "–"
    }
}

#Preview { LiveMeasurementCard().padding().environment(AppEnvironment.preview) }
