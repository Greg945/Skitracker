import Charts
import SwiftData
import SwiftUI

/// Verlauf (früher „Saison“): alle Skitage und was daraus folgt, in vier Unter-Tabs.
/// Tage (Saison-Gebirge und Liste), Rekorde (große Bestwert-Karten und Lifttickets),
/// Trends (Werte über die Tage mit Trendlinie) und Sprünge (Punkte je Tag).
struct HistoryView: View {
    typealias Page = AppRouter.HistoryPage

    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive }, sort: \SkiDayRecord.startDate, order: .reverse)
    private var days: [SkiDayRecord]
    @State private var totals: SeasonTotals?
    @State private var technique: TechniqueTotals?
    /// Tage, die nach Rückfrage gelöscht werden.
    @State private var pendingDelete: [SkiDayRecord] = []
    @State private var editMode: EditMode = .inactive
    @State private var path = NavigationPath()

    private var page: Page { environment.router.historyPage }

    var body: some View {
        @Bindable var router = environment.router
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                TabHeader(title: String(localized: "Verlauf"), subtitle: seasonTitle,
                          doodle: router.historyPage.doodle, page: $router.historyPage,
                          pages: [(.days, String(localized: "Tage"), "calendar"),
                                  (.records, String(localized: "Rekorde"), "trophy.fill"),
                                  (.trends, String(localized: "Trends"), "chart.line.uptrend.xyaxis"),
                                  (.jumps, String(localized: "Sprünge"), "arrow.up.forward.circle.fill")],
                          identifier: "history.tabs") {
                    HStack(spacing: Spacing.s) {
                        if !days.isEmpty && page == .days {
                            Button {
                                withAnimation(Motion.enter) { editMode = editMode.isEditing ? .inactive : .active }
                            } label: {
                                Image(systemName: editMode.isEditing ? "checkmark" : "pencil")
                            }
                            .buttonStyle(RoundIconButtonStyle(size: 40))
                            .accessibilityLabel(editMode.isEditing ? "Fertig" : "Bearbeiten")
                            .accessibilityIdentifier("history.edit")
                        }
                        SettingsButton(floating: true)
                    }
                }
                Group {
                    if days.isEmpty {
                        PlaceholderView(title: "Noch keine Skitage", systemImage: "calendar",
                                        message: "Starte unter „Heute“ deinen ersten Skitag. Danach siehst du hier jeden Tag, deine Summen, Rekorde und Trends.")
                    } else {
                        switch page {
                        case .days: daysPage
                        case .records: recordsPage
                        case .trends: trendsPage
                        case .jumps: jumpsPage
                        }
                    }
                }
                .transition(.page)
                .animation(Motion.enter, value: page)
            }
            .background { AppBackground() }
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog(pendingDelete.count == 1 ? "Skitag löschen?" : "\(pendingDelete.count) Skitage löschen?",
                                isPresented: Binding(get: { !pendingDelete.isEmpty },
                                                     set: { if !$0 { pendingDelete = [] } }),
                                titleVisibility: .visible) {
                Button("Löschen", role: .destructive) {
                    for day in pendingDelete { try? environment.repository.delete(day) }
                    pendingDelete = []
                }
                .accessibilityIdentifier("history.confirmDelete")
            } message: {
                Text("Alle Fahrten und Trackpunkte dieses Tages werden gelöscht. Das lässt sich nicht rückgängig machen (außer über ein Backup).")
            }
            .navigationDestination(for: UUID.self) { id in
                if let day = days.first(where: { $0.id == id }) { DayDetailView(day: day) }
            }
            .task(id: days.map(\.id)) {
                totals = SeasonTotals.compute(days: days, environment: environment)
                await Task.yield()
                technique = TechniqueTotals.compute(days: days, environment: environment)
            }
        }
    }

    private var seasonTitle: String {
        guard let first = days.first?.startDate else { return String(localized: "Deine Saison") }
        let c = Calendar.current.dateComponents([.year, .month], from: first)
        let y = c.year ?? 2026, startYear = (c.month ?? 1) >= 7 ? y : y - 1
        return String(localized: "Winter \(String(startYear))/\(String((startYear + 1) % 100))")
    }

    // MARK: Tage

    private var daysPage: some View {
        List {
            Section {
            } header: {
                SeasonHeader(totals: totals, days: days).heroHeader()
            }
            Section {
                ForEach(days) { day in
                    NavigationLink(value: day.id) {
                        DayRow(day: day, relief: totals?.reliefs[day.id] ?? [])
                    }
                    .accessibilityIdentifier("history.day")
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) { pendingDelete = [day] } label: {
                            Label("Löschen", systemImage: "trash")
                        }
                        .accessibilityIdentifier("history.delete")
                    }
                    .contextMenu {
                        Button("Skitag löschen", systemImage: "trash", role: .destructive) { pendingDelete = [day] }
                    }
                }
                .onDelete { offsets in pendingDelete = offsets.map { days[$0] } }
            } header: {
                Text("Alle Skitage").appText(.eyebrow).foregroundStyle(Theme.textPrimary)
            }
            .themedRow()
        }
        .appScreen()
        .accessibilityIdentifier("history.list")
        .environment(\.editMode, $editMode)
    }

    // MARK: Rekorde (P10)

    private var recordsPage: some View {
        PageScroll {
            if let t = technique, t.hasTechnique {
                SectionTitle(title: "Technik-Bestwerte", systemImage: "bolt.fill")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: Spacing.m), GridItem(.flexible(), spacing: Spacing.m)],
                          spacing: Spacing.m) {
                    if let b = t.hardestTurn {
                        RecordSticker(title: "Härtester Schwung", value: b.value.formatted(.number.precision(.fractionLength(2))),
                                      unit: "G", note: "dein stärkster Schwung", best: b, systemImage: "bolt.fill", fill: Theme.markerSoft)
                    }
                    if let b = t.deepestLean {
                        RecordSticker(title: "Tiefste Kurvenlage", value: b.value.formatted(.number.precision(.fractionLength(1))),
                                      unit: "°", note: "am tiefsten gelegen", best: b, systemImage: "angle", fill: Theme.violetSoft)
                    }
                    if let b = t.longestJump {
                        RecordSticker(title: "Längster Sprung", value: b.value.formatted(.number.precision(.fractionLength(1))),
                                      unit: "s", note: "in der Luft", best: b, systemImage: "airplane", fill: Theme.cobaltSoft)
                    }
                    if let b = t.highestJump, b.value > 0 {
                        RecordSticker(title: "Höchster Sprung", value: b.value.formatted(.number.precision(.fractionLength(1))),
                                      unit: "m", note: "über dem Schnee", best: b, systemImage: "arrow.up.to.line", fill: Theme.cobaltSoft)
                    }
                }
            }
            if let totals, !totals.records.orderedEntries.isEmpty {
                SectionTitle(title: "Lifttickets deiner Rekorde", systemImage: "ticket.fill")
                ForEach(totals.records.orderedEntries) { entry in
                    NavigationLink(value: entry.dayID) {
                        RecordTicket(entry: entry)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("stats.record.\(entry.kind.rawValue)")
                }
            } else {
                Text("Rekorde gibt es nach dem ersten Skitag (Testtage beim Gehen zählen nicht)")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    // MARK: Trends

    @State private var trendMetric: TrendMetric = .descent

    private var trendsPage: some View {
        PageScroll {
            if let t = technique, t.days.count >= 1 {
                GroupPicker(selection: $trendMetric, options: TrendMetric.allCases
                    .filter { t.hasTechnique || !$0.needsMotion }
                    .map { ($0, $0.title) })
                    .accessibilityIdentifier("trends.metric")
                TrendCard(metric: trendMetric, days: t.days)
                if let g = t.days.compactMap(\.maxG).max() {
                    ForceScale(value: g)
                }
                SketchSkier()
                    .frame(width: 160, height: 120)
                    .frame(maxWidth: .infinity)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            }
        }
    }

    // MARK: Sprünge (P31)

    private var jumpsPage: some View {
        PageScroll {
            if let t = technique {
                TileGrid(columns: 2) {
                    StatTile(title: "Sprünge", value: "\(t.totalJumps)", systemImage: "arrow.up.forward",
                             chart: .bars(t.days.map { Double($0.jumps.count) }))
                    StatTile(title: "Airtime gesamt", value: t.totalAirtime.formatted(.number.precision(.fractionLength(1))) + " s",
                             systemImage: "timer")
                    StatTile(title: "Längster", value: (t.longestJump?.value ?? 0).formatted(.number.precision(.fractionLength(1))) + " s",
                             systemImage: "airplane")
                    StatTile(title: "Höchster", value: (t.highestJump?.value ?? 0).formatted(.number.precision(.fractionLength(1))) + " m",
                             systemImage: "arrow.up.to.line")
                }
                VStack(alignment: .leading, spacing: Spacing.m) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Sprünge je Tag").appText(.eyebrow).foregroundStyle(Theme.textPrimary)
                        Spacer()
                        if t.totalJumps > 0 { SketchNote(text: "dein bester Tag!", arrow: false) }
                    }
                    JumpDotChart(days: t.days.map { .init(id: $0.id, date: $0.date, jumps: $0.jumps.count) }) { id in
                        path.append(id)
                    }
                }
                .card()
                if t.totalJumps == 0 {
                    Banner(text: String(localized: "Sprünge erkennt die App mit Bewegungssensoren (Profil „Ausgewogen“ mit Technik-Analyse, „Technik“ oder „Maximal“)."),
                           systemImage: "info.circle", tint: Theme.accentText)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            }
        }
    }
}

// MARK: - Trends

enum TrendMetric: String, CaseIterable, Hashable {
    case descent, topSpeed, lean, force

    var title: String {
        switch self {
        case .descent: String(localized: "Höhenmeter")
        case .topSpeed: String(localized: "Tempo")
        case .lean: String(localized: "Kurvenlage")
        case .force: String(localized: "G-Kraft")
        }
    }

    var needsMotion: Bool { self == .lean || self == .force }

    func value(_ d: TechniqueTotals.Day) -> Double? {
        switch self {
        case .descent: d.descent
        case .topSpeed: d.topSpeed * 3.6
        case .lean: d.averageLean
        case .force: d.maxG
        }
    }

    func format(_ v: Double) -> String {
        switch self {
        case .descent: Format.altitude(v)
        case .topSpeed: v.formatted(.number.precision(.fractionLength(1))) + " km/h"
        case .lean: v.formatted(.number.precision(.fractionLength(1))) + "°"
        case .force: v.formatted(.number.precision(.fractionLength(2))) + " G"
        }
    }
}

/// Wert je Skitag als Linie mit Punkten, gestrichelte Trendlinie und „↗ +16 %“.
private struct TrendCard: View {
    let metric: TrendMetric
    let days: [TechniqueTotals.Day]
    @State private var selected: Int?

    var body: some View {
        let points = days.enumerated().compactMap { i, d in metric.value(d).map { (i, d.date, $0) } }
        let values = points.map(\.2)
        let trend = TechniqueTotals.trend(values)
        let change = trend.flatMap { $0.start > 0 ? ($0.end - $0.start) / $0.start : nil }
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text(metric == .lean ? "Ø stärkste Kurvenlage je Tag" : metric == .force ? "Härtester Schwung je Tag" : metric == .topSpeed ? "Spitze je Tag" : "Bergab je Tag")
                .appText(.eyebrow).foregroundStyle(Theme.textSecondary)
            if let last = values.last {
                BigNumber(formatted: metric.format(selected.flatMap { i in points.first { $0.0 == i }?.2 } ?? last), style: .hero)
            }
            if let change {
                HStack(spacing: Spacing.s) {
                    StickerChip(text: (change >= 0 ? "+" : "") + (change * 100).formatted(.number.precision(.fractionLength(0))) + " %",
                                systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right",
                                fill: change >= 0 ? Theme.marker : Theme.cobaltSoft)
                    Text(change >= 0 ? "Trend nach oben über \(points.count) Tage" : "Trend nach unten über \(points.count) Tage")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            if points.count >= 2 {
                Chart {
                    ForEach(points, id: \.0) { i, _, v in
                        LineMark(x: .value("Tag", i), y: .value(metric.title, v))
                            .foregroundStyle(Theme.ink)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Tag", i), y: .value(metric.title, v))
                            .foregroundStyle(i == selected ? Theme.marker : Theme.cobalt)
                            .symbolSize(i == selected ? 160 : 60)
                    }
                    if let trend, let first = points.first?.0, let last = points.last?.0 {
                        LineMark(x: .value("Tag", first), y: .value("Trend", trend.start), series: .value("s", "trend"))
                            .foregroundStyle(Theme.cobaltDeep)
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 5]))
                        LineMark(x: .value("Tag", last), y: .value("Trend", trend.end), series: .value("s", "trend"))
                            .foregroundStyle(Theme.cobaltDeep)
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 5]))
                    }
                }
                .chartXAxis(.hidden)
                .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine().foregroundStyle(Theme.stroke); AxisValueLabel() } }
                .chartXSelection(value: $selected)
                .frame(height: 180)
                .sensoryFeedback(.selection, trigger: selected)
                HStack {
                    Text(points.first?.1.formatted(.dateTime.day().month(.abbreviated)) ?? "")
                    Spacer()
                    Text("– – Trend").foregroundStyle(Theme.cobaltDeep)
                    Spacer()
                    Text(points.last?.1.formatted(.dateTime.day().month(.abbreviated)) ?? "")
                }
                .font(.caption2.weight(.bold))
                .foregroundStyle(Theme.textTertiary)
            } else {
                Text("Für einen Trend braucht es mindestens zwei Skitage mit diesem Wert.")
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
            }
        }
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trends.card")
    }
}

/// Einordnung der G-Kraft wie bei Nieve: „Die meisten fahren 0,3–0,6 G, du liegst …“.
private struct ForceScale: View {
    let value: Double

    var body: some View {
        let maxG = 1.6
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("Kräfte").appText(.eyebrow).foregroundStyle(Theme.textSecondary)
            Text(value > 0.6 ? "Die meisten kommen auf 0,3–0,6 G. Du liegst darüber!"
                             : value >= 0.3 ? "Die meisten kommen auf 0,3–0,6 G. Du bist mittendrin."
                                            : "Die meisten kommen auf 0,3–0,6 G. Da geht noch was.")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.field).frame(height: 10)
                    Capsule().fill(Theme.cobaltSoft).frame(width: w * 0.3 / maxG, height: 10).offset(x: w * 0.3 / maxG)
                    Capsule().fill(Theme.marker.opacity(0.6)).frame(width: w * 0.4 / maxG, height: 10).offset(x: w * 1.2 / maxG)
                    VStack(spacing: 2) {
                        Text("Du").font(.caption.weight(.heavy)).foregroundStyle(Theme.ink)
                        Circle().fill(Theme.cobalt).frame(width: 16, height: 16)
                            .overlay(Circle().strokeBorder(Theme.outline, lineWidth: 2))
                    }
                    .offset(x: min(w - 16, w * min(value, maxG) / maxG - 8), y: -10)
                }
            }
            .frame(height: 30)
            HStack {
                Text("0 G"); Spacer(); Text("die meisten"); Spacer(); Text("Rennfahrer")
            }
            .font(.caption2.weight(.bold))
            .foregroundStyle(Theme.textTertiary)
        }
        .card()
    }
}

// MARK: - Rekord-Sticker

/// Großer Bestwert als Sticker mit Skizzen-Notiz, führt zum Tag.
private struct RecordSticker: View {
    let title: LocalizedStringKey
    let value: String
    let unit: String
    let note: LocalizedStringKey
    let best: TechniqueTotals.Best
    let systemImage: String
    var fill: Color

    var body: some View {
        NavigationLink(value: best.dayID) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                HStack {
                    Image(systemName: systemImage)
                        .font(.footnote.weight(.heavy))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(.white).overlay(Circle().strokeBorder(Theme.outline, lineWidth: 1.5)))
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundStyle(Theme.ink)
                }
                Text(title).appText(.eyebrow).foregroundStyle(Theme.ink.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.7)
                BigNumber(value: value, unit: unit, style: .metric)
                Text(note).font(.system(.footnote, design: .serif).italic().weight(.semibold)).foregroundStyle(Theme.ink)
                Text("Abfahrt \(best.run) · \(best.date.formatted(.dateTime.day().month(.abbreviated)))")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.ink.opacity(0.6))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: Spacing.m, radius: Radius.l, fill: fill)
        }
        .buttonStyle(.pressable)
    }
}

// MARK: - Kopf

/// Die Saison als Gebirge: die Reliefs der letzten Tage hintereinander, davor die Summen.
private struct SeasonHeader: View {
    let totals: SeasonTotals?
    let days: [SkiDayRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            ZStack(alignment: .topTrailing) {
                range
                    .frame(height: 70)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Spacing.l)
                StickerChip(text: totals.map { $0.days == 1 ? "1 Skitag" : "\($0.days) Skitage" } ?? "–", systemImage: "snowflake")
            }
            VStack(alignment: .leading, spacing: 0) {
                BigNumber(formatted: Format.altitude(totals?.descent ?? 0), style: .hero)
                Text("bergab diese Saison")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            TileGrid(columns: 3) {
                StatTile(title: "Abfahrten", value: "\(totals?.runs ?? 0)", systemImage: "figure.skiing.downhill",
                         chart: .dots(filled: min(totals?.runs ?? 0, 14), total: 14))
                    .accessibilityIdentifier("stats.runs")
                StatTile(title: "Lifte", value: "\(totals?.lifts ?? 0)", systemImage: "cablecar")
                StatTile(title: "Strecke", value: Format.distance(totals?.distance ?? 0), systemImage: "ruler")
            }
        }
        .card()
        .textCase(nil)
    }

    /// Bis zu sechs Tage als Kette hintereinander, der jüngste vorne und kräftig.
    private var range: some View {
        let recent = days.prefix(6).compactMap { totals?.reliefs[$0.id] }.filter { $0.count > 1 }
        return ZStack(alignment: .bottom) {
            ForEach(Array(recent.enumerated().reversed()), id: \.offset) { i, samples in
                DayRelief(samples: samples, lineWidth: i == 0 ? 2.5 : 1.2, filled: i == 0)
                    .opacity(i == 0 ? 1 : 0.4 - Double(i) * 0.05)
                    .padding(.top, CGFloat(i) * 4)
            }
        }
    }
}

// MARK: - Zeilen

private struct DayRow: View {
    let day: SkiDayRecord
    let relief: [DayRelief.Sample]

    private var locale: Locale { Locale(identifier: "de_AT") }

    var body: some View {
        HStack(spacing: Spacing.m) {
            VStack(spacing: -2) {
                Text(day.startDate.formatted(.dateTime.day()))
                    .font(.system(.title2, weight: .heavy).width(.expanded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.onAccent)
                Text(day.startDate.formatted(.dateTime.month(.abbreviated).locale(locale)))
                    .font(.caption2.weight(.bold))
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.onAccent)
            }
            .frame(width: 52, height: 52)
            .background(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).fill(Theme.cobalt)
                .overlay(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5)))
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(day.startDate.formatted(.dateTime.weekday(.wide).locale(locale)))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                    if day.mode == .walkingTest {
                        Text("Test beim Gehen").font(.caption.weight(.bold)).foregroundStyle(Theme.accentText)
                    }
                }
                Text("\(day.runCount) Abfahrten · \(Format.altitude(day.descent))")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(Format.speed(day.maxSpeed))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.accentText)
            }
            Spacer(minLength: Spacing.s)
            DayRelief(samples: relief, lineWidth: 1.8)
                .frame(width: 84, height: 40)
        }
        .padding(.vertical, Spacing.xs)
        .accessibilityElement(children: .combine)
    }
}

/// Ein Rekord als Liftticket: Abriss links mit Symbol, rechts Titel, Wert und Datum.
private struct RecordTicket: View {
    let entry: RecordBook.Entry

    private var title: String {
        switch entry.kind {
        case .topSpeed: "Höchstgeschwindigkeit"
        case .fastestRun: "Schnellste Abfahrt (Ø)"
        case .longestRun: "Längste Abfahrt"
        case .biggestRunDescent: "Meiste Höhenmeter in einer Abfahrt"
        case .mostDescentDay: "Meiste Höhenmeter an einem Tag"
        case .mostRunsDay: "Meiste Abfahrten an einem Tag"
        case .highestPoint: "Höchster Punkt"
        }
    }

    private var value: String {
        switch entry.kind {
        case .topSpeed, .fastestRun: Format.speed(entry.value)
        case .longestRun: Format.distance(entry.value)
        case .biggestRunDescent, .mostDescentDay, .highestPoint: Format.altitude(entry.value)
        case .mostRunsDay: "\(Int(entry.value))"
        }
    }

    private var icon: String {
        switch entry.kind {
        case .topSpeed: "gauge.with.dots.needle.67percent"
        case .fastestRun: "hare.fill"
        case .longestRun: "ruler.fill"
        case .biggestRunDescent, .mostDescentDay: "arrow.down.right"
        case .mostRunsDay: "figure.skiing.downhill"
        case .highestPoint: "mountain.2.fill"
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.cobalt)
                .frame(width: 64)
                .frame(maxHeight: .infinity)
                .background(Theme.cobaltSoft)
            Rectangle()
                .fill(.clear)
                .frame(width: 1)
                .overlay(Rectangle().stroke(Theme.ink.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                HStack(alignment: .firstTextBaseline) {
                    BigNumber(formatted: value, style: .metric)
                    Spacer()
                    Text(entry.date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "de_AT"))))
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.m)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.surfaceRaised)
        .clipShape(TicketShape(notchX: 64, radius: Radius.m), style: FillStyle(eoFill: true))
        .overlay(TicketShape(notchX: 64, radius: Radius.m).stroke(Theme.outline, lineWidth: 1.5))
    }
}

/// Rechteck mit abgerundeten Ecken und zwei halbrunden Kerben an der Abrisslinie.
private struct TicketShape: Shape {
    let notchX: CGFloat
    let radius: CGFloat
    var notch: CGFloat = 6

    func path(in rect: CGRect) -> Path {
        var p = Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
        p.addEllipse(in: CGRect(x: rect.minX + notchX - notch, y: rect.minY - notch, width: notch * 2, height: notch * 2))
        p.addEllipse(in: CGRect(x: rect.minX + notchX - notch, y: rect.maxY - notch, width: notch * 2, height: notch * 2))
        return p
    }
}

#Preview {
    HistoryView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
