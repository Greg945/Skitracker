import SwiftData
import SwiftUI

/// Statistik über alle Skitage: Summen, welche Pisten und Lifte wie oft, Bestwerte.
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
        var maxSpeed = 0.0
        var longestRun = 0.0
        var pistes: [String: Int] = [:]
        var liftCounts: [String: Int] = [:]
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
            Section("Bestwerte") {
                LabeledContent("Höchstgeschwindigkeit", value: Format.speed(t.maxSpeed))
                LabeledContent("Längste Abfahrt", value: Format.distance(t.longestRun))
            }
            if let resort, !t.pistes.isEmpty {
                Section {
                    ForEach(t.pistes.sorted { ($1.value, $0.key) < ($0.value, $1.key) }, id: \.key) { key, count in
                        ElementCountRow(title: resort.title(forGroup: key),
                                        color: resort.piste(forGroup: key)?.difficulty.mapColor ?? .gray, count: count)
                    }
                } header: {
                    Text("Pisten (\(t.pistes.count) verschiedene)")
                }
            }
            if let resort, !t.liftCounts.isEmpty {
                Section("Lifte (\(t.liftCounts.count) verschiedene)") {
                    ForEach(t.liftCounts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }, id: \.key) { key, count in
                        ElementCountRow(title: resort.title(forGroup: key), color: .black, count: count, icon: "cablecar")
                    }
                }
            }
        }
    }

    private func compute() -> Totals {
        var t = Totals()
        for day in days {
            let summary = DaySummary(segments: environment.repository.segments(of: day))
            t.days += 1
            t.runs += summary.runs.count
            t.lifts += summary.lifts.count
            t.distance += day.distance
            t.descent += day.descent
            t.maxSpeed = max(t.maxSpeed, day.maxSpeed)
            t.longestRun = max(t.longestRun, summary.longestRun?.distance ?? 0)
            t.pistes.merge(summary.pisteCounts, uniquingKeysWith: +)
            t.liftCounts.merge(summary.liftCounts, uniquingKeysWith: +)
        }
        return t
    }
}

#Preview {
    StatsView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
