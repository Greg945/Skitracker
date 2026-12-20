import Charts
import SwiftUI

/// Legende für die Einfärbung nach Kurvenlage (gleiche Farben wie die Tempo-Skala, 0–60°).
struct LeanLegend: View {
    var body: some View {
        VStack(spacing: Spacing.xxs) {
            LinearGradient(stops: SpeedScale.stops.map {
                .init(color: Color(hex: $0.hex), location: $0.kmh / SpeedScale.maxKmh)
            }, startPoint: .leading, endPoint: .trailing)
            .frame(height: 8)
            .clipShape(Capsule())
            HStack {
                ForEach([0, 15, 30, 45, 60], id: \.self) { deg in
                    Text("\(deg)°")
                    if deg < 60 { Spacer() }
                }
            }
            .font(.caption2)
            .foregroundStyle(Theme.textTertiary)
            .monospacedDigit()
            Text("Kurvenlage").font(.caption2).foregroundStyle(Theme.textTertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Farbskala Kurvenlage von 0 bis 60 Grad")
    }
}

/// Schwünge einer fusionierten Abfahrt (FUSION_PLAN 6.3): Übersicht, Links/Rechts, Diagramm
/// (Balken nach oben = links, nach unten = rechts, Breite = Dauer) und Tabelle. Antippen wählt
/// einen Schwung, die Karte darüber hebt ihn hervor.
struct TurnAnalysisSection: View {
    let report: TurnReport
    @Binding var selection: Int?

    private func degrees(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))°" } ?? "–" }
    private func meters(_ v: Double?) -> String { v.map { "\(Int($0.rounded())) m" } ?? "–" }
    private func seconds(_ v: Double?) -> String {
        v.map { $0.formatted(.number.precision(.fractionLength(1))) + " s" } ?? "–"
    }

    var body: some View {
        Section {
            StatGroup(title: "Schwünge", systemImage: "arrow.triangle.swap") {
                StatCell(title: "Anzahl", value: "\(report.turns.count)",
                         detail: "\(report.leftCount) links · \(report.rightCount) rechts")
                    .accessibilityIdentifier("turns.count")
                StatCell(title: "Stil", value: report.style.title)
                StatCell(title: "Rhythmus", value: report.rhythm.map { "\(Int($0.rounded())) %" } ?? "–",
                         detail: "100 % = gleichmäßig")
                StatCell(title: "Stark aufgekantet",
                         value: report.strongShare.formatted(.percent.precision(.fractionLength(0))), detail: "ab 35°")
                StatCell(title: "Ø Radius", value: meters(report.averageRadius))
                StatCell(title: "Ø Dauer", value: seconds(report.averageDuration))
                if let slope = report.averageTerrainSlope {
                    StatCell(title: "Ø Hang", value: degrees(slope), detail: "Gelände")
                }
            }
            StatGroup(title: "Links / Rechts", systemImage: "arrow.left.and.right", columns: 3) {
                StatCell(title: "Kurvenlage", value: "\(degrees(report.leftLean)) / \(degrees(report.rightLean))",
                         detail: symmetryText(report.leanSymmetry, unit: "°"))
                    .accessibilityIdentifier("turns.symmetry")
                StatCell(title: "Radius", value: "\(meters(report.leftRadius)) / \(meters(report.rightRadius))")
                StatCell(title: "Dauer", value: "\(seconds(report.leftDuration)) / \(seconds(report.rightDuration))")
            }
            if !report.turns.isEmpty {
                TurnChart(turns: report.turns, selection: $selection)
                    .frame(height: 160)
                    .padding(.top, Spacing.s)
                    .accessibilityIdentifier("turns.chart")
            }
            if let i = selection, let turn = report.turns.first(where: { $0.index == i }) {
                TurnDetail(turn: turn)
            }
            DisclosureGroup("Alle Schwünge") {
                ForEach(report.turns) { turn in
                    Button {
                        selection = selection == turn.index ? nil : turn.index
                    } label: {
                        TurnRow(turn: turn, selected: selection == turn.index)
                    }
                    .buttonStyle(.plain)
                }
            }
            .accessibilityIdentifier("turns.list")
        } header: {
            Text("Schwünge (GPS + Sensoren, maßgeblich)")
        } footer: {
            Text("Aus der geglätteten Bahn: Kantenwechsel, wo die Kurve die Seite wechselt; Radius im Scheitel; Kurvenlage tan φ = v · ω / g (mit Höhenmodell gegen die Hangneigung), Gegenprobe aus der Querkraft der Bewegungssensoren. Diese Werte gelten; die Live-Werte auf „Heute“ sind eine Schätzung. Das iPhone am Rumpf misst die Lage des Körpers, nicht den Kantwinkel der Ski; Hüftknick, Knie und die Verteilung auf Innen- und Außenski sind mit einem Gerät nicht messbar. Werte gelten nur, wenn das iPhone fest am Körper sitzt (enge Brust- oder Hüfttasche) und in der Abfahrt nicht umgesteckt wird.")
        }
    }

    private func symmetryText(_ diff: Double?, unit: String) -> String? {
        guard let diff else { return nil }
        if abs(diff) < 2 { return String(localized: "ausgeglichen") }
        return String(localized: "\(diff > 0 ? "links" : "rechts") +\(Int(abs(diff).rounded()))\(unit)")
    }
}

/// Balken je Schwung: Höhe = Kurvenlage (oben links, unten rechts), Breite = Dauer.
struct TurnChart: View {
    let turns: [Turn]
    @Binding var selection: Int?
    @State private var rawX: Double?

    var body: some View {
        let top = max(turns.map(\.peakLean).max() ?? 30, 30)
        Chart(turns) { turn in
            let lean = turn.direction == .left ? turn.peakLean : -turn.peakLean
            RectangleMark(xStart: .value("Start", turn.start), xEnd: .value("Ende", turn.end),
                          yStart: .value("Null", 0), yEnd: .value("Kurvenlage", lean))
                .foregroundStyle(Color(speed: min(turn.peakLean, MapTrack.leanScaleMax) / MapTrack.leanScaleMax * SpeedScale.maxKmh / 3.6))
                .opacity(selection == nil || selection == turn.index ? 1 : 0.35)
                .cornerRadius(2)
        }
        .chartYScale(domain: -top...top)
        .chartYAxis {
            AxisMarks(values: [-top, 0, top]) { v in
                AxisGridLine()
                AxisValueLabel {
                    if let d = v.as(Double.self) {
                        Text(d == 0 ? "" : d > 0 ? "L \(Int(d))°" : "R \(Int(-d))°")
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks { v in
                AxisValueLabel { if let s = v.as(Double.self) { Text("\(Int(s)) s") } }
            }
        }
        .chartXSelection(value: $rawX)
        .onChange(of: rawX) { _, x in
            guard let x else { return }
            selection = turns.first { x >= $0.start && x <= $0.end }?.index
        }
    }
}

private struct TurnRow: View {
    let turn: Turn
    let selected: Bool

    var body: some View {
        HStack(spacing: Spacing.s) {
            Text("\(turn.index)")
                .font(.caption.weight(.semibold))
                .frame(width: 28, height: 28)
                .background((selected ? Theme.accent : Theme.field), in: Circle())
                .foregroundStyle(selected ? Theme.onInk : Theme.textSecondary)
            Image(systemName: turn.direction == .left ? "arrow.turn.up.left" : "arrow.turn.up.right")
                .foregroundStyle(Theme.textSecondary)
            Text("\(Int(turn.peakLean.rounded()))°").monospacedDigit().frame(width: 40, alignment: .leading)
            Text("\(Int(turn.radius.rounded())) m").monospacedDigit().frame(width: 52, alignment: .leading)
            Text(turn.duration.formatted(.number.precision(.fractionLength(1))) + " s").monospacedDigit()
            Spacer(minLength: 0)
            if turn.uncertain {
                Image(systemName: "questionmark.circle").foregroundStyle(Theme.warning)
                    .accessibilityLabel("unsicher")
            }
        }
        .font(.subheadline)
        .foregroundStyle(Theme.textPrimary)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct TurnDetail: View {
    let turn: Turn

    var body: some View {
        StatGroup(title: "Schwung \(turn.index) · \(turn.direction == .left ? "links" : "rechts")", systemImage: "scope") {
            StatCell(title: "Kurvenlage", value: "\(Int(turn.peakLean.rounded()))°",
                     detail: "Ø \(Int(turn.meanLean.rounded()))° · Querkraft\(turn.forceFromImu ? " (IMU)" : "") \(Int(turn.forceLean.rounded()))°",
                     highlight: turn.peakLean >= 35 ? Theme.record : nil)
            StatCell(title: "Radius", value: "\(Int(turn.radius.rounded())) m", detail: "kleinster \(Int(turn.minRadius.rounded())) m")
            StatCell(title: "Dauer", value: turn.duration.formatted(.number.precision(.fractionLength(2))) + " s",
                     detail: "Kantenwechsel " + turn.edgeChange.formatted(.number.precision(.fractionLength(2))) + " s")
            StatCell(title: "Tempo", value: "\(Format.speed(turn.speedIn)) → \(Format.speed(turn.speedOut))")
            StatCell(title: "Last", value: turn.peakG.formatted(.number.precision(.fractionLength(1))) + " g",
                     detail: "Entlastung " + turn.unloading.formatted(.number.precision(.fractionLength(2))) + " g")
            StatCell(title: "Strecke", value: Format.distance(turn.distance),
                     detail: "\(Int(turn.altitudeLoss.rounded())) m Höhe · Bahn \(Int(turn.slope.rounded()))°")
            if let slope = turn.terrainSlope {
                StatCell(title: "Hang", value: "\(Int(slope.rounded()))°", detail: "Gelände")
            }
        }
        .accessibilityIdentifier("turns.detail")
    }
}

extension TurnReport.Style {
    var title: String {
        switch self {
        case .short: "Kurzschwung"
        case .medium: "Mittel"
        case .long: "Weitschwung"
        case .mixed: "Gemischt"
        }
    }
}

/// Beispiel-Schwünge für die Vorschau.
private func previewTurn(_ i: Int) -> Turn {
    let start = Double(i) * 2
    let direction: Turn.Direction = i.isMultiple(of: 2) ? .right : .left
    let lean = 40.0 + Double(i % 3) * 3
    return Turn(index: i, direction: direction, start: start, end: start + 2,
                startSample: i * 50, endSample: i * 50 + 50, distance: 24, altitudeLoss: 7, radius: 13, minRadius: 12,
                peakLean: lean, meanLean: 28, forceLean: 41, uncertain: i == 7, peakG: 1.5,
                speedIn: 12, speedOut: 12.5, edgeChange: 0.3, unloading: 0.8, slope: 17)
}

#Preview {
    @Previewable @State var selection: Int? = 3
    let turns: [Turn] = (1...12).map(previewTurn)
    let report = TurnReport(turns: turns, rhythm: 92, style: .medium, strongShare: 0.6, leftCount: 6, rightCount: 6,
                            leftLean: 43, rightLean: 42, leftRadius: 13, rightRadius: 13, leftDuration: 2, rightDuration: 2,
                            leanTrack: [])
    List { TurnAnalysisSection(report: report, selection: $selection) }
        .environment(AppEnvironment.preview)
}
