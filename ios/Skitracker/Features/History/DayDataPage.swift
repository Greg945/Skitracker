import Charts
import SwiftUI

/// Tagesdetail → „Daten“: wie gut die Messung war, Rohwerte je Abschnitt, Export und das Protokoll des Tages.
struct DayDataPage: View {
    @Environment(AppEnvironment.self) private var environment
    let day: SkiDayRecord
    let points: [TrackPoint]
    let segments: [Segment]
    @State private var quality: RecordingQuality?
    @State private var topSpeeds: [TopSpeedCheck] = []
    @State private var files: [DayExport: URL] = [:]
    @State private var exporting: DayExport?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            if let quality {
                summary(quality)
                if !topSpeeds.isEmpty { topSpeedTable }
                if !quality.speedBins.isEmpty { speedChart(quality.speedBins) }
                gaps(quality.gaps)
            } else {
                ProgressView("Messung wird ausgewertet …").frame(maxWidth: .infinity, minHeight: 120)
            }
            segmentTable
            exports
            if let file = environment.recordingLog.file(for: day.startDate) {
                NavigationLink { RecordingLogView(file: file) } label: {
                    HStack {
                        Label("Protokoll dieses Tages", systemImage: "text.alignleft").font(.headline.weight(.bold))
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
                    }
                    .foregroundStyle(Theme.textPrimary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .card()
                .accessibilityIdentifier("detail.log")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.data")
        .task(id: segments.count) {
            let points = points, segments = segments
            (quality, topSpeeds) = await Task.detached(priority: .userInitiated) {
                (RecordingQuality(points: points, segments: segments), TopSpeedCheck.all(points: points, segments: segments))
            }.value
        }
    }

    // MARK: Qualität

    private func summary(_ q: RecordingQuality) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack {
                Text("Messqualität").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                Spacer()
                if let rating = q.rating {
                    Text(rating.title)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(rating == .good ? Theme.ink : .white)
                        .padding(.horizontal, Spacing.m).padding(.vertical, Spacing.xs)
                        .background(rating.color, in: Rectangle())
                }
            }
            StatGrid {
                StatCell(title: "GPS horizontal", value: Self.meters(q.horizontal?.median), detail: Self.range(q.horizontal))
                StatCell(title: "GPS vertikal", value: Self.meters(q.vertical?.median), detail: Self.range(q.vertical))
                StatCell(title: "Abdeckung Abfahrt", value: Self.percent(q.runCoverage), detail: "Punkt alle ≤ 3 s")
                StatCell(title: "Abstand Abfahrt", value: Self.seconds(q.runInterval?.median),
                         detail: q.runInterval.map { "95 % ≤ \(Self.seconds($0.p95)), max \(Self.seconds($0.worst))" })
                StatCell(title: "GPS-Punkte", value: q.fixes.formatted(), detail: "dazu \(q.heldPoints.formatted()) Stand-Punkte")
                StatCell(title: "Höhe aus GPS", value: Self.percent(q.gpsAltitudeShare), detail: "Rest Barometer")
            }
            Text("Horizontal und vertikal: Median der von iOS gemeldeten Genauigkeit.")
                .font(.footnote).foregroundStyle(Theme.textSecondary)
        }
        .card()
    }

    // MARK: Spitze

    private var topSpeedTable: some View {
        let odd = topSpeeds.count { $0.verdict == .tooFast }
        let confirmed = topSpeeds.count { $0.verdict == .confirmed }
        return FoldCard("Spitze geprüft", summary: odd > 0 ? String(localized: "\(odd) fraglich") : String(localized: "\(confirmed) von \(topSpeeds.count) bestätigt"),
                        identifier: "detail.topSpeed") {
            Grid(alignment: .trailing, horizontalSpacing: Spacing.m, verticalSpacing: Spacing.s) {
                GridRow {
                    Text("Abfahrt").gridColumnAlignment(.leading)
                    Text("Spitze"); Text("Doppler ± 3 s"); Text("Orte ± 3 s"); Text("")
                }
                .fontWeight(.bold)
                .foregroundStyle(Theme.textSecondary)
                ForEach(topSpeeds) { check in
                    GridRow {
                        Text("\(check.number)")
                        Text(Self.kmh(check.topSpeed)).fontWeight(.bold)
                        Text(Self.kmh(check.doppler))
                        Text(Self.kmh(check.positions))
                        Image(systemName: check.verdict.systemImage).foregroundStyle(check.verdict.color)
                            .accessibilityLabel(check.verdict.title)
                    }
                }
            }
            .font(.caption).monospacedDigit().foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity)
        } footer: {
            Text("Alles in km/h. Das Tempo misst das GPS getrennt von den Orten. Passen beide um die Spitze zusammen, ist sie sehr wahrscheinlich echt. Ausreißer unter etwa 20 km/h fallen dabei nicht auf.")
        }
    }

    private func speedChart(_ bins: [RecordingQuality.SpeedBin]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Zeit je Tempo").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
            Chart(bins) { bin in
                BarMark(x: .value("km/h", "\(bin.from)"), y: .value("Minuten", bin.seconds / 60))
                    .foregroundStyle(Theme.violet)
                    .cornerRadius(4)
                    .accessibilityLabel("\(bin.from) bis \(bin.from + 10) km/h")
                    .accessibilityValue(Format.duration(bin.seconds))
            }
            .chartXAxisLabel("ab km/h, nur Abfahrten")
            .chartYAxisLabel("min")
            .frame(height: 170)
        }
        .card()
    }

    private func gaps(_ gaps: [RecordingQuality.Gap]) -> some View {
        FoldCard("Lücken", summary: gaps.isEmpty ? String(localized: "keine") : "\(gaps.count)", identifier: "detail.gaps") {
            if gaps.isEmpty {
                Text("In Abfahrten nie länger als 10 s ohne Punkt, sonst nie länger als 3 min.")
                    .font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            ForEach(gaps.sorted { $0.duration > $1.duration }.prefix(30)) { gap in
                HStack(spacing: Spacing.s) {
                    Image(systemName: gap.kind.systemImage).foregroundStyle(gap.kind.color).frame(width: 24)
                    Text(gap.start.formatted(date: .omitted, time: .standard)).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(Format.duration(gap.duration)).fontWeight(.bold).foregroundStyle(Theme.textPrimary)
                    Text(Format.distance(gap.distance)).foregroundStyle(Theme.textSecondary).frame(width: 72, alignment: .trailing)
                }
                .font(.subheadline).monospacedDigit()
                .accessibilityElement(children: .combine)
            }
        } footer: {
            Text("Ohne GPS-Punkt: in Abfahrten ab 10 s, im Lift und in Pausen ab 3 min (dort ist das GPS absichtlich gedrosselt). Rechts die Luftlinie.")
        }
    }

    // MARK: Abschnitte

    private var segmentTable: some View {
        FoldCard("Abschnitte roh", summary: "\(segments.count)", identifier: "detail.segments") {
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .trailing, horizontalSpacing: Spacing.m, verticalSpacing: Spacing.s) {
                    GridRow {
                        Text("#"); Text("Art").gridColumnAlignment(.leading); Text("Start"); Text("Dauer"); Text("Strecke")
                        Text("↑ m"); Text("↓ m"); Text("max km/h"); Text("Punkte"); Text("Zuordnung").gridColumnAlignment(.leading)
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(Theme.textSecondary)
                    ForEach(Array(segments.enumerated()), id: \.element.id) { i, s in
                        GridRow {
                            Text("\(i + 1)")
                            Text(s.kind.title).foregroundStyle(s.kind == .pause ? Theme.textSecondary : s.kind.color)
                            Text(s.start.formatted(date: .omitted, time: .standard))
                            Text(Format.duration(s.duration))
                            Text(Format.distance(s.distance))
                            Text("\(Int(s.ascent.rounded()))")
                            Text("\(Int(s.descent.rounded()))")
                            Text((s.maxSpeed * 3.6).formatted(.number.precision(.fractionLength(1))))
                            Text("\(s.pointCount)")
                            Text((s.matches ?? []).map { $0.key.map { $0.split(separator: ":").last.map(String.init) ?? $0 } ?? "–" }.joined(separator: " → "))
                        }
                    }
                }
                .font(.caption).monospacedDigit().foregroundStyle(Theme.textPrimary)
            }
        } footer: {
            Text("Erkennung Version \(SegmentDetector.version), Auswertung Version \(DayAnalyzer.version). Falsch erkannt? „Korrigieren“ im Menü oben rechts.")
        }
    }

    // MARK: Export

    private var exports: some View {
        FoldCard("Export", summary: "CSV, GPX", identifier: "detail.export") {
            ForEach(DayExport.allCases) { format in
                HStack {
                    Text(format.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    if let url = files[format] {
                        ShareLink(item: url) { Label("Teilen", systemImage: "square.and.arrow.up") }
                    } else if exporting == format {
                        ProgressView()
                    } else {
                        Button("Erstellen") { create(format) }.disabled(exporting != nil)
                    }
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.accentText)
                .frame(minHeight: 44)
            }
        } footer: {
            Text("Die Dateien enthalten deinen genauen Weg mit Uhrzeit.")
        }
    }

    private func create(_ format: DayExport) {
        exporting = format
        let points = points, segments = segments, name = format.fileName(for: day.startDate)
        Task {
            files[format] = await Task.detached(priority: .userInitiated) { () -> URL? in
                let url = FileManager.default.temporaryDirectory.appending(path: name)
                return (try? format.data(points: points, segments: segments).write(to: url, options: .atomic)) != nil ? url : nil
            }.value
            exporting = nil
        }
    }

    // MARK: Format

    private static func kmh(_ v: Double?) -> String { v.map { ($0 * 3.6).formatted(.number.precision(.fractionLength(1))) } ?? "–" }
    private static func meters(_ v: Double?) -> String { v.map { "± " + $0.formatted(.number.precision(.fractionLength(1))) + " m" } ?? "–" }
    private static func seconds(_ v: Double?) -> String { v.map { $0.formatted(.number.precision(.fractionLength(1))) + " s" } ?? "–" }
    private static func percent(_ v: Double?) -> String { v.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "–" }
    private static func range(_ s: RecordingQuality.Spread?) -> String? {
        s.map { "95 % ≤ \($0.p95.formatted(.number.precision(.fractionLength(0)))) m, max \($0.worst.formatted(.number.precision(.fractionLength(0)))) m" }
    }
}

private extension TopSpeedCheck.Verdict {
    var title: String {
        switch self {
        case .confirmed: String(localized: "bestätigt")
        case .tooFast: String(localized: "fraglich, die Orte ergeben weniger")
        case .tooSlow: String(localized: "Orte springen")
        case .unknown: String(localized: "zu wenige Punkte")
        }
    }

    var systemImage: String {
        switch self {
        case .confirmed: "checkmark.circle.fill"
        case .tooFast: "exclamationmark.triangle.fill"
        case .tooSlow: "point.topleft.down.to.point.bottomright.curvepath"
        case .unknown: "questionmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .confirmed: Theme.markerInk
        case .tooFast: Theme.warning
        case .tooSlow, .unknown: Theme.textSecondary
        }
    }
}

private extension RecordingQuality.Rating {
    var title: String {
        switch self {
        case .good: String(localized: "gut")
        case .fair: String(localized: "mittel")
        case .poor: String(localized: "schwach")
        }
    }

    var color: Color {
        switch self {
        case .good: Theme.marker
        case .fair: Theme.cobalt
        case .poor: Theme.warning
        }
    }
}

#Preview {
    ScrollView { DayDataPage(day: SkiDayRecord(startDate: .now), points: [], segments: []).padding() }
        .environment(AppEnvironment.preview)
}
