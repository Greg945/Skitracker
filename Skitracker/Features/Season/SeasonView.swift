import SwiftData
import SwiftUI

/// Saison: alle Skitage und die Rekorde. Oben die Saison als Gebirge aus deinen Tagesreliefs mit den
/// Summen, darunter umschaltbar die Tage (je mit eigenem Relief) oder die Rekorde als Lifttickets.
struct SeasonView: View {
    enum Page: Hashable { case days, records }

    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive }, sort: \SkiDayRecord.startDate, order: .reverse)
    private var days: [SkiDayRecord]
    @State private var totals: SeasonTotals?
    @State private var page: Page = .days
    /// Tage, die nach Rückfrage gelöscht werden.
    @State private var pendingDelete: [SkiDayRecord] = []
    @State private var editMode: EditMode = .inactive

    var body: some View {
        NavigationStack {
            Group {
                if days.isEmpty {
                    PlaceholderView(title: "Noch keine Skitage", systemImage: "calendar",
                                    message: "Starte unter „Heute“ deinen ersten Skitag. Danach siehst du hier jeden Tag, deine Summen und Rekorde.")
                } else {
                    list
                }
            }
            .navigationTitle("Saison")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SettingsButton() }
                if !days.isEmpty && page == .days {
                    ToolbarItem(placement: .primaryAction) {
                        Button(editMode.isEditing ? "Fertig" : "Bearbeiten") {
                            withAnimation(Motion.enter) { editMode = editMode.isEditing ? .inactive : .active }
                        }
                        .accessibilityIdentifier("history.edit")
                    }
                }
            }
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
            .task(id: days.map(\.id)) { totals = SeasonTotals.compute(days: days, environment: environment) }
        }
    }

    private var list: some View {
        List {
            Section {
            } header: {
                SeasonHeader(totals: totals, days: days).heroHeader()
            }
            Section {
                GroupPicker(selection: $page, options: [(.days, "Skitage"), (.records, "Rekorde")])
                    .accessibilityIdentifier("season.page")
                    .bareRow()
            }
            switch page {
            case .days: daysSection
            case .records: recordsSection
            }
        }
        .appScreen()
        .accessibilityIdentifier("history.list")
        .environment(\.editMode, $editMode)
    }

    private var daysSection: some View {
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
        }
        .themedRow()
    }

    @ViewBuilder
    private var recordsSection: some View {
        if let totals, !totals.records.orderedEntries.isEmpty {
            Section {
                ForEach(totals.records.orderedEntries) { entry in
                    ZStack {
                        NavigationLink(value: entry.dayID) { EmptyView() }.opacity(0)
                        RecordTicket(entry: entry)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("stats.record.\(entry.kind.rawValue)")
                    .bareRow()
                }
            }
        } else {
            Section {
                Text("Rekorde gibt es nach dem ersten Skitag (Testtage beim Gehen zählen nicht)")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .bareRow()
            }
        }
    }
}

// MARK: - Kopf

/// Die Saison als Gebirge: die Reliefs der letzten Tage hintereinander, davor die Summen.
private struct SeasonHeader: View {
    let totals: SeasonTotals?
    let days: [SkiDayRecord]

    private var seasonTitle: String {
        guard let first = days.first?.startDate else { return String(localized: "Saison") }
        let c = Calendar.current.dateComponents([.year, .month], from: first)
        let y = c.year ?? 2026, startYear = (c.month ?? 1) >= 7 ? y : y - 1
        return String(localized: "Winter \(String(startYear))/\(String((startYear + 1) % 100))")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                range
                    .frame(height: 64)
                    .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(seasonTitle).font(.subheadline).foregroundStyle(Theme.textSecondary)
                    Text(Format.altitude(totals?.descent ?? 0))
                        .appText(.hero)
                        .foregroundStyle(Theme.textPrimary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(totals.map { $0.days == 1 ? "bergab an 1 Skitag" : "bergab an \($0.days) Skitagen" } ?? " ")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            HStack(spacing: Spacing.m) {
                FigureLabel(value: "\(totals?.runs ?? 0)", title: "Abfahrten")
                    .accessibilityIdentifier("stats.runs")
                FigureLabel(value: "\(totals?.lifts ?? 0)", title: "Liftfahrten")
                FigureLabel(value: Format.distance(totals?.distance ?? 0), title: "Strecke")
            }
            .insetPanel(padding: Spacing.m)
        }
        .textCase(nil)
    }

    /// Bis zu sechs Tage als Kette hintereinander, der jüngste vorne und kräftig.
    private var range: some View {
        let recent = days.prefix(6).compactMap { totals?.reliefs[$0.id] }.filter { $0.count > 1 }
        return ZStack(alignment: .bottom) {
            ForEach(Array(recent.enumerated().reversed()), id: \.offset) { i, samples in
                DayRelief(samples: samples, lineWidth: i == 0 ? 2 : 1, filled: i == 0)
                    .opacity(i == 0 ? 0.9 : 0.35 - Double(i) * 0.04)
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
            VStack(spacing: 0) {
                Text(day.startDate.formatted(.dateTime.day()))
                    .font(.system(.title, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                Text(day.startDate.formatted(.dateTime.month(.abbreviated).locale(locale)))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(width: 44)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(day.startDate.formatted(.dateTime.weekday(.wide).locale(locale)))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                    if day.mode == .walkingTest {
                        Text("Test beim Gehen").font(.caption).foregroundStyle(Theme.accent)
                    }
                }
                Text("\(day.runCount) Abfahrten · \(Format.altitude(day.descent)) · \(Format.speed(day.maxSpeed))")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: Spacing.s)
            DayRelief(samples: relief, lineWidth: 1.5)
                .frame(width: 88, height: 36)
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
        case .fastestRun: "hare"
        case .longestRun: "ruler"
        case .biggestRunDescent, .mostDescentDay: "arrow.down.right"
        case .mostRunsDay: "figure.skiing.downhill"
        case .highestPoint: "mountain.2"
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.record)
                .frame(width: 64)
                .frame(maxHeight: .infinity)
                .background(Theme.record.opacity(0.10))
            // Perforation
            Rectangle()
                .fill(.clear)
                .frame(width: 1)
                .overlay(Rectangle().stroke(Theme.stroke, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                HStack(alignment: .firstTextBaseline) {
                    Text(value)
                        .appText(.metric)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(entry.date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "de_AT"))))
                        .font(.caption)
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
        .shadow(color: Theme.shadow, radius: 8, y: 4)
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
    SeasonView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
