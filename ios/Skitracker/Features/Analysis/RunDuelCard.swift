import Charts
import SwiftUI

/// „Wo die Zeit blieb“: diese Abfahrt gegen die beste andere auf derselben Piste.
struct RunDuelCard: View {
    let duel: RunDuel
    let otherDate: Date
    @State private var mode: Mode = .gap
    @State private var selected: Double?

    private enum Mode: Hashable { case gap, speed }

    var body: some View {
        FoldCard("Wo die Zeit blieb", summary: Self.signed(duel.gap), identifier: "run.duel") {
            GroupPicker(selection: $mode, options: [(.gap, String(localized: "Abstand")), (.speed, String(localized: "Tempo"))])
            readout
            chart
            ForEach(Array(insights.enumerated()), id: \.offset) { _, line in
                Label(line.text, systemImage: line.image).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
            }
        } footer: {
            Text("Beide Fahrten auf derselben Linie, \(Format.distance(duel.length)) gemeinsam. Mit GPS auf etwa 1 bis 2 s genau.")
        }
    }

    private var sample: RunDuel.Sample? {
        guard let selected else { return duel.samples.last }
        return duel.samples.min { abs($0.distance - selected) < abs($1.distance - selected) }
    }

    private var readout: some View {
        HStack(alignment: .firstTextBaseline) {
            if let s = sample {
                switch mode {
                case .gap:
                    Text(Self.signed(s.gap)).font(.title2.weight(.heavy)).foregroundStyle(s.gap <= 0 ? Theme.markerInk : Theme.textPrimary)
                case .speed:
                    Text(Format.speed(s.speed)).font(.title3.weight(.heavy)).foregroundStyle(Theme.cobalt)
                    Text(Format.speed(s.otherSpeed)).font(.title3.weight(.heavy)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Text(selected == nil ? String(localized: "am Ende") : String(localized: "nach \(Format.distance(s.distance))"))
                    .font(.caption.weight(.bold)).foregroundStyle(Theme.textSecondary)
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }

    private var chart: some View {
        Chart {
            switch mode {
            case .gap:
                RuleMark(y: .value("Gleichauf", 0)).foregroundStyle(Theme.textTertiary).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                ForEach(duel.samples) { s in
                    LineMark(x: .value("Strecke", s.distance), y: .value("Abstand", s.gap)).foregroundStyle(Theme.cobalt)
                }
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            case .speed:
                ForEach(duel.samples) { s in
                    LineMark(x: .value("Strecke", s.distance), y: .value("km/h", s.otherSpeed * 3.6), series: .value("Fahrt", "andere"))
                        .foregroundStyle(Theme.textTertiary).lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                }
                ForEach(duel.samples) { s in
                    LineMark(x: .value("Strecke", s.distance), y: .value("km/h", s.speed * 3.6), series: .value("Fahrt", "diese"))
                        .foregroundStyle(Theme.cobalt).lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }
            }
            if selected != nil, let s = sample {
                RuleMark(x: .value("Strecke", s.distance)).foregroundStyle(Theme.ink).lineStyle(StrokeStyle(lineWidth: 1.5))
            }
        }
        .chartXScale(domain: 0...max(duel.length, 1))
        .chartXAxis {
            AxisMarks { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(Format.distance(d)) } }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { v in
                AxisGridLine()
                AxisValueLabel { if let y = v.as(Double.self) { Text(mode == .gap ? "\(Int(y)) s" : "\(Int(y))") } }
            }
        }
        .chartXSelection(value: $selected)
        .sensoryFeedback(.selection, trigger: sample?.distance)
        .frame(height: 170)
        .accessibilityLabel(mode == .gap ? "Abstand zur anderen Fahrt über die Strecke" : "Tempo beider Fahrten über die Strecke")
    }

    private var insights: [(text: String, image: String)] {
        var out: [(String, String)] = []
        if let w = duel.worst { out.append((String(localized: "\(Self.seconds(w.change)) verloren zwischen \(Self.span(w))"), "tortoise.fill")) }
        if let b = duel.best { out.append((String(localized: "\(Self.seconds(b.change)) gewonnen zwischen \(Self.span(b))"), "hare.fill")) }
        if duel.stopped >= 5 || duel.otherStopped >= 5 {
            out.append((String(localized: "Gestanden: \(Self.seconds(duel.stopped)), damals \(Self.seconds(duel.otherStopped))"), "pause.fill"))
        }
        out.append((String(localized: "Verglichen mit \(otherDate.formatted(.dateTime.day().month(.wide).year().hour().minute().locale(Locale(identifier: "de_AT"))))"), "calendar"))
        return out
    }

    private static func span(_ s: RunDuel.Stretch) -> String { "\(Format.distance(s.from)) und \(Format.distance(s.to))" }
    private static func seconds(_ v: TimeInterval) -> String { "\(Int(abs(v).rounded())) s" }
    private static func signed(_ v: TimeInterval) -> String { v.formatted(.number.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false))) + " s" }
}
