import Charts
import SwiftUI

extension Color {
    /// Farbe der Heatmap für eine Geschwindigkeit in m/s (siehe `SpeedScale`).
    init(speed: Double) {
        let c = SpeedScale.rgb(forSpeed: speed)
        self.init(red: c.r, green: c.g, blue: c.b)
    }

    init(hex: String) {
        let c = SpeedScale.rgb(hex: hex)
        self.init(red: c.r, green: c.g, blue: c.b)
    }
}

/// Farbskala der Heatmap mit km/h-Beschriftung.
struct SpeedLegend: View {
    var body: some View {
        VStack(spacing: 2) {
            LinearGradient(stops: SpeedScale.stops.map {
                .init(color: Color(hex: $0.hex), location: $0.kmh / SpeedScale.maxKmh)
            }, startPoint: .leading, endPoint: .trailing)
            .frame(height: 8)
            .clipShape(Capsule())
            HStack {
                ForEach(Array(SpeedScale.stops.enumerated()), id: \.offset) { i, stop in
                    if i > 0 { Spacer(minLength: 0) }
                    Text(i == SpeedScale.stops.count - 1 ? "\(Int(stop.kmh))+" : "\(Int(stop.kmh))")
                }
            }
            .font(.system(size: 9).monospacedDigit())
            .foregroundStyle(.secondary)
            Text("km/h").font(.system(size: 9)).foregroundStyle(.secondary)
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Farbskala Geschwindigkeit von 0 bis 80 Kilometer pro Stunde")
        .accessibilityIdentifier("speed.legend")
    }
}

/// Höhenprofil einer Abfahrt: Höhe über der Strecke, Linie nach Tempo eingefärbt. Antippen oder
/// Ziehen wählt eine Stelle (wird auf der Karte markiert).
struct RunProfileChart: View {
    let samples: [ElevationProfile.Sample]
    var fastest: Int?
    @Binding var selection: ElevationProfile.Sample?
    @State private var rawSelection: Double?

    private var gradient: LinearGradient {
        let total = max(samples.last?.distance ?? 1, 1)
        // Höchstens ~60 Farbstopps, sonst wird das Zeichnen langsam.
        let stride = max(1, samples.count / 60)
        let stops = Swift.stride(from: 0, to: samples.count, by: stride).map { i in
            Gradient.Stop(color: Color(speed: samples[i].speed), location: samples[i].distance / total)
        }
        return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
    }

    var body: some View {
        let altitudes = samples.map(\.altitude)
        let lo = (altitudes.min() ?? 0) - 20, hi = (altitudes.max() ?? 0) + 20
        Chart {
            ForEach(samples) { s in
                AreaMark(x: .value("Strecke", s.distance), yStart: .value("Basis", lo), yEnd: .value("Höhe", s.altitude))
                    .foregroundStyle(LinearGradient(colors: [Theme.snowShade, Theme.snowShade.opacity(0.1)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Strecke", s.distance), y: .value("Höhe", s.altitude))
                    .foregroundStyle(gradient)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            if let fastest, let s = samples.min(by: { abs($0.index - fastest) < abs($1.index - fastest) }) {
                PointMark(x: .value("Strecke", s.distance), y: .value("Höhe", s.altitude))
                    .foregroundStyle(Theme.record)
                    .symbolSize(70)
            }
            if let selection {
                RuleMark(x: .value("Strecke", selection.distance))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit, y: .disabled)) {
                        VStack(spacing: 0) {
                            Text(Format.speed(selection.speed)).bold()
                            Text("\(Format.altitude(selection.altitude)) · \(Format.distance(selection.distance))")
                        }
                        .font(.caption2.monospacedDigit())
                        .padding(4)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    }
            }
        }
        .chartYScale(domain: lo...hi)
        .chartXAxis {
            AxisMarks { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(Format.distance(d)) } }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { v in
                AxisGridLine()
                AxisValueLabel { if let a = v.as(Double.self) { Text("\(Int(a))") } }
            }
        }
        .chartXSelection(value: $rawSelection)
        .onChange(of: rawSelection) { _, d in
            selection = d.flatMap { ElevationProfile.nearest(samples, toDistance: $0) }
        }
        .frame(height: 180)
        .accessibilityIdentifier("run.profile")
    }
}

/// Höhenverlauf eines ganzen Tages über der Uhrzeit, gefärbt nach Abschnitt.
struct DayProfileChart: View {
    let points: [TrackPoint]
    let segments: [Segment]

    private struct Sample: Identifiable {
        var id: Int
        var time: Date
        var altitude: Double
        var segment: Int
        var kind: SegmentKind
    }

    private var samples: [Sample] {
        guard !points.isEmpty else { return [] }
        let step = max(1, points.count / 500)
        var out: [Sample] = []
        var seg = 0
        for i in Swift.stride(from: 0, to: points.count, by: step) {
            while seg < segments.count - 1, segments[seg].endIndex < i { seg += 1 }
            out.append(Sample(id: i, time: points[i].timestamp, altitude: points[i].altitude, segment: seg,
                              kind: segments.isEmpty ? .other : segments[seg].kind))
        }
        // Übergang lückenlos: letzter Punkt jedes Abschnitts auch als erster des nächsten
        return out
    }

    var body: some View {
        let data = samples
        Chart(data) { s in
            LineMark(x: .value("Zeit", s.time), y: .value("Höhe", s.altitude),
                     series: .value("Abschnitt", s.segment))
                .foregroundStyle(s.kind.color)
                .lineStyle(StrokeStyle(lineWidth: 2))
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartYAxis {
            AxisMarks(position: .leading) { v in
                AxisGridLine()
                AxisValueLabel { if let a = v.as(Double.self) { Text("\(Int(a))") } }
            }
        }
        .frame(height: 160)
        .accessibilityIdentifier("day.profile")
    }
}

/// Heatmap-Karte, Legende und Höhenprofil einer Abfahrt, mit gemeinsamer Auswahl.
struct RunAnalysisSection: View {
    @Environment(AppEnvironment.self) private var environment
    let day: SkiDayRecord
    let segment: Segment
    /// Punkte und Abschnitte direkt (laufende Aufnahme); sonst aus dem Speicher.
    var data: TrackData?
    @State private var points: [TrackPoint] = []
    @State private var daySegments: [Segment] = []
    @State private var samples: [ElevationProfile.Sample] = []
    @State private var fastest: Int?
    @State private var selection: ElevationProfile.Sample?
    @State private var technique: TurnAnalysis?
    @State private var motion: MotionTechnique?
    @State private var fused: FusedRun?
    @State private var turns: TurnReport?
    @State private var coloring: MapTrack.Coloring = .speed
    @State private var selectedTurn: Int?

    var body: some View {
        Section {
            if let resort = environment.resort(id: data?.resortID ?? day.resortID) ?? environment.defaultResort,
               points.indices.contains(segment.endIndex) {
                ResortMap(resort: resort,
                          track: mapTrack,
                          fitToTrack: true,
                          marker: selection.map { points[$0.index].coordinate },
                          embedded: true)
                    .frame(height: 300)
                    .listRowInsets(EdgeInsets())
                    .accessibilityIdentifier("run.heatmap")
            }
            if fused != nil {
                Picker("Farbe", selection: $coloring) {
                    Text("Tempo").tag(MapTrack.Coloring.speed)
                    Text("Kurvenlage").tag(MapTrack.Coloring.lean)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("run.coloring")
            }
            if segment.kind == .run {
                Group {
                    if coloring == .lean, fused != nil { LeanLegend() } else { SpeedLegend() }
                }
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                if let fastest, points.indices.contains(fastest) {
                    LabeledContent {
                        Text("\(Format.speed(points[fastest].speed)) · \(Format.altitude(points[fastest].altitude))")
                    } label: {
                        Label("Schnellster Punkt", systemImage: "bolt.fill").foregroundStyle(Theme.record)
                    }
                }
            }
            if samples.count > 2 {
                RunProfileChart(samples: samples, fastest: fastest, selection: $selection)
                    .padding(.top, 24)
            }
        } header: {
            Text(segment.kind == .run ? "Heatmap & Höhenprofil" : "Höhenprofil")
        } footer: {
            Text("Karte mit zwei Fingern verschieben, zoomen und drehen, doppelt tippen zum Hineinzoomen. Im Profil tippen oder ziehen, um die Stelle auf der Karte zu sehen.")
        }
        .task(id: segment.id) {
            points = data?.points ?? environment.repository.points(of: day)
            daySegments = data?.segments ?? environment.repository.segments(of: day)
            // Abschnitt passt nicht (mehr) zu den Punkten: nichts zeigen statt abstürzen.
            guard points.indices.contains(segment.endIndex), segment.startIndex <= segment.endIndex else {
                samples = []; fastest = nil; technique = nil; motion = nil
                return
            }
            let range = segment.startIndex...segment.endIndex
            samples = ElevationProfile.samples(points, range: range)
            fastest = segment.kind == .run ? SpeedHeatmap.fastestIndex(points, range: range) : nil
            technique = segment.kind == .run ? TurnAnalysis.analyze(points[range]) : nil
            let mode = day.mode
            motion = segment.kind == .run
                ? MotionTechnique.analyze(points[range], tuning: mode.trackingTuning.motion) : nil
            if let fused { motion?.refineJumps(with: fused) }
        }
        if segment.kind == .run, data == nil {
            FusionSection(day: day, segment: segment, fused: fused) { loadFused() }
                .task(id: environment.fusion.revision) { loadFused() }
            if let turns, !turns.turns.isEmpty {
                TurnAnalysisSection(report: turns, selection: $selectedTurn)
            }
        }
        if let m = motion { MotionTechniqueSection(technique: m, superseded: !(turns?.turns.isEmpty ?? true)) }
        if let t = technique { TechniqueSection(analysis: t) }
    }
}

extension RunAnalysisSection {
    fileprivate func loadFused() {
        fused = environment.repository.fusedRun(for: segment, in: day)
        let terrain = environment.terrain(resortID: data?.resortID ?? day.resortID)
        turns = fused.map { TurnSegmentation.analyze($0, tuning: day.mode.trackingTuning.turns, terrain: terrain) }
        if let fused { motion?.refineJumps(with: fused) }
        if fused == nil { coloring = .speed; selectedTurn = nil }
    }

    /// Karte: fusionierte Bahn (eingefärbt nach Tempo oder Kurvenlage, gewählter Schwung hervorgehoben),
    /// sonst die GPS-Punkte des Tages mit der Abfahrt als Heatmap.
    fileprivate var mapTrack: MapTrack {
        if let fused {
            let turn = selectedTurn.flatMap { i in turns?.turns.first { $0.index == i } }
            return MapTrack.fused(fused, lean: turns?.leanTrack, coloring: coloring,
                                  highlight: turn.map { $0.startSample...$0.endSample })
        }
        return MapTrack(points: points, segments: daySegments, revision: points.count,
                        highlight: segment.startIndex...segment.endIndex, heatmap: segment.kind == .run)
    }
}

/// Technik einer Abfahrt, gruppiert: Stil oben, darunter Schwünge und Linie (Schätzung aus dem GPS).
struct TechniqueSection: View {
    let analysis: TurnAnalysis

    var body: some View {
        Section {
            LabeledContent {
                Text(analysis.style.title).appText(.headline).foregroundStyle(Theme.textPrimary)
            } label: {
                Label {
                    Text("Stil")
                } icon: {
                    IconBadge(systemImage: "figure.skiing.downhill", size: 28)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("technique.style")

            StatGroup(title: "Schwünge", systemImage: "arrow.triangle.swap") {
                StatCell(title: "Anzahl", value: "\(analysis.turns)")
                    .accessibilityIdentifier("technique.turns")
                StatCell(title: "Pro 100 m",
                         value: analysis.turnsPer100m.formatted(.number.precision(.fractionLength(1))))
                if let len = analysis.averageTurnLength {
                    StatCell(title: "Pro Schwung", value: Format.distance(len), detail: "Strecke")
                }
                if let rhythm = analysis.rhythm {
                    StatCell(title: "Rhythmus", value: "\(Int(rhythm)) %", detail: "100 % = gleichmäßig")
                }
            }

            StatGroup(title: "Linie", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                if let width = analysis.averageWidth {
                    StatCell(title: "Spurbreite", value: Format.distance(2 * width))
                }
                StatCell(title: "Gerade gefahren",
                         value: analysis.straightShare.formatted(.percent.precision(.fractionLength(0))))
            }
        } header: {
            Text("Technik")
        } footer: {
            Text("Geschätzt aus dem GPS-Track (1 Punkt pro Sekunde). Bei kurzen, schnellen Schwüngen zählt die App eher zu wenig.")
        }
    }
}

/// Technik aus den Bewegungssensoren: Aufkantwinkel, Kurven, G-Kraft, Sprünge.
struct MotionTechniqueSection: View {
    let technique: MotionTechnique
    /// Es gibt Schwünge aus der fusionierten Bahn: die gelten, das hier ist nur die Live-Schätzung.
    var superseded = false

    private func degrees(_ v: Double) -> String { "\(Int(v.rounded()))°" }

    var body: some View {
        Section {
            StatGroup(title: "Aufkanten", systemImage: "angle") {
                StatCell(title: "Maximal", value: degrees(technique.maxLean), highlight: Theme.record)
                    .accessibilityIdentifier("motion.maxLean")
                StatCell(title: "Ø pro Kurve", value: degrees(technique.averageLean))
                if let l = technique.leftLean {
                    StatCell(title: "Links", value: degrees(l), systemImage: "arrow.turn.up.left")
                }
                if let r = technique.rightLean {
                    StatCell(title: "Rechts", value: degrees(r), systemImage: "arrow.turn.up.right")
                }
            }
            StatGroup(title: "Kurven", systemImage: "arrow.triangle.swap") {
                StatCell(title: "Anzahl", value: "\(technique.turns)", detail: "laut Gyroskop")
                    .accessibilityIdentifier("motion.turns")
                StatCell(title: "Geschnitten", value: technique.carvingShare.formatted(.percent.precision(.fractionLength(0))),
                         detail: "Kurven ab 35°")
                StatCell(title: "Max. G-Kraft",
                         value: technique.maxG.formatted(.number.precision(.fractionLength(1))) + " g")
                if let balance = technique.sideBalance {
                    StatCell(title: "Links/Rechts", value: abs(balance) < 3 ? "ausgeglichen"
                                : "\(balance > 0 ? "links" : "rechts") +\(Int(abs(balance).rounded()))°")
                }
            }
            StatGroup(title: "Sprünge", systemImage: "figure.skiing.crosscountry") {
                StatCell(title: "Anzahl", value: "\(technique.jumps.count)")
                    .accessibilityIdentifier("motion.jumps")
                if let j = technique.longestJump {
                    StatCell(title: "Längste Flugzeit",
                             value: j.airtime.formatted(.number.precision(.fractionLength(2))) + " s",
                             highlight: Theme.record)
                    StatCell(title: "Höhe ca.", value: j.height.formatted(.number.precision(.fractionLength(1))) + " m",
                             detail: j.fromFusion ? "aus der Bahn" : "aus der Flugzeit")
                    if let g = j.landingG {
                        StatCell(title: "Landung", value: g.formatted(.number.precision(.fractionLength(1))) + " g")
                    }
                    StatCell(title: "Weite ca.", value: Format.distance(j.distance))
                }
            }
        } header: {
            Text(superseded ? "Technik live (Schätzung)" : "Technik (Bewegungssensoren)")
        } footer: {
            Text(superseded
                 ? "So wurde es live gemessen: aus der Drehrate des iPhones und dem Tempo. Maßgeblich sind die Schwünge aus der fusionierten Bahn oben. Sprünge: Flugzeit, solange der Beschleunigungssensor fast 0 g misst."
                 : "Aufkantwinkel geschätzt aus Drehrate (Gyroskop) und Tempo: tan φ = v · ω / g. Sprünge: Flugzeit, solange der Beschleunigungssensor fast 0 g misst. Bei kurzen Schwüngen dreht der Körper weniger als die Ski, der Winkel ist dann eher zu klein; nach der ersten fusionierten Abfahrt des Tages gleicht die App das live aus.")
        }
    }
}
