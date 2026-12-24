import Charts
import SwiftUI

/// Höhenprofil im Pistenblatt: Linie nach Steilheit gefärbt, steilstes Stück, Flachstück. Antippen oder Ziehen zeigt eine Stelle.
struct PisteProfileSection: View {
    @Environment(AppEnvironment.self) private var environment
    let resort: Resort
    let groupKey: String
    @State private var profiles: [PisteProfile] = []
    @State private var part = 0
    @State private var selection: PisteProfile.Sample?

    private var profile: PisteProfile? { profiles.indices.contains(part) ? profiles[part] : profiles.first }

    var body: some View {
        Section {
            if let profile {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    if profiles.count > 1 {
                        GroupPicker(selection: $part, options: profiles.indices.map {
                            ($0, $0 == 0 ? String(localized: "Längste") : String(localized: "Teil \($0 + 1)"))
                        })
                        .accessibilityIdentifier("piste.profile.part")
                    }
                    readout(profile)
                    PisteProfileChart(profile: profile, selection: $selection)
                    shares(profile)
                    StatGrid {
                        StatCell(title: "Steilstes Stück", value: Self.percent(profile.steepest),
                                 detail: String(localized: "auf 100 m, bei \(Format.distance(profile.steepestAt))"))
                        if let flat = profile.flat {
                            StatCell(title: "Flachstück", value: Format.distance(flat.upperBound - flat.lowerBound),
                                     detail: String(localized: "ab \(Format.distance(flat.lowerBound)), Schwung mitnehmen"))
                        } else {
                            StatCell(title: "Flachstück", value: String(localized: "keins"), detail: String(localized: "über 120 m Länge"))
                        }
                    }
                }
                .padding(.vertical, Spacing.xs)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("piste.profile")
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 180)
            }
        } header: {
            Text("Höhenprofil")
        } footer: {
            if profiles.count > 1 {
                Text("Diese Piste hat mehrere Stränge. „Längste“ ist die längste durchgehende Abfahrt, die anderen sind Varianten oder getrennte Stücke.")
            }
        }
        .onChange(of: part) { selection = nil }
        .task(id: groupKey) {
            part = 0
            selection = nil
            let ways = resort.pistes.filter { $0.groupKey == groupKey }, terrain = environment.terrain(resortID: resort.id)
            let new = await Task.detached(priority: .userInitiated) { PisteProfile.all(for: ways, terrain: terrain) }.value
            if !Task.isCancelled { profiles = new }
        }
    }

    /// Steht fest über dem Diagramm, damit der Finger nichts verdeckt.
    private func readout(_ p: PisteProfile) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            if let s = selection {
                Text(s.gradient < -1 ? "\(Self.percent(-s.gradient)) bergauf" : Self.percent(max(0, s.gradient))).appText(.metricSmall).foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
                Text("\(Format.altitude(s.altitude)) · nach \(Format.distance(s.distance))").foregroundStyle(Theme.textSecondary)
            } else {
                Text("\(Format.altitude(p.top)) → \(Format.altitude(p.bottom))").appText(.metricSmall).foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
                Text("Ø \(Self.percent(p.gradient)) · \(Format.distance(p.length))").foregroundStyle(Theme.textSecondary)
            }
        }
        .font(.footnote.weight(.semibold))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("piste.profile.readout")
    }

    /// Wie viel der Strecke wie steil ist, zugleich die Legende der Farben.
    private func shares(_ p: PisteProfile) -> some View {
        let shares = p.shares
        return HStack(spacing: Spacing.m) {
            ForEach(PisteProfile.Steepness.allCases, id: \.self) { level in
                HStack(spacing: Spacing.xs) {
                    PisteDot(color: level.color, size: 10)
                    Text("\(level.title): \(Self.percent((shares[level] ?? 0) * 100))")
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.caption.weight(.semibold))
        .monospacedDigit()
        .foregroundStyle(Theme.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private static func percent(_ v: Double) -> String { "\(Int(v.rounded())) %" }
}

struct PisteProfileChart: View {
    let profile: PisteProfile
    @Binding var selection: PisteProfile.Sample?
    @State private var rawSelection: Double?

    /// Zusammenhängendes Stück gleicher Steilheit; der erste Punkt des nächsten gehört dazu, sonst hätte die Linie Lücken.
    private struct Run: Identifiable {
        var id: Int
        var level: PisteProfile.Steepness
        var samples: [PisteProfile.Sample]
    }

    private var runs: [Run] {
        var out: [Run] = []
        for s in profile.samples {
            let level = PisteProfile.Steepness(gradient: s.gradient)
            if let last = out.last, last.level == level {
                out[out.count - 1].samples.append(s)
            } else {
                if !out.isEmpty { out[out.count - 1].samples.append(s) }
                out.append(Run(id: out.count, level: level, samples: [s]))
            }
        }
        return out
    }

    /// Mindestens 150 m hoch, sonst sieht ein flacher Ziehweg wie ein Steilhang aus.
    private var domain: ClosedRange<Double> {
        let altitudes = profile.samples.map(\.altitude)
        let lo = (altitudes.min() ?? 0) - 20, hi = (altitudes.max() ?? 0) + 20
        let missing = max(0, 150 - (hi - lo)) / 2
        return (lo - missing)...(hi + missing)
    }

    var body: some View {
        let domain = domain, total = max(profile.length, 1)
        Chart {
            ForEach(profile.samples) { s in
                AreaMark(x: .value("Strecke", s.distance), yStart: .value("Basis", domain.lowerBound), yEnd: .value("Höhe", s.altitude))
                    .foregroundStyle(Theme.snowShade.opacity(0.6))
            }
            ForEach(runs) { run in
                ForEach(run.samples) { s in
                    LineMark(x: .value("Strecke", s.distance), y: .value("Höhe", s.altitude), series: .value("Stück", run.id))
                        .foregroundStyle(run.level.color)
                        .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }
            }
            if let steepest = profile.nearest(toDistance: profile.steepestAt) {
                PointMark(x: .value("Strecke", steepest.distance), y: .value("Höhe", steepest.altitude))
                    .symbol { JumpDot() }
            }
            if let selection {
                RuleMark(x: .value("Strecke", selection.distance))
                    .foregroundStyle(Theme.ink)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                PointMark(x: .value("Strecke", selection.distance), y: .value("Höhe", selection.altitude))
                    .foregroundStyle(Theme.cobalt)
                    .symbolSize(90)
            }
        }
        .chartYScale(domain: domain)
        .chartXScale(domain: 0...total)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(Format.distance(d)) } }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine()
                AxisValueLabel { if let a = v.as(Double.self) { Text("\(Int(a))") } }
            }
        }
        .chartXSelection(value: $rawSelection)
        .onChange(of: rawSelection) { _, d in
            if let d { selection = profile.nearest(toDistance: d) }   // Loslassen lässt die Stelle stehen
        }
        .modifier(ChartTap { selection = profile.nearest(toDistance: $0 * total) })
        .frame(height: 180)
        .sensoryFeedback(.selection, trigger: selection.map { PisteProfile.Steepness(gradient: $0.gradient) })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Höhenprofil der Piste")
        .accessibilityValue("Von \(Int(profile.top)) auf \(Int(profile.bottom)) Meter, im Schnitt \(Int(profile.gradient)) Prozent, am steilsten \(Int(profile.steepest)) Prozent")
        .accessibilityIdentifier("piste.profile.chart")
    }
}

extension PisteProfile.Steepness {
    var color: Color {
        switch self {
        case .easy: Theme.pisteBlue
        case .medium: Theme.pisteRed
        case .steep: Theme.pisteBlack
        }
    }

    var title: String {
        switch self {
        case .easy: String(localized: "bis 25 %")
        case .medium: String(localized: "bis 40 %")
        case .steep: String(localized: "steiler")
        }
    }
}

#Preview {
    @Previewable @State var selection: PisteProfile.Sample?
    if let resort = AppEnvironment.preview.defaultResort,
       let profile = PisteProfile.all(for: resort.pistes.filter { $0.groupKey == "piste:14a" }, terrain: nil).first {
        PisteProfileChart(profile: profile, selection: $selection).padding()
    }
}
