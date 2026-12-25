import SwiftUI

/// Die bisherigen Fahrten der laufenden Aufnahme, aufgebaut wie ein Tag im Verlauf: Kennzahlen,
/// Tagesablauf, Abfahrten/Liftfahrten mit Detail (Heatmap, Profil, Technik). Die Aufnahme läuft
/// dabei weiter; ausgewertet wird beim Öffnen und auf Wunsch neu (nicht laufend, Akku).
struct LiveDayView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var data: TrackData?
    @State private var isAnalyzing = false
    @State private var selection: MapSelection?

    private var tracking: TrackingService { environment.tracking }

    var body: some View {
        PageScroll {
            if let day = tracking.activeDay ?? lastDay, let data {
                content(day, data, DaySummary(segments: data.segments))
            } else if isAnalyzing || tracking.isRecording {
                ProgressView("Fahrten werden ausgewertet …").frame(maxWidth: .infinity, minHeight: 200)
            } else {
                Text("Keine laufende Aufnahme").foregroundStyle(Theme.textSecondary)
            }
        }
        .background { AppBackground() }
        .navigationTitle("Bisherige Fahrten")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("live.day")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await analyze() }
                } label: {
                    Label("Aktualisieren", systemImage: "arrow.clockwise")
                }
                .disabled(isAnalyzing || !tracking.isRecording)
                .accessibilityIdentifier("live.refresh")
            }
        }
        .refreshable { await analyze() }
        .sheet(item: $selection) { item in
            if let resort = environment.resort(id: data?.resortID) ?? environment.defaultResort {
                ElementDetailSheet(resort: resort, selection: item).presentationDetents([.medium, .large])
            }
        }
        .task { if data == nil { await analyze() } }
    }

    /// Der Tag bleibt sichtbar, falls die Aufnahme beendet wird, während die Ansicht offen ist.
    @State private var lastDay: SkiDayRecord?

    private func analyze() async {
        guard !isAnalyzing else { return }
        isAnalyzing = true
        defer { isAnalyzing = false }
        if let result = await tracking.analyzeLiveDay() {
            data = result
            lastDay = tracking.activeDay
        }
    }

    @ViewBuilder
    private func content(_ day: SkiDayRecord, _ data: TrackData, _ summary: DaySummary) -> some View {
        let resort = environment.resort(id: data.resortID) ?? environment.defaultResort
        let m = tracking.metrics
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: 0) {
                BigNumber(formatted: Format.altitude(tracking.skiDescent), style: .hero)
                Text("bergab seit \(day.startDate.formatted(date: .omitted, time: .shortened))")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            }
            TileGrid(columns: 2) {
                StatTile(title: "Abfahrten", value: "\(summary.runs.count)")
                    .accessibilityIdentifier("live.runCount")
                StatTile(title: "Lifte", value: "\(summary.lifts.count)")
                StatTile(title: "Spitze", value: Format.speed(tracking.topSpeed))
                StatTile(title: "Strecke", value: Format.distance(m.distance))
            }
            NavigationLink {
                DayMapView(day: day, data: data)
            } label: {
                Label("Auf der Karte zeigen", systemImage: "map")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .card()
        if !data.segments.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Wie die Zeit verging").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                SegmentTimeline(segments: data.segments)
                SegmentLegend(kinds: SegmentKind.allCases.filter { summary.time($0) > 0 })
            }
            .card()
        }
        DayRunsCards(day: day, segments: data.segments, summary: summary, resort: resort, data: data, onSelect: { selection = $0 })
        if let asOf = data.asOf {
            Text("Stand \(asOf.formatted(date: .omitted, time: .shortened)). Zum Aktualisieren nach unten ziehen. Die Aufnahme läuft weiter.")
                .font(.footnote).foregroundStyle(Theme.textSecondary)
        }
    }
}

/// Karte auf „Heute“ während der Aufnahme: letzte Abfahrt und Link zu allen bisherigen Fahrten.
struct LiveRunsCard: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let summary = environment.tracking.summary
        NavigationLink {
            LiveDayView()
        } label: {
            HStack(spacing: Spacing.m) {
                IconBadge(systemImage: "list.bullet", size: 36)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text("Bisherige Fahrten").appText(.headline).foregroundStyle(Theme.textPrimary)
                    if let last = summary.runs.last {
                        Text("Letzte Abfahrt \(last.start.formatted(date: .omitted, time: .shortened)) · \(Format.distance(last.distance)) · \(Format.speed(last.maxSpeed))")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    } else {
                        Text("Noch keine Abfahrt erkannt").font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textTertiary)
            }
            .insetPanel(padding: Spacing.m)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today.liveRuns")
    }
}

#Preview {
    NavigationStack { LiveDayView() }
        .environment(AppEnvironment.preview)
}
