import SwiftUI

/// Datenquelle und Qualität der Bahn einer Abfahrt (FUSION_PLAN 6.3): „GPS + Sensoren, geglättet“
/// oder „nur GPS“, dazu Neu berechnen und Export (CSV, GPX) für den Vergleich am PC.
struct FusionSection: View {
    @Environment(AppEnvironment.self) private var environment
    let day: SkiDayRecord
    let segment: Segment
    /// Die fusionierte Bahn (nil = keine) – lädt die übergeordnete Ansicht.
    let fused: FusedRun?
    /// Nach dem Neuberechnen neu laden.
    var onChange: () -> Void = {}
    @State private var working = false
    @State private var exports: [URL] = []
    @State private var failed = false

    var body: some View {
        FoldCard("Bahn und Rohdaten", summary: fused == nil ? "nur GPS" : "GPS + Sensoren", identifier: "fusion.fold") {
            if let fused {
                let q = fused.quality
                LabeledContent {
                    Text(q.attitudeUncertain ? "Lage unsicher" : "gut")
                        .foregroundStyle(q.attitudeUncertain ? Theme.warning : Theme.success)
                } label: {
                    Label("GPS + Sensoren, geglättet", systemImage: "point.3.filled.connected.trianglepath.dotted")
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("fusion.status")
                StatGroup(title: "Qualität") {
                    StatCell(title: "GPS angenommen", value: "\(q.gpsAccepted)", detail: q.gpsRejected > 0 ? "\(q.gpsRejected) abgelehnt" : nil)
                    StatCell(title: "Genauigkeit", value: "± " + q.medianHorizontalSigma.formatted(.number.precision(.fractionLength(1))) + " m",
                             detail: "Median, 1 σ")
                    StatCell(title: "Messrate", value: "\(Int(q.imuRate.rounded())) Hz")
                    if !q.repositions.isEmpty {
                        StatCell(title: "Umgesteckt", value: "\(q.repositions.count)×", tint: Theme.warning)
                    }
                    if let baro = q.baroUsable {
                        StatCell(title: "Barometer genutzt", value: (baro * 100).formatted(.number.precision(.fractionLength(0))) + " %",
                                 detail: baro < 0.5 ? String(localized: "Höhe aus GPS") : nil,
                                 highlight: baro < 0.5 ? Theme.warning : nil)
                    }
                }
                ForEach(exports, id: \.self) { url in
                    ShareLink(item: url) {
                        Label("\(url.pathExtension.uppercased()) exportieren", systemImage: "square.and.arrow.up")
                    }
                }
            } else {
                LabeledContent {
                    Text(environment.fusion.hasRawData(for: day) ? "noch nicht berechnet" : "keine Rohdaten")
                        .foregroundStyle(Theme.textTertiary)
                } label: {
                    Label("Nur GPS", systemImage: "location")
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("fusion.status")
            }
            if environment.fusion.hasRawData(for: day) {
                Button {
                    Task {
                        working = true
                        failed = !(await environment.fusion.fuse(segment: segment, in: day))
                        working = false
                        onChange()
                    }
                } label: {
                    HStack {
                        Label(fused == nil ? "Fusion berechnen" : "Neu berechnen", systemImage: "arrow.clockwise")
                        if working { Spacer(); ProgressView() }
                    }
                }
                .disabled(working)
                .accessibilityIdentifier("fusion.recompute")
                if failed {
                    Text(environment.fusion.lastMessage ?? String(localized: "Fusion nicht möglich"))
                        .font(.footnote).foregroundStyle(Theme.warning)
                }
            }
        } footer: {
            Text(fused == nil
                 ? "Mit den Profilen „Technik“ oder „Maximal“ speichert die App Bewegungs-Rohdaten und rechnet GPS, Beschleunigung, Gyroskop und Barometer je Abfahrt zu einer geglätteten Bahn zusammen."
                 : "Die Bahn ist aus GPS, Beschleunigung, Gyroskop und Barometer zusammengerechnet und vorwärts wie rückwärts geglättet. „Lage unsicher“: die Richtung, in der das iPhone in der Tasche steckt, war nicht eindeutig.")
        }
        .task(id: fused?.samples.count) { exports = makeExports() }
    }

    /// Dateien für das Teilen (im temporären Ordner).
    private func makeExports() -> [URL] {
        guard let fused else { return [] }
        let name = "Abfahrt_" + segment.start.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "-")
        let exporters: [any TrackExporter] = [FusedRunCSVExporter(), FusedRunGPXExporter()]
        return exporters.compactMap { exporter in
            let url = FileManager.default.temporaryDirectory.appending(path: "\(name).\(exporter.fileExtension)")
            return (try? exporter.export(fused, name: name).write(to: url)) != nil ? url : nil
        }
    }
}

#Preview {
    let environment = AppEnvironment.preview
    let day = SkiDayRecord(startDate: .now)
    return ScrollView {
        FusionSection(day: day, segment: Segment(kind: .run, start: .now, end: .now + 60, startIndex: 0, endIndex: 1),
                      fused: nil)
    }
    .environment(environment)
}
