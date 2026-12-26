import Charts
import SwiftData
import SwiftUI

/// Verlauf: alle Skitage eines Winters und was daraus folgt. „Tage“ (Winter-Gebirge und Liste) und
/// „Bestwerte“ (Rekorde, Technik, Trends, Sprünge, Abzeichen). Welcher Winter zählt, steht oben und lässt
/// sich dort wechseln, sobald es mehr als einen gibt.
struct HistoryView: View {
    typealias Page = AppRouter.HistoryPage

    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive }, sort: \SkiDayRecord.startDate, order: .reverse)
    private var allDays: [SkiDayRecord]
    @State private var totals: SeasonTotals?
    /// Über alle Winter, für die Abzeichen.
    @State private var overall: SeasonTotals?
    @State private var technique: TechniqueTotals?
    /// Tage, die nach Rückfrage gelöscht werden.
    @State private var pendingDelete: [SkiDayRecord] = []
    @State private var editMode: EditMode = .inactive
    @State private var path = NavigationPath()

    private var page: Page { environment.router.historyPage }
    private var seasons: [SkiSeason] { SkiSeason.all(in: allDays.map(\.startDate)) }
    /// Tage des gewählten Winters.
    private var days: [SkiDayRecord] {
        let seasons = seasons, filter = environment.router.season
        return allDays.filter { filter.includes($0.startDate, seasons: seasons) }
    }

    var body: some View {
        @Bindable var router = environment.router
        // Einmal je Zeichnen: Beides geht über alle Skitage.
        let seasons = seasons, days = days
        return NavigationStack(path: $path) {
            VStack(spacing: 0) {
                TabHeader(title: String(localized: "Verlauf"),
                          doodle: router.historyPage.doodle, page: $router.historyPage,
                          pages: [(.days, String(localized: "Tage"), "calendar"),
                                  (.best, String(localized: "Bestwerte"), "trophy.fill")],
                          identifier: "history.tabs") {
                    HStack(spacing: Spacing.s) {
                        if !days.isEmpty && page == .days {
                            Button {
                                withAnimation(Motion.enter) { editMode = editMode.isEditing ? .inactive : .active }
                            } label: {
                                Image(systemName: editMode.isEditing ? "checkmark" : "pencil")
                            }
                            .buttonStyle(RoundIconButtonStyle())
                            .accessibilityLabel(editMode.isEditing ? "Fertig" : "Bearbeiten")
                            .accessibilityIdentifier("history.edit")
                        }
                        SettingsButton(floating: true)
                    }
                }
                if !allDays.isEmpty {
                    SeasonPicker(seasons: seasons, selection: $router.season)
                        .padding(.horizontal, Spacing.l)
                        .padding(.vertical, Spacing.xs)
                }
                Group {
                    if allDays.isEmpty {
                        PlaceholderView(title: "Noch keine Skitage", systemImage: "calendar",
                                        message: "Starte unter „Heute“ deinen ersten Skitag. Danach siehst du hier jeden Tag, deine Summen, Rekorde und Trends.")
                    } else {
                        switch page {
                        case .days: daysPage(days, season: router.season.resolve(in: seasons))
                        case .best: bestPage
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
            .navigationDestination(for: SkiTrip.self) { trip in TripView(trip: trip, allDays: allDays) }
            .navigationDestination(for: UUID.self) { id in
                if let day = allDays.first(where: { $0.id == id }) { DayDetailView(day: day) }
            }
            .onChange(of: router.openDay, initial: true) { _, id in
                guard let id else { return }
                router.openDay = nil
                path = NavigationPath([id])
            }
            .task(id: days.map(\.id)) {
                let shown = await SeasonTotals.compute(days: days, environment: environment)
                let all = days.count == allDays.count ? shown : await SeasonTotals.compute(days: allDays, environment: environment)
                guard !Task.isCancelled else { return }
                totals = shown
                overall = all
                technique = await TechniqueTotals.compute(days: days, environment: environment)
            }
        }
    }

    // MARK: Tage

    private func daysPage(_ days: [SkiDayRecord], season: SkiSeason?) -> some View {
        // Urlaube des gewählten Winters; Tage im Testmodus zählen nicht.
        let trips = SkiTrip.all(in: days.filter { $0.mode == .ski }.map { ($0.id, $0.startDate) })
        let months = MonthGroup.groups(days) { $0.startDate }
        return List {
            Section {
            } header: {
                SeasonHeader(totals: totals, days: days, season: season).heroHeader()
            }
            if !trips.isEmpty {
                Section {
                    ForEach(trips) { trip in
                        NavigationLink(value: trip) { TripRow(trip: trip, days: days.filter { trip.dayIDs.contains($0.id) }) }
                            .accessibilityIdentifier("history.trip")
                    }
                } header: {
                    Text("Urlaube").appText(.eyebrow).foregroundStyle(Theme.textPrimary)
                }
                .themedRow()
            }
            ForEach(months) { month in
                Section {
                    ForEach(month.items) { day in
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
                    .onDelete { offsets in pendingDelete = offsets.map { month.items[$0] } }
                } header: {
                    HStack(alignment: .firstTextBaseline) {
                        Text(months.count == 1 ? String(localized: "Alle Skitage") : Self.monthTitle(month.id)).appText(.eyebrow).foregroundStyle(Theme.textPrimary)
                        Spacer()
                        // Bei nur einem Monat steht die Summe schon ganz oben
                        if months.count > 1 {
                            Text("\(month.items.count == 1 ? String(localized: "1 Skitag") : String(localized: "\(month.items.count) Skitage")) · \(Format.altitude(month.items.reduce(0) { $0 + ($1.mode == .ski ? $1.descent : 0) }))")
                                .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                .themedRow()
            }
        }
        // Ohne eigenen Hintergrund: Sein Verlauf begänne unter dem Kopf neu, das gäbe eine Kante.
        .scrollContentBackground(.hidden)
        .tint(Theme.cobalt)
        .accessibilityIdentifier("history.list")
        .environment(\.editMode, $editMode)
    }

    private static func monthTitle(_ date: Date) -> String {
        date.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "de_AT")))
    }

    // MARK: Bestwerte (P10, P31)

    @State private var trendMetric: TrendMetric = .descent

    private var bestPage: some View {
        PageScroll {
            if let totals, !totals.records.orderedEntries.isEmpty {
                SectionTitle(title: "Rekorde", systemImage: "trophy.fill")
                // Der erste Rekord groß, die anderen zu zweit nebeneinander
                let entries = totals.records.orderedEntries
                if let first = entries.first { record(first) { RecordTicket(entry: first) } }
                TileLayout(columns: 2, spacing: Spacing.m) {
                    ForEach(entries.dropFirst()) { entry in record(entry) { RecordTile(entry: entry) } }
                }
            } else if totals != nil {
                Text("Rekorde gibt es nach dem ersten Skitag. Testtage beim Gehen zählen nicht.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            if let t = technique {
                if t.hasTechnique {
                    SectionTitle(title: "Technik", systemImage: "bolt.fill")
                    TileLayout(columns: 2, spacing: Spacing.m) {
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
                if t.days.count >= 2 {
                    SectionTitle(title: "Trend", systemImage: "chart.line.uptrend.xyaxis")
                    GroupPicker(selection: $trendMetric, options: TrendMetric.allCases
                        .filter { t.hasTechnique || !$0.needsMotion }
                        .map { ($0, $0.title) })
                        .accessibilityIdentifier("trends.metric")
                    TrendCard(metric: trendMetric, days: t.days)
                    if trendMetric == .force, let g = t.days.compactMap(\.maxG).max() { ForceScale(value: g) }
                }
                // Ohne Sprünge kein leeres Diagramm
                if t.totalJumps > 0 {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Sprünge je Tag").appText(.eyebrow).foregroundStyle(Theme.textPrimary)
                            Spacer()
                            Text("\(t.totalJumps) Sprünge · \(t.totalAirtime.formatted(.number.precision(.fractionLength(1)))) s in der Luft")
                                .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.textSecondary)
                        }
                        JumpDotChart(days: t.days.map { .init(id: $0.id, date: $0.date, jumps: $0.jumps.count) }) { id in
                            path.append(id)
                        }
                    }
                    .card()
                    .accessibilityIdentifier("history.jumps")
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            }
            BadgesSection(collection: overall?.collection, technique: technique, totals: overall)
        }
    }

    private func record(_ entry: RecordBook.Entry, @ViewBuilder label: () -> some View) -> some View {
        NavigationLink(value: entry.dayID, label: label)
            .buttonStyle(.pressable)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("stats.record.\(entry.kind.rawValue)")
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
                    .foregroundStyle(Theme.ink.opacity(0.75))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .card(padding: Spacing.m, radius: Radius.l, fill: fill)
        }
        .buttonStyle(.pressable)
    }
}

// MARK: - Kopf

/// „Winter 2026/27“: bei mehreren Wintern ein Menü zum Wechseln, sonst nur der Name.
struct SeasonPicker: View {
    let seasons: [SkiSeason]
    @Binding var selection: SeasonFilter

    private var title: String {
        selection.resolve(in: seasons).map { String(localized: "Winter \($0.name)") } ?? String(localized: "Alle Winter")
    }

    var body: some View {
        HStack {
            if seasons.count > 1 {
                Menu {
                    ForEach(seasons) { season in
                        Button { selection = .season(season) } label: {
                            if selection.resolve(in: seasons) == season { Label("Winter \(season.name)", systemImage: "checkmark") }
                            else { Text("Winter \(season.name)") }
                        }
                    }
                    Divider()
                    Button { selection = .all } label: {
                        if selection == .all { Label("Alle Winter", systemImage: "checkmark") } else { Text("Alle Winter") }
                    }
                } label: {
                    HStack(spacing: Spacing.xs) {
                        Text(title)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.bold))
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.accentText)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Winter wählen, \(title)")
            } else {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityIdentifier("history.season")
    }
}

/// Der Winter als Gebirge: die Reliefs der letzten Tage hintereinander, davor die Summen.
private struct SeasonHeader: View {
    let totals: SeasonTotals?
    let days: [SkiDayRecord]
    /// nil = alle Winter zusammen
    let season: SkiSeason?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            range
                .frame(height: 70)
                .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 0) {
                BigNumber(formatted: Format.altitude(totals?.descent ?? 0), style: .hero, color: Theme.onAccent, unitColor: Theme.onAccent)
                HStack(spacing: Spacing.s) {
                    Text(season.map { "bergab im Winter \($0.name)" } ?? "bergab in allen Wintern")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.onAccent)
                    Spacer(minLength: 0)
                    StickerChip(text: totals.map { $0.days == 1 ? "1 Skitag" : "\($0.days) Skitage" } ?? "–", systemImage: "snowflake")
                }
            }
            TileGrid(columns: 3, tinted: false) {
                StatTile(title: "Abfahrten", value: "\(totals?.runs ?? 0)", systemImage: "figure.skiing.downhill")
                    .accessibilityIdentifier("stats.runs")
                StatTile(title: "Lifte", value: "\(totals?.lifts ?? 0)", systemImage: "cablecar")
                StatTile(title: "Strecke", value: Format.distance(totals?.distance ?? 0), systemImage: "ruler")
            }
        }
        .card(fill: Theme.violet)
        .textCase(nil)
    }

    /// Bis zu sechs Tage als Kette hintereinander, der jüngste vorne und kräftig.
    private var range: some View {
        let recent = days.prefix(6).compactMap { totals?.reliefs[$0.id] }.filter { $0.count > 1 }
        return ZStack(alignment: .bottom) {
            ForEach(Array(recent.enumerated().reversed()), id: \.offset) { i, samples in
                DayRelief(samples: samples, lineWidth: i == 0 ? 2.5 : 1.2, filled: i == 0, onRed: true)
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
            .background(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).fill(Theme.gradient(Theme.cobalt))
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
                Text("\(Format.runs(day.runCount)) · \(Format.altitude(day.descent))")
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

extension RecordBook.Entry.Kind {
    var title: String {
        switch self {
        case .topSpeed: "Höchsttempo"
        case .fastestRun: "Schnellste Abfahrt (Ø)"
        case .longestRun: "Längste Abfahrt"
        case .biggestRunDescent: "Höhenmeter in einer Abfahrt"
        case .mostDescentDay: "Höhenmeter an einem Tag"
        case .mostRunsDay: "Abfahrten an einem Tag"
        case .highestPoint: "Höchster Punkt"
        }
    }
}

extension RecordBook.Entry {
    var formattedValue: String {
        switch kind {
        case .topSpeed, .fastestRun: Format.speed(value)
        case .longestRun: Format.distance(value)
        case .biggestRunDescent, .mostDescentDay, .highestPoint: Format.altitude(value)
        case .mostRunsDay: "\(Int(value))"
        }
    }
}

extension RecordBook.Entry.Kind {
    var systemImage: String {
        switch self {
        case .topSpeed: "gauge.with.dots.needle.67percent"
        case .fastestRun: "hare.fill"
        case .longestRun: "ruler.fill"
        case .biggestRunDescent, .mostDescentDay: "arrow.down.right"
        case .mostRunsDay: "figure.skiing.downhill"
        case .highestPoint: "mountain.2.fill"
        }
    }
}

/// Ein Rekord als halbe Kachel.
struct RecordTile: View {
    let entry: RecordBook.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack {
                IconBadge(systemImage: entry.kind.systemImage, tint: Theme.accent, size: 28)
                Spacer()
                Text(entry.date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "de_AT"))))
                    .font(.caption.weight(.bold)).monospacedDigit().foregroundStyle(Theme.textTertiary)
            }
            BigNumber(formatted: entry.formattedValue, style: .metricSmall)
            Text(entry.kind.title).font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                .lineLimit(2).multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card(padding: Spacing.m)
    }
}

/// Ein Rekord als Liftticket: Abriss links mit Symbol, rechts Titel, Wert und Datum.
struct RecordTicket: View {
    let entry: RecordBook.Entry

    private var title: String { entry.kind.title }
    private var value: String { entry.formattedValue }

    private var icon: String { entry.kind.systemImage }

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 64)
                .frame(maxHeight: .infinity)
                .background(Theme.gradient(Theme.violet))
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
