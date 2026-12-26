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
                if !allDays.isEmpty, page == .best {   // auf „Tage“ steht er im Kopf der Plakatwand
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
                        case .days: daysPage(days, seasons: seasons)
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

    private func daysPage(_ days: [SkiDayRecord], seasons: [SkiSeason]) -> some View {
        // Urlaube des gewählten Winters; Tage im Testmodus zählen nicht.
        let trips = SkiTrip.all(in: days.filter { $0.mode == .ski }.map { ($0.id, $0.startDate) })
        let months = MonthGroup.groups(days) { $0.startDate }
        let looks = PosterLooks.all(days)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: Spacing.xl) {
                SeasonHeader(totals: totals, days: days, seasons: seasons, selection: Bindable(environment.router).season)
                ForEach(months) { month in
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        // Bei nur einem Monat steht alles schon ganz oben
                        if months.count > 1 {
                            HStack(alignment: .firstTextBaseline) {
                                Text(Self.monthTitle(month.id)).font(.title3.weight(.heavy))
                                Spacer()
                                Text(Format.altitude(month.items.reduce(0) { $0 + ($1.mode == .ski ? $1.descent : 0) }))
                                    .font(.body.weight(.semibold)).monospacedDigit()
                            }
                            .foregroundStyle(Theme.textPrimary)
                            .accessibilityElement(children: .combine)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9, alignment: .top), count: 3), spacing: Spacing.l) {
                            ForEach(month.items) { day in posterCell(day, look: looks[day.id]) }
                        }
                    }
                }
                if !trips.isEmpty {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        Text("Urlaube").font(.title3.weight(.heavy)).foregroundStyle(Theme.textPrimary)
                        ForEach(trips) { trip in
                            NavigationLink(value: trip) {
                                TripRow(trip: trip, days: days.filter { trip.dayIDs.contains($0.id) })
                                    .card(padding: Spacing.m, raised: true)
                            }
                            .buttonStyle(.pressable)
                            .accessibilityIdentifier("history.trip")
                        }
                    }
                }
            }
            .padding(Spacing.l)
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("history.list")
    }

    /// Im Bearbeiten-Modus löscht ein Tipp (nach Rückfrage), sonst öffnet er den Tag. Gedrückt halten geht immer.
    @ViewBuilder
    private func posterCell(_ day: SkiDayRecord, look: DayPoster.Look?) -> some View {
        let cell = PosterCell(day: day, look: look ?? .init(motif: .firs, height: 0.5, index: 0), isEditing: editMode.isEditing)
        if editMode.isEditing {
            Button { pendingDelete = [day] } label: { cell }
                .buttonStyle(.pressable)
                .accessibilityLabel("\(PosterText.date(day.startDate)) löschen")
                .accessibilityIdentifier("history.delete")
        } else {
            NavigationLink(value: day.id) { cell }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("history.day")
                .contextMenu {
                    Button("Skitag löschen", systemImage: "trash", role: .destructive) { pendingDelete = [day] }
                }
        }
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
                    Rectangle().fill(Theme.field).frame(height: 10)
                    Rectangle().fill(Theme.cobaltSoft).frame(width: w * 0.3 / maxG, height: 10).offset(x: w * 0.3 / maxG)
                    Rectangle().fill(Theme.marker.opacity(0.6)).frame(width: w * 0.4 / maxG, height: 10).offset(x: w * 1.2 / maxG)
                    VStack(spacing: 2) {
                        Text("Du").font(.caption.weight(.heavy)).foregroundStyle(Theme.ink)
                        Rectangle().fill(Theme.cobalt).frame(width: 16, height: 16)
                            .overlay(Rectangle().strokeBorder(Theme.outline, lineWidth: 2))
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
                        .background(Rectangle().fill(.white).overlay(Rectangle().strokeBorder(Theme.outline, lineWidth: 1.5)))
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundStyle(Theme.ink)
                }
                Text(title).appText(.eyebrow).foregroundStyle(Theme.ink.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.7)
                BigNumber(value: value, unit: unit, style: .metric)
                Text(note).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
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
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.accentText)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Winter wählen, \(title)")
            } else {
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(Theme.textPrimary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityIdentifier("history.season")
    }
}

/// „Neun Plakate“: wie viele Skitage der Winter hat, darunter die Summen in einer Zeile und drei Werte.
private struct SeasonHeader: View {
    let totals: SeasonTotals?
    let days: [SkiDayRecord]
    let seasons: [SkiSeason]
    @Binding var selection: SeasonFilter

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: 0) {
                Text(PosterText.count(days.count)).appText(.display)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                HStack(alignment: .firstTextBaseline) {
                    SeasonPicker(seasons: seasons, selection: $selection).padding(.trailing, Spacing.m)
                    Text("\(Format.altitude(totals?.descent ?? 0)) bergab").monospacedDigit().foregroundStyle(Theme.redDeep)
                }
                .font(.title3.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.7)
            }
            HStack(alignment: .top, spacing: Spacing.m) {
                FigureLabel(value: "\(totals?.runs ?? 0)", title: "Abfahrten").accessibilityIdentifier("stats.runs")
                FigureLabel(value: "\(totals?.lifts ?? 0)", title: "Lifte")
                FigureLabel(value: Format.distance(totals?.distance ?? 0), title: "Strecke")
            }
        }
    }
}

// MARK: - Plakat je Skitag

/// Welches Motiv ein Tag bekommt: der höchste Tag die Sonne, der schnellste die Skier, der mit den meisten Abfahrten die Gondel,
/// der erste des Winters den roten Hang. Die übrigen wechseln sich ab.
enum PosterLooks {
    static func all(_ days: [SkiDayRecord]) -> [UUID: DayPoster.Look] {
        let sorted = days.sorted { $0.startDate < $1.startDate }, skiing = sorted.filter { $0.mode == .ski }
        let best = max(skiing.map(\.descent).max() ?? 1, 1)
        var special: [UUID: DayPoster.Motif] = [:]
        if skiing.count > 1 {
            if let d = skiing.max(by: { $0.descent < $1.descent }) { special[d.id] = .sun }
            if let d = skiing.filter({ special[$0.id] == nil }).max(by: { $0.maxSpeed < $1.maxSpeed }) { special[d.id] = .skis }
            if let d = skiing.filter({ special[$0.id] == nil }).max(by: { $0.runCount < $1.runCount }) { special[d.id] = .gondola }
        }
        if let d = skiing.first(where: { special[$0.id] == nil }) { special[d.id] = .hill }
        let rest: [DayPoster.Motif] = [.firs, .hut, .moon, .gondola, .firs]
        return Dictionary(uniqueKeysWithValues: sorted.enumerated().map { i, d in
            (d.id, .init(motif: special[d.id] ?? rest[i % rest.count], height: min(max(d.descent / best, 0), 1), index: i))
        })
    }
}

private struct PosterCell: View {
    let day: SkiDayRecord
    let look: DayPoster.Look
    let isEditing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            DayPoster(look: look)
                .aspectRatio(120 / 150, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if isEditing {
                        Image(systemName: "trash.fill").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                            .frame(width: 34, height: 34).background(Theme.night)
                    }
                }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 2) { date; Spacer(minLength: 2); height }
                VStack(alignment: .leading, spacing: 0) { date; height }
            }
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.startDate.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "de_AT"))))
        .accessibilityValue("\(Format.runs(day.runCount)), \(Format.altitude(day.descent)) bergab, \(Format.speed(day.maxSpeed))")
    }

    private var date: some View {
        Text(day.startDate.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "de_AT")))).font(.subheadline.weight(.medium))
    }

    /// Ohne Einheit, sonst passt es nicht neben das Datum; Höhenmeter stehen oben im Kopf erklärt.
    private var height: some View {
        Text(day.mode == .walkingTest ? String(localized: "Test") : Int(day.descent.rounded()).formatted(.number.locale(Locale(identifier: "de_DE"))))
            .font(.subheadline.weight(.heavy)).monospacedDigit()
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

/// Der wichtigste Rekord: links rot das Symbol, rechts Titel, Wert und Datum.
struct RecordTicket: View {
    let entry: RecordBook.Entry

    private var title: String { entry.kind.title }
    private var value: String { entry.formattedValue }

    private var icon: String { entry.kind.systemImage }

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 64)
                .frame(maxHeight: .infinity)
                .background(Theme.red)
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
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.night).frame(height: Sticker.bar) }   // antippbar
    }
}

#Preview {
    HistoryView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
