import SwiftData
import SwiftUI

/// Statistik über alle Skitage: Summen, Rekorde, Pisten-Sammlung, welche Pisten und Lifte wie oft.
struct StatsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive }, sort: \SkiDayRecord.startDate, order: .reverse)
    private var days: [SkiDayRecord]
    @State private var totals: Totals?

    struct Totals {
        var days = 0
        var runs = 0
        var lifts = 0
        var distance = 0.0
        var descent = 0.0
        var records = RecordBook(days: [])
        var collection: PisteCollection?
        var waits = WaitTimes(days: [])
    }

    var body: some View {
        NavigationStack {
            Group {
                if days.isEmpty {
                    PlaceholderView(title: "Noch keine Statistik", systemImage: "chart.bar",
                                    message: "Nach deinem ersten Skitag siehst du hier, welche Pisten du wie oft gefahren bist.")
                } else if let totals {
                    list(totals)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Statistik")
            .navigationDestination(for: UUID.self) { id in
                if let day = days.first(where: { $0.id == id }) { DayDetailView(day: day) }
            }
            .task(id: days.map(\.id)) { totals = compute() }
        }
    }

    private func list(_ t: Totals) -> some View {
        let resort = environment.defaultResort
        return List {
            Section("Gesamt") {
                LabeledContent("Skitage", value: "\(t.days)")
                LabeledContent("Abfahrten", value: "\(t.runs)")
                    .accessibilityIdentifier("stats.runs")
                LabeledContent("Liftfahrten", value: "\(t.lifts)")
                LabeledContent("Strecke", value: Format.distance(t.distance))
                LabeledContent("Höhenmeter bergab", value: Format.altitude(t.descent))
            }
            if !t.records.orderedEntries.isEmpty {
                Section("Rekorde") {
                    ForEach(t.records.orderedEntries) { entry in
                        NavigationLink(value: entry.dayID) { RecordRow(entry: entry) }
                            .accessibilityIdentifier("stats.record.\(entry.kind.rawValue)")
                    }
                }
            }
            if let collection = t.collection {
                Section {
                    NavigationLink {
                        PisteCollectionView(collection: collection, records: t.records)
                    } label: {
                        CollectionSummaryRow(collection: collection)
                    }
                    .accessibilityIdentifier("stats.collection")
                }
            }
            if t.waits.liftRides > 0, let resort {
                Section {
                    NavigationLink {
                        WaitTimesView(waits: t.waits, resort: resort)
                    } label: {
                        LabeledContent {
                            Text(Format.duration(t.waits.total))
                        } label: {
                            Label("Wartezeiten an Liften", systemImage: "hourglass")
                        }
                    }
                    .accessibilityIdentifier("stats.waits")
                }
            }
            if let resort, !t.records.pistes.isEmpty {
                Section {
                    ForEach(t.records.pistes.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }, id: \.key) { key, best in
                        ElementCountRow(title: resort.title(forGroup: key),
                                        color: resort.piste(forGroup: key)?.difficulty.mapColor ?? .gray, count: best.count)
                    }
                } header: {
                    Text("Pisten (\(t.records.pistes.count) verschiedene)")
                }
            }
            if let resort, !t.records.lifts.isEmpty {
                Section("Lifte (\(t.records.lifts.count) verschiedene)") {
                    ForEach(t.records.lifts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }, id: \.key) { key, count in
                        ElementCountRow(title: resort.title(forGroup: key), color: .black, count: count, icon: "cablecar")
                    }
                }
            }
        }
    }

    private func compute() -> Totals {
        var t = Totals()
        var inputs: [RecordBook.DayInput] = []
        for day in days {
            let segments = environment.repository.segments(of: day)
            let summary = DaySummary(segments: segments)
            t.days += 1
            t.runs += summary.runs.count
            t.lifts += summary.lifts.count
            t.distance += day.distance
            t.descent += day.descent
            inputs.append(.init(id: day.id, date: day.startDate, segments: segments, maxAltitude: day.maxAltitude))
        }
        t.records = RecordBook(days: inputs)
        t.waits = WaitTimes(days: inputs)
        if let resort = environment.defaultResort { t.collection = PisteCollection(resort: resort, records: t.records) }
        return t
    }
}

/// Eine Zeile „Rekord: Wert, Datum“.
private struct RecordRow: View {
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
        case .topSpeed: "bolt.fill"
        case .fastestRun: "hare.fill"
        case .longestRun: "ruler"
        case .biggestRunDescent, .mostDescentDay: "arrow.down.right"
        case .mostRunsDay: "figure.skiing.downhill"
        case .highestPoint: "mountain.2.fill"
        }
    }

    var body: some View {
        LabeledContent {
            VStack(alignment: .trailing, spacing: 2) {
                Text(value).monospacedDigit().foregroundStyle(.primary)
                Text(entry.date.formatted(date: .abbreviated, time: .omitted)).font(.caption2)
            }
        } label: {
            Label(title, systemImage: icon)
        }
    }
}

private struct CollectionSummaryRow: View {
    let collection: PisteCollection

    var body: some View {
        HStack(spacing: 14) {
            ProgressRing(progress: collection.progress, lineWidth: 6)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("Pisten-Sammlung").font(.headline)
                Text("\(collection.drivenCount) von \(collection.items.count) Pisten · \(collection.badges.filter(\.achieved).count) Abzeichen")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    StatsView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
