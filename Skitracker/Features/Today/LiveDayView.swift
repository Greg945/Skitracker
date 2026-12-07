import SwiftUI

/// Die bisherigen Fahrten der laufenden Aufnahme, aufgebaut wie ein Tag im Verlauf: Kennzahlen,
/// Tagesablauf, Abfahrten/Liftfahrten mit Detail (Heatmap, Profil, Technik). Die Aufnahme läuft
/// dabei weiter; ausgewertet wird beim Öffnen und auf Wunsch neu (nicht laufend, Akku).
struct LiveDayView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var data: TrackData?
    @State private var isAnalyzing = false

    private var tracking: TrackingService { environment.tracking }

    var body: some View {
        List {
            Group {
                if let day = tracking.activeDay ?? lastDay, let data {
                    content(day, data, DaySummary(segments: data.segments))
                } else if isAnalyzing || tracking.isRecording {
                    ProgressView("Fahrten werden ausgewertet …")
                        .frame(maxWidth: .infinity)
                } else {
                    Text("Keine laufende Aufnahme.").foregroundStyle(Theme.textSecondary)
                }
            }
            .themedRow()
        }
        .appScreen()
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
        Section {
            StatGroup(title: "Bisher", systemImage: "figure.skiing.downhill") {
                StatCell(title: "Abfahrten", value: "\(summary.runs.count)", tint: Theme.run)
                    .accessibilityIdentifier("live.runCount")
                StatCell(title: "Liftfahrten", value: "\(summary.lifts.count)", tint: Theme.lift)
                StatCell(title: "Strecke", value: Format.distance(m.distance))
                StatCell(title: "Höchsttempo", value: Format.speed(m.maxSpeed), highlight: Theme.record)
                StatCell(title: "Bergab", value: Format.altitude(m.descent), systemImage: "arrow.down.right", tint: Theme.glowPink)
                StatCell(title: "Bergauf", value: Format.altitude(m.ascent), systemImage: "arrow.up.right", tint: Theme.lift)
            }
            NavigationLink {
                DayMapView(day: day, data: data)
            } label: {
                Label("Auf der Karte zeigen", systemImage: "map.fill").foregroundStyle(Theme.accent)
            }
        } header: {
            Text("Seit \(day.startDate.formatted(date: .omitted, time: .shortened))")
        } footer: {
            if let asOf = data.asOf {
                Text("Stand \(asOf.formatted(date: .omitted, time: .shortened)). Zum Aktualisieren nach unten ziehen. Die Aufnahme läuft weiter.")
            }
        }
        if !data.segments.isEmpty {
            Section("Tagesablauf") {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    SegmentTimeline(segments: data.segments)
                    SegmentLegend(kinds: SegmentKind.allCases.filter { summary.time($0) > 0 })
                }
                .padding(.vertical, Spacing.xs)
            }
        }
        DayRunsSection(day: day, segments: data.segments, summary: summary, resort: resort, data: data)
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
                IconBadge(systemImage: "list.bullet.rectangle.portrait", tint: Theme.run, size: 40)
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
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Theme.textTertiary)
            }
            .card(padding: Spacing.l, radius: Radius.l)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today.liveRuns")
    }
}

#Preview {
    NavigationStack { LiveDayView() }
        .environment(AppEnvironment.preview)
        .preferredColorScheme(.dark)
}
