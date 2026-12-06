import SwiftData
import SwiftUI

/// Verlauf: alle gespeicherten Skitage.
struct HistoryView: View {
    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive },
           sort: \SkiDayRecord.startDate, order: .reverse)
    private var days: [SkiDayRecord]

    var body: some View {
        NavigationStack {
            Group {
                if days.isEmpty {
                    PlaceholderView(title: "Noch keine Skitage", systemImage: "calendar",
                                    message: "Starte unter „Heute“ deinen ersten Skitag.")
                } else {
                    List {
                        ForEach(days) { day in
                            NavigationLink(value: day.id) { DayRow(day: day) }
                        }
                        .onDelete(perform: delete)
                    }
                    .accessibilityIdentifier("history.list")
                }
            }
            .navigationTitle("Verlauf")
            .navigationDestination(for: UUID.self) { id in
                if let day = days.first(where: { $0.id == id }) { DayDetailView(day: day) }
            }
        }
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets { try? environment.repository.delete(days[index]) }
    }
}

private struct DayRow: View {
    let day: SkiDayRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(day.startDate.formatted(date: .complete, time: .omitted))
                .font(.headline)
            HStack(spacing: 12) {
                Label("\(day.runCount)", systemImage: "figure.skiing.downhill")
                Label(Format.distance(day.distance), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                Label(Format.altitude(day.descent), systemImage: "arrow.down.right")
                Label(Format.speed(day.maxSpeed), systemImage: "bolt")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

/// Details eines Skitags: Überblick, Höhenverlauf, Tagesablauf, Pisten, Abfahrten und Liftfahrten.
struct DayDetailView: View {
    @Environment(AppEnvironment.self) private var environment
    let day: SkiDayRecord
    @State private var segments: [Segment]?
    @State private var points: [TrackPoint] = []
    @State private var sharing = false

    var body: some View {
        List {
            if let segments {
                content(segments, DaySummary(segments: segments))
            } else {
                ProgressView("Abschnitte werden berechnet …")
            }
        }
        .navigationTitle(day.startDate.formatted(date: .abbreviated, time: .omitted))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { sharing = true } label: { Label("Teilen", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("detail.share")
            }
        }
        .sheet(isPresented: $sharing) { ShareDayView(day: day) }
        .task(id: day.id) {
            segments = environment.repository.segments(of: day)
            points = environment.repository.points(of: day)
        }
    }

    @ViewBuilder
    private func content(_ segments: [Segment], _ summary: DaySummary) -> some View {
        let resort = environment.resort(id: day.resortID)
        Section("Überblick") {
            if let resort { LabeledContent("Skigebiet", value: resort.manifest.name) }
            LabeledContent("Abfahrten", value: "\(summary.runs.count)")
                .accessibilityIdentifier("detail.runCount")
            LabeledContent("Liftfahrten", value: "\(summary.lifts.count)")
            LabeledContent("Start", value: day.startDate.formatted(date: .omitted, time: .shortened))
            if let end = day.endDate {
                LabeledContent("Ende", value: end.formatted(date: .omitted, time: .shortened))
                LabeledContent("Dauer", value: Format.duration(end.timeIntervalSince(day.startDate)))
            }
            NavigationLink {
                DayMapView(day: day)
            } label: {
                Label("Auf der Karte zeigen", systemImage: "map")
            }
            .accessibilityIdentifier("detail.map")
            if points.count > 2 {
                NavigationLink {
                    DayReplayView(day: day)
                } label: {
                    Label("Tag abspielen", systemImage: "play.circle")
                }
                .accessibilityIdentifier("detail.replay")
            }
        }
        if points.count > 2 {
            Section("Höhenverlauf") {
                DayProfileChart(points: points, segments: segments)
                    .padding(.vertical, 4)
            }
        }
        if !segments.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    SegmentTimeline(segments: segments)
                    SegmentLegend(kinds: SegmentKind.allCases.filter { summary.time($0) > 0 })
                }
                .padding(.vertical, 4)
                ForEach(SegmentKind.allCases.filter { summary.time($0) > 0 }, id: \.self) { kind in
                    LabeledContent {
                        Text(Format.duration(summary.time(kind)))
                    } label: {
                        Label {
                            Text(kind.title)
                        } icon: {
                            Image(systemName: kind.systemImage).foregroundStyle(kind.color)
                        }
                    }
                }
            } header: {
                Text("Tagesablauf")
            }
        }
        Section("Strecke & Tempo") {
            LabeledContent("Strecke gesamt", value: Format.distance(day.distance))
            LabeledContent("Davon auf der Piste", value: Format.distance(summary.runDistance))
            LabeledContent("Höchstgeschwindigkeit", value: Format.speed(day.maxSpeed))
            LabeledContent("Ø in Bewegung", value: Format.speed(day.movingTime > 0 ? day.distance / day.movingTime : nil))
            if let longest = summary.longestRun {
                LabeledContent("Längste Abfahrt", value: Format.distance(longest.distance))
            }
        }
        Section("Höhe") {
            LabeledContent("Höhenmeter bergab", value: Format.altitude(day.descent))
            LabeledContent("Höhenmeter bergauf", value: Format.altitude(day.ascent))
            LabeledContent("Höchster Punkt", value: Format.altitude(day.maxAltitude))
            LabeledContent("Tiefster Punkt", value: Format.altitude(day.minAltitude))
        }
        if let resort, !summary.pisteCounts.isEmpty {
            Section("Pisten") {
                ForEach(summary.pisteCounts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }, id: \.key) { key, count in
                    ElementCountRow(title: resort.title(forGroup: key),
                                    color: resort.piste(forGroup: key)?.difficulty.mapColor ?? .gray, count: count)
                }
            }
            .accessibilityIdentifier("detail.pistes")
        }
        if let resort, !summary.liftCounts.isEmpty {
            Section("Lifte") {
                ForEach(summary.liftCounts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }, id: \.key) { key, count in
                    ElementCountRow(title: resort.title(forGroup: key), color: .black, count: count, icon: "cablecar")
                }
            }
        }
        if !summary.runs.isEmpty {
            Section("Abfahrten") {
                ForEach(Array(summary.runs.enumerated()), id: \.element.id) { i, run in
                    NavigationLink {
                        SegmentDetailView(title: "Abfahrt \(i + 1)", day: day, segment: run, wait: nil)
                    } label: {
                        SegmentRow(number: i + 1, segment: run, resort: resort)
                    }
                    .accessibilityIdentifier("detail.run.\(i + 1)")
                }
            }
        }
        if !summary.lifts.isEmpty {
            Section("Liftfahrten") {
                ForEach(Array(summary.lifts.enumerated()), id: \.element.id) { i, lift in
                    let wait = DaySummary.waitBefore(lift, in: segments)
                    NavigationLink {
                        SegmentDetailView(title: "Liftfahrt \(i + 1)", day: day, segment: lift, wait: wait)
                    } label: {
                        SegmentRow(number: i + 1, segment: lift, wait: wait, resort: resort)
                    }
                }
            }
        }
        Section {
            LabeledContent("GPS-Punkte", value: "\(day.pointCount)")
        }
    }
}

/// Eine Zeile für eine Abfahrt oder Liftfahrt.
private struct SegmentRow: View {
    let number: Int
    let segment: Segment
    var wait: TimeInterval?
    var resort: Resort?

    /// „12 → 13“ bzw. Liftname
    private var elements: String? {
        guard let resort, let matches = segment.matches else { return nil }
        let keys = matches.compactMap(\.key)
        guard !keys.isEmpty else { return nil }
        if segment.kind == .lift { return resort.title(forGroup: segment.primaryKey ?? keys[0]) }
        return keys.map { k in resort.piste(forGroup: k)?.ref ?? resort.title(forGroup: k) }.joined(separator: " → ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: segment.kind.systemImage)
                .foregroundStyle(segment.kind.color)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(segment.kind.title) \(number) · \(segment.start.formatted(date: .omitted, time: .shortened))")
                    .font(.subheadline.weight(.semibold))
                if let elements {
                    Text(segment.kind == .run ? "Piste \(elements)" : elements)
                        .font(.caption)
                        .lineLimit(1)
                }
                HStack(spacing: 10) {
                    Text(Format.duration(segment.duration))
                    if segment.kind == .lift {
                        Text("↑ \(Format.altitude(segment.ascent))")
                        if let wait { Text("Warten \(Format.duration(wait))") }
                    } else {
                        Text(Format.distance(segment.distance))
                        Text("↓ \(Format.altitude(segment.descent))")
                        Text(Format.speed(segment.maxSpeed))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
        }
    }
}

/// Statistik einer einzelnen Abfahrt oder Liftfahrt.
struct SegmentDetailView: View {
    @Environment(AppEnvironment.self) private var environment
    let title: String
    let day: SkiDayRecord
    let segment: Segment
    let wait: TimeInterval?

    var body: some View {
        let resort = environment.resort(id: day.resortID)
        List {
            if let resort, let matches = segment.matches, !matches.isEmpty {
                Section(segment.kind == .lift ? "Lift" : "Pisten") {
                    ForEach(Array(matches.enumerated()), id: \.offset) { _, m in
                        if let key = m.key {
                            LabeledContent {
                                Text(Format.distance(m.distance))
                            } label: {
                                Label {
                                    Text(resort.title(forGroup: key))
                                } icon: {
                                    Circle().fill(segment.kind == .lift ? .black
                                                  : resort.piste(forGroup: key)?.difficulty.mapColor ?? .gray)
                                        .frame(width: 10, height: 10)
                                }
                            }
                        } else {
                            LabeledContent("Abseits der Pisten", value: Format.distance(m.distance))
                        }
                    }
                }
                .accessibilityIdentifier("segment.elements")
            }
            RunAnalysisSection(day: day, segment: segment)
            NavigationLink {
                DayMapView(day: day, highlight: segment)
            } label: {
                Label("Große Karte", systemImage: "map")
            }
            .accessibilityIdentifier("segment.map")
            Section("Zeit") {
                LabeledContent("Start", value: segment.start.formatted(date: .omitted, time: .standard))
                LabeledContent("Ende", value: segment.end.formatted(date: .omitted, time: .standard))
                LabeledContent("Dauer", value: Format.duration(segment.duration))
                if let wait { LabeledContent("Wartezeit davor", value: Format.duration(wait)) }
            }
            Section("Strecke & Tempo") {
                LabeledContent("Strecke", value: Format.distance(segment.distance))
                LabeledContent("Höchstgeschwindigkeit", value: Format.speed(segment.maxSpeed))
                LabeledContent("Durchschnitt", value: Format.speed(segment.averageSpeed))
            }
            Section("Höhe") {
                LabeledContent("Start", value: Format.altitude(segment.startAltitude))
                LabeledContent("Ziel", value: Format.altitude(segment.endAltitude))
                if segment.kind == .lift {
                    LabeledContent("Höhenmeter bergauf", value: Format.altitude(segment.ascent))
                } else {
                    LabeledContent("Höhenmeter bergab", value: Format.altitude(segment.descent))
                    if segment.ascent > 0 {
                        LabeledContent("Gegenanstiege", value: Format.altitude(segment.ascent))
                    }
                }
            }
            Section {
                LabeledContent("GPS-Punkte", value: "\(segment.pointCount)")
            }
        }
        .navigationTitle(title)
        .accessibilityIdentifier("segment.detail")
    }
}

/// Piste oder Lift mit „wie oft“.
struct ElementCountRow: View {
    let title: String
    let color: Color
    let count: Int
    var icon: String?

    var body: some View {
        LabeledContent {
            Text("\(count)×").monospacedDigit()
        } label: {
            Label {
                Text(title)
            } icon: {
                if let icon {
                    Image(systemName: icon).foregroundStyle(color)
                } else {
                    Circle().fill(color).frame(width: 10, height: 10)
                }
            }
        }
    }
}

#Preview {
    HistoryView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
