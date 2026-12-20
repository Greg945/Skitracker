import SwiftUI

// MARK: - Heutige Fahrten (P18)

/// Ein Balken je Abfahrt: Höhe = Höhenmeter, Farbe = Piste (blau/rot/schwarz). Antippen wählt eine Fahrt.
/// Darunter die Legende mit Anzahl je Farbe und „18 Fahrten auf 11 Pisten“.
struct RunsBarChart: View {
    let runs: [Segment]
    var resort: Resort?
    var title: LocalizedStringKey = "Heutige Fahrten"
    @Binding var selected: Int?
    var onOpen: ((Int) -> Void)?

    private func color(_ run: Segment) -> Color {
        guard let key = run.primaryKey, let piste = resort?.piste(forGroup: key) else { return Theme.run }
        return piste.difficulty.mapColor
    }

    private var pisteCount: Int { Set(runs.compactMap(\.primaryKey)).count }

    private var legend: [(color: Color, title: String, count: Int)] {
        var out: [(Color, String, Int)] = []
        let groups: [(PisteCollection.Level, String)] = [(.blue, String(localized: "Blau")), (.red, String(localized: "Rot")),
                                                         (.black, String(localized: "Schwarz")), (.route, String(localized: "Route"))]
        for (level, title) in groups {
            let n = runs.filter { r in
                guard let key = r.primaryKey, let d = resort?.piste(forGroup: key)?.difficulty else { return false }
                return PisteCollection.Level(d) == level
            }.count
            if n > 0 { out.append((level.color, title, n)) }
        }
        let other = runs.count - out.map(\.2).reduce(0, +)
        if other > 0 { out.append((Theme.run, String(localized: "Abseits"), other)) }
        return out
    }

    var body: some View {
        let maxDescent = max(runs.map(\.descent).max() ?? 1, 1)
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).appText(.eyebrow).foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(runs.count) Fahrten auf \(pisteCount) Pisten")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
            }
            HStack(alignment: .bottom, spacing: runs.count > 24 ? 2 : 4) {
                ForEach(Array(runs.enumerated()), id: \.offset) { i, run in
                    let isSelected = selected == i
                    Button {
                        withAnimation(Motion.bouncy) { selected = isSelected ? nil : i }
                        if isSelected { onOpen?(i) }
                    } label: {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(color(run))
                            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(isSelected ? Theme.marker : .clear, lineWidth: 3))
                            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(isSelected ? Theme.ink : .clear, lineWidth: 1.5))
                            .frame(height: max(10, 96 * run.descent / maxDescent))
                            .opacity(selected == nil || isSelected ? 1 : 0.45)
                            .scaleEffect(y: isSelected ? 1.06 : 1, anchor: .bottom)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Abfahrt \(i + 1), \(Format.altitude(run.descent))")
                    .accessibilityIdentifier("runsChart.bar.\(i + 1)")
                }
            }
            .frame(height: 104, alignment: .bottom)
            .sensoryFeedback(.selection, trigger: selected)
            if let i = selected, runs.indices.contains(i) {
                selectedSummary(i, runs[i])
                    .transition(.scale(scale: 0.9, anchor: .top).combined(with: .opacity))
            } else {
                HStack(spacing: Spacing.m) {
                    ForEach(legend, id: \.title) { item in
                        HStack(spacing: 4) {
                            PisteDot(color: item.color, size: 9)
                            Text("\(item.title) \(item.count)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("runsChart")
    }

    private func selectedSummary(_ i: Int, _ run: Segment) -> some View {
        Button {
            onOpen?(i)
        } label: {
            HStack(spacing: Spacing.m) {
                Text("\(i + 1)")
                    .font(.system(.headline, weight: .black).width(.expanded))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Theme.marker).overlay(Circle().strokeBorder(Theme.outline, lineWidth: 1.5)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(run.primaryKey.flatMap { resort?.title(forGroup: $0) } ?? String(localized: "Abfahrt \(i + 1)"))
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text("\(Format.altitude(run.descent)) · \(Format.duration(run.duration)) · \(Format.speed(run.maxSpeed))")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                if onOpen != nil {
                    Image(systemName: "arrow.up.right").font(.footnote.weight(.heavy)).foregroundStyle(Theme.textPrimary)
                }
            }
            .padding(Spacing.s)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("runsChart.selected")
    }
}

// MARK: - Kacheln mit Mini-Grafik (P22, P24)

/// Die Kennzahlen eines Tages als Kacheln, jede mit eigener kleiner Grafik.
struct DayTiles: View {
    let segments: [Segment]
    let distance: Double
    let descent: Double
    let maxSpeed: Double?
    var columns = 3
    var onOpenRuns: (() -> Void)?

    var body: some View {
        let summary = DaySummary(segments: segments)
        let runs = summary.runs
        let cumulative = runs.reduce(into: [0.0]) { $0.append(($0.last ?? 0) + $1.distance) }
        let fastest = runs.indices.max { runs[$0].maxSpeed < runs[$1].maxSpeed }
        TileGrid(columns: columns) {
            StatTile(title: "Bergab", value: Format.altitude(descent), systemImage: "arrow.down.right",
                     chart: runs.count > 1 ? .bars(runs.map(\.descent), highlight: runs.indices.max { runs[$0].descent < runs[$1].descent }) : .none)
            StatTile(title: "Strecke", value: Format.distance(distance), systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                     chart: cumulative.count > 2 ? .line(cumulative) : .none)
            StatTile(title: "Abfahrten", value: "\(runs.count)", systemImage: "figure.skiing.downhill",
                     chart: .dots(filled: runs.count, total: max(runs.count, 10)), action: onOpenRuns)
                .accessibilityIdentifier("tile.runs")
            StatTile(title: "Zeit", value: Format.duration(summary.time(.run) + summary.time(.lift) + summary.time(.queue) + summary.time(.pause)),
                     systemImage: "clock",
                     chart: .split([summary.time(.run), summary.time(.lift), summary.time(.queue) + summary.time(.pause)],
                                   colors: [Theme.run, Theme.lift, Theme.pause]))
            StatTile(title: "Spitze", value: Format.speed(maxSpeed), systemImage: "gauge.with.dots.needle.67percent",
                     chart: runs.count > 1 ? .line(runs.map { $0.maxSpeed * 3.6 }, markMax: true) : .none,
                     tint: Theme.cobaltDeep,
                     detail: fastest.map { String(localized: "in Abfahrt \($0 + 1)") })
            StatTile(title: "Lifte", value: "\(summary.lifts.count)", systemImage: "cablecar",
                     chart: summary.lifts.count > 1 ? .bars(summary.lifts.map(\.ascent)) : .none, tint: Theme.lift)
        }
    }
}

// MARK: - Sprünge als Punkte (P31)

/// Sprünge je Tag als Punktsäulen („ein Punkt = n Sprünge“), der beste Tag mit Skizzen-Kringel.
struct JumpDotChart: View {
    struct Day: Identifiable {
        var id: UUID
        var date: Date
        var jumps: Int
    }

    let days: [Day]
    var onSelect: ((UUID) -> Void)?

    private var perDot: Int {
        let maxJumps = days.map(\.jumps).max() ?? 0
        return max(1, Int((Double(maxJumps) / 8).rounded(.up)))
    }

    var body: some View {
        let best = days.max { $0.jumps < $1.jumps }?.id
        let unit = perDot
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(days) { day in
                    let dots = Int((Double(day.jumps) / Double(unit)).rounded(.up))
                    Button {
                        onSelect?(day.id)
                    } label: {
                        VStack(spacing: 3) {
                            if day.id == best && day.jumps > 0 {
                                Text("\(day.jumps)")
                                    .font(.caption2.weight(.black))
                                    .foregroundStyle(Theme.accentText)
                            }
                            ForEach(0..<max(dots, 0), id: \.self) { k in
                                Circle()
                                    .fill(day.id == best ? Theme.cobalt : Theme.ink.opacity(0.75))
                                    .frame(width: 9, height: 9)
                                    .overlay {
                                        if day.id == best && k == dots - 1 {
                                            SketchCircle().stroke(Theme.ink, lineWidth: 1.5).frame(width: 20, height: 20)
                                        }
                                    }
                            }
                            if dots == 0 {
                                Circle().strokeBorder(Theme.textTertiary, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                                    .frame(width: 9, height: 9)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.pressable)
                    .disabled(onSelect == nil)
                }
            }
            .frame(minHeight: 120, alignment: .bottom)
            HStack {
                Text(days.first?.date.formatted(.dateTime.day().month(.abbreviated)) ?? "")
                Spacer()
                Text(unit == 1 ? String(localized: "● = 1 Sprung") : String(localized: "● = \(unit) Sprünge"))
                Spacer()
                Text(days.last?.date.formatted(.dateTime.day().month(.abbreviated)) ?? "")
            }
            .font(.caption2.weight(.bold))
            .foregroundStyle(Theme.textTertiary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Sprünge je Tag")
        .accessibilityIdentifier("jumps.chart")
    }
}

// MARK: - Skizzen

/// Handgezeichneter Kringel (leicht unrund, Anfang und Ende überlappen) zum Markieren von Bestwerten.
struct SketchCircle: Shape {
    var wobble: Double = 0.08

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let steps = 48
        for k in 0...steps + 6 {
            let t = Double(k) / Double(steps) * 2 * .pi - 0.4
            let r = 1 + wobble * sin(t * 3 + 0.7) + wobble * 0.5 * cos(t * 5)
            let pt = CGPoint(x: c.x + cos(t) * rect.width / 2 * r, y: c.y + sin(t) * rect.height / 2 * r)
            k == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        return p
    }
}

/// Handgezeichneter Pfeil mit Schwung (von unten links nach oben rechts), für Anmerkungen.
struct SketchArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let a = CGPoint(x: rect.minX, y: rect.maxY)
        let b = CGPoint(x: rect.maxX, y: rect.minY)
        p.move(to: a)
        p.addQuadCurve(to: b, control: CGPoint(x: rect.minX + rect.width * 0.15, y: rect.minY + rect.height * 0.1))
        let head = 7.0
        p.move(to: b)
        p.addLine(to: CGPoint(x: b.x - head, y: b.y - head * 0.2))
        p.move(to: b)
        p.addLine(to: CGPoint(x: b.x - head * 0.4, y: b.y + head))
        return p
    }
}

/// Anmerkung im Skizzen-Stil: schräge, handschriftliche Notiz mit Pfeil („dein bester Tag!“).
struct SketchNote: View {
    let text: LocalizedStringKey
    var arrow = true

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            Text(text)
                .font(.system(.callout, design: .serif).italic().weight(.bold))
                .foregroundStyle(Theme.ink)
            if arrow {
                SketchArrow()
                    .stroke(Theme.ink, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    .frame(width: 26, height: 18)
            }
        }
        .rotationEffect(.degrees(-4))
        .accessibilityHidden(true)
    }
}

/// Kleine gezeichnete Szene: Skifahrer mit Schwungspur, für leere Zustände und Köpfe.
struct SketchSkier: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            // Spur
            var track = Path()
            track.move(to: CGPoint(x: w * 0.05, y: h * 0.25))
            track.addCurve(to: CGPoint(x: w * 0.55, y: h * 0.72), control1: CGPoint(x: w * 0.5, y: h * 0.2), control2: CGPoint(x: w * 0.05, y: h * 0.7))
            ctx.stroke(track, with: .color(Theme.cobalt), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [1, 7]))
            // Hang
            var slope = Path()
            slope.move(to: CGPoint(x: 0, y: h * 0.55))
            slope.addLine(to: CGPoint(x: w, y: h * 0.98))
            ctx.stroke(slope, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            // Fahrer: Kopf, Körper, Ski, Stöcke
            let x = w * 0.68, y = h * 0.62
            ctx.fill(Path(ellipseIn: CGRect(x: x - 7, y: y - 40, width: 14, height: 14)), with: .color(Theme.marker))
            ctx.stroke(Path(ellipseIn: CGRect(x: x - 7, y: y - 40, width: 14, height: 14)), with: .color(Theme.ink), lineWidth: 2)
            var body = Path()
            body.move(to: CGPoint(x: x, y: y - 26)); body.addLine(to: CGPoint(x: x - 6, y: y - 8))
            body.addLine(to: CGPoint(x: x + 4, y: y + 6))
            body.move(to: CGPoint(x: x - 6, y: y - 8)); body.addLine(to: CGPoint(x: x - 14, y: y + 6))
            body.move(to: CGPoint(x: x - 2, y: y - 20)); body.addLine(to: CGPoint(x: x + 14, y: y - 12))
            body.move(to: CGPoint(x: x - 3, y: y - 20)); body.addLine(to: CGPoint(x: x - 18, y: y - 10))
            ctx.stroke(body, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            var skis = Path()
            skis.move(to: CGPoint(x: x - 28, y: y + 2)); skis.addLine(to: CGPoint(x: x + 22, y: y + 14))
            ctx.stroke(skis, with: .color(Theme.cobalt), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            var poles = Path()
            poles.move(to: CGPoint(x: x + 14, y: y - 12)); poles.addLine(to: CGPoint(x: x + 24, y: y + 8))
            poles.move(to: CGPoint(x: x - 18, y: y - 10)); poles.addLine(to: CGPoint(x: x - 24, y: y + 8))
            ctx.stroke(poles, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            // Schnee-Spritzer
            for (dx, dy, r) in [(-34.0, 0.0, 3.0), (-40.0, -8.0, 2.0), (-30.0, -12.0, 2.5)] {
                ctx.fill(Path(ellipseIn: CGRect(x: x + dx, y: y + dy, width: r * 2, height: r * 2)), with: .color(Theme.ink.opacity(0.5)))
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    VStack(spacing: Spacing.l) {
        JumpDotChart(days: (0..<10).map { JumpDotChart.Day(id: UUID(), date: .now.addingTimeInterval(Double($0) * 86_400), jumps: [2, 5, 9, 17, 4, 0, 3, 6, 1, 2][$0]) })
            .card()
        HStack { SketchNote(text: "dein bester Tag!"); SketchSkier().frame(width: 120, height: 100) }
    }
    .padding()
    .background(Theme.page)
}
