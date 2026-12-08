import SwiftData
import SwiftUI

/// Verlauf: alle gespeicherten Skitage.
struct HistoryView: View {
    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive },
           sort: \SkiDayRecord.startDate, order: .reverse)
    private var days: [SkiDayRecord]
    /// Tage, die nach Rückfrage gelöscht werden.
    @State private var pendingDelete: [SkiDayRecord] = []
    @State private var editMode: EditMode = .inactive

    var body: some View {
        NavigationStack {
            Group {
                if days.isEmpty {
                    PlaceholderView(title: "Noch keine Skitage", systemImage: "calendar",
                                    message: "Starte unter „Heute“ deinen ersten Skitag.")
                } else {
                    List {
                        Group {
                            ForEach(days) { day in
                                NavigationLink(value: day.id) { DayRow(day: day) }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) { pendingDelete = [day] } label: {
                                            Label("Löschen", systemImage: "trash")
                                        }
                                        .accessibilityIdentifier("history.delete")
                                    }
                                    .contextMenu {
                                        Button("Skitag löschen", systemImage: "trash", role: .destructive) {
                                            pendingDelete = [day]
                                        }
                                    }
                            }
                            .onDelete { offsets in pendingDelete = offsets.map { days[$0] } }
                        }
                        .themedRow()
                    }
                    .appScreen()
                    .accessibilityIdentifier("history.list")
                    .environment(\.editMode, $editMode)
                }
            }
            .navigationTitle("Verlauf")
            .toolbar {
                if !days.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button(editMode.isEditing ? "Fertig" : "Bearbeiten") {
                            withAnimation { editMode = editMode.isEditing ? .inactive : .active }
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
        }
    }

}

private struct DayRow: View {
    let day: SkiDayRecord

    var body: some View {
        HStack(spacing: Spacing.m) {
            VStack(spacing: 0) {
                Text(day.startDate.formatted(.dateTime.day()))
                    .font(.system(.title2, design: .rounded).weight(.heavy))
                Text(day.startDate.formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: "de_AT"))))
                    .appText(.eyebrow)
            }
            .foregroundStyle(.white)
            .frame(width: 54, height: 58)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                        .fill(Theme.glowViolet).blur(radius: 8).opacity(0.5).offset(y: 4)
                    RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                        .fill(Theme.accentGradient)
                }
            }
            VStack(alignment: .leading, spacing: Spacing.xs + 2) {
                Text("\(day.startDate.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "de_AT")))) · \(day.startDate.formatted(.dateTime.year()))")
                    .appText(.headline)
                    .foregroundStyle(Theme.textPrimary)
                HStack(spacing: Spacing.s) {
                    chip("\(day.runCount)", "figure.skiing.downhill", Theme.run)
                    chip(Format.altitude(day.descent), "arrow.down.right", Theme.glowPink)
                    chip(Format.speed(day.maxSpeed), "bolt.fill", Theme.record)
                }
                Text(day.mode == .walkingTest ? "\(Format.distance(day.distance)) · Test beim Gehen" : Format.distance(day.distance))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.vertical, Spacing.xs)
    }

    private func chip(_ text: String, _ icon: String, _ tint: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
            Text(text)
        }
            .font(.caption2.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Spacing.s - 2)
            .padding(.vertical, 3)
            .background(tint.opacity(0.15), in: Capsule())
    }
}

/// Details eines Skitags: Überblick, Höhenverlauf, Tagesablauf, Pisten, Abfahrten und Liftfahrten.
struct DayDetailView: View {
    @Environment(AppEnvironment.self) private var environment
    let day: SkiDayRecord
    @State private var segments: [Segment]?
    @State private var points: [TrackPoint] = []
    @State private var sharing = false
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {

            Group {
                if let segments {
                    content(segments, DaySummary(segments: segments))
                } else {
                    ProgressView("Abschnitte werden berechnet …")
                }
            }
            .themedRow()
        }
        .appScreen()
        .navigationTitle(day.startDate.formatted(date: .abbreviated, time: .omitted))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { sharing = true } label: { Label("Teilen", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("detail.share")
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Skitag löschen", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    .accessibilityIdentifier("detail.delete")
            }
        }
        .confirmationDialog("Skitag löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { deleteDay() }
                .accessibilityIdentifier("detail.confirmDelete")
        } message: {
            Text("Alle Fahrten und Trackpunkte dieses Tages werden gelöscht. Das lässt sich nicht rückgängig machen (außer über ein Backup).")
        }
        .sheet(isPresented: $sharing) { ShareDayView(day: day) }
        .task(id: day.id) {
            segments = environment.repository.segments(of: day)
            points = environment.repository.points(of: day)
        }
    }

    /// Erst zurück zur Liste, dann löschen: Die Ansicht darf nicht auf ein gelöschtes Objekt zugreifen.
    private func deleteDay() {
        let repository = environment.repository, day = day
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            try? repository.delete(day)
        }
    }

    @ViewBuilder
    private func content(_ segments: [Segment], _ summary: DaySummary) -> some View {
        let resort = environment.resort(id: day.resortID)
        Section {
            LabeledContent("Start", value: day.startDate.formatted(date: .omitted, time: .shortened))
            if let end = day.endDate {
                LabeledContent("Ende", value: end.formatted(date: .omitted, time: .shortened))
                LabeledContent("Dauer", value: Format.duration(end.timeIntervalSince(day.startDate)))
            }
            NavigationLink {
                DayMapView(day: day)
            } label: {
                Label("Auf der Karte zeigen", systemImage: "map.fill").foregroundStyle(Theme.accent)
            }
            .accessibilityIdentifier("detail.map")
            if points.count > 2 {
                NavigationLink {
                    DayReplayView(day: day)
                } label: {
                    Label("Tag abspielen", systemImage: "play.circle.fill").foregroundStyle(Theme.accent)
                }
                .accessibilityIdentifier("detail.replay")
            }
        } header: {
            DayHeroCard(day: day, summary: summary, resortName: resort?.manifest.name)
                .heroHeader()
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
                            IconBadge(systemImage: kind.systemImage, tint: kind.color, size: 26)
                        }
                    }
                }
            } header: {
                Text("Tagesablauf")
            }
        }
        Section {
            StatGroup(title: "Strecke & Tempo", systemImage: "speedometer") {
                StatCell(title: "Strecke", value: Format.distance(day.distance))
                StatCell(title: "Auf der Piste", value: Format.distance(summary.runDistance))
                StatCell(title: "Höchsttempo", value: Format.speed(day.maxSpeed), highlight: Theme.record)
                StatCell(title: "Ø in Bewegung",
                         value: Format.speed(day.movingTime > 0 ? day.distance / day.movingTime : nil))
                if let longest = summary.longestRun {
                    StatCell(title: "Längste Abfahrt", value: Format.distance(longest.distance))
                }
            }
            StatGroup(title: "Höhe", systemImage: "mountain.2.fill") {
                StatCell(title: "Bergab", value: Format.altitude(day.descent), systemImage: "arrow.down.right", tint: Theme.glowPink)
                StatCell(title: "Bergauf", value: Format.altitude(day.ascent), systemImage: "arrow.up.right", tint: Theme.lift)
                StatCell(title: "Höchster Punkt", value: Format.altitude(day.maxAltitude))
                StatCell(title: "Tiefster Punkt", value: Format.altitude(day.minAltitude))
            }
        } header: {
            Text("Kennzahlen")
        } footer: {
            Text("\(day.pointCount) GPS-Punkte")
        }
        DayRunsSection(day: day, segments: segments, summary: summary, resort: resort)
    }
}

/// Abfahrten, Liftfahrten, Pisten und Lifte eines Tages in einer Section, umschaltbar statt untereinander.
/// Wird im Verlauf und während der Aufnahme genutzt.
struct DayRunsSection: View {
    let day: SkiDayRecord
    let segments: [Segment]
    let summary: DaySummary
    let resort: Resort?
    /// Live-Daten der laufenden Aufnahme; nil = gespeicherter Tag.
    var data: TrackData?
    @State private var listGroup: ListGroup = .runs

    enum ListGroup: Hashable { case runs, lifts, pistes, liftTypes }

    var body: some View {
        lists(segments, summary, resort)
    }

    /// Abfahrten, Liftfahrten, Pisten und Lifte in einer Section, umschaltbar statt untereinander.
    @ViewBuilder
    private func lists(_ segments: [Segment], _ summary: DaySummary, _ resort: Resort?) -> some View {
        let groups = listGroups(summary, resort)
        if !groups.isEmpty {
            let current = groups.contains { $0.value == listGroup } ? listGroup : groups[0].value
            Section {
                GroupPicker(selection: $listGroup, options: groups)
                    .accessibilityIdentifier("detail.listGroup")
                switch current {
                case .runs:
                    ForEach(Array(summary.runs.enumerated()), id: \.element.id) { i, run in
                        NavigationLink {
                            SegmentDetailView(title: "Abfahrt \(i + 1)", day: day, segment: run, wait: nil, data: data)
                        } label: {
                            SegmentRow(number: i + 1, segment: run, resort: resort)
                        }
                        .accessibilityIdentifier("detail.run.\(i + 1)")
                    }
                case .lifts:
                    ForEach(Array(summary.lifts.enumerated()), id: \.element.id) { i, lift in
                        let wait = DaySummary.waitBefore(lift, in: segments)
                        NavigationLink {
                            SegmentDetailView(title: "Liftfahrt \(i + 1)", day: day, segment: lift, wait: wait, data: data)
                        } label: {
                            SegmentRow(number: i + 1, segment: lift, wait: wait, resort: resort)
                        }
                    }
                case .pistes:
                    if let resort {
                        ForEach(summary.pisteCounts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }, id: \.key) { key, count in
                            ElementCountRow(title: resort.title(forGroup: key),
                                            color: resort.piste(forGroup: key)?.difficulty.mapColor ?? .gray, count: count)
                        }
                        .accessibilityIdentifier("detail.pistes")
                    }
                case .liftTypes:
                    if let resort {
                        ForEach(summary.liftCounts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }, id: \.key) { key, count in
                            ElementCountRow(title: resort.title(forGroup: key), color: Theme.lift, count: count, icon: "cablecar")
                        }
                    }
                }
            } header: {
                Text("Fahrten")
            }
        }
    }

    private func listGroups(_ summary: DaySummary, _ resort: Resort?) -> [(value: ListGroup, title: String)] {
        var out: [(value: ListGroup, title: String)] = []
        if !summary.runs.isEmpty { out.append((.runs, "Abfahrten")) }
        if !summary.lifts.isEmpty { out.append((.lifts, "Liftfahrten")) }
        if resort != nil, !summary.pisteCounts.isEmpty { out.append((.pistes, "Pisten")) }
        if resort != nil, !summary.liftCounts.isEmpty { out.append((.liftTypes, "Lifte")) }
        return out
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
        HStack(spacing: Spacing.m) {
            ZStack {
                IconBadge(systemImage: segment.kind.systemImage, tint: segment.kind.color, size: 38)
                Text("\(number)")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .background(segment.kind.color, in: Capsule())
                    .offset(x: 14, y: -14)
            }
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
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
            }
        }
        .padding(.vertical, Spacing.xxs)
    }
}

/// Statistik einer einzelnen Abfahrt oder Liftfahrt.
struct SegmentDetailView: View {
    @Environment(AppEnvironment.self) private var environment
    let title: String
    let day: SkiDayRecord
    let segment: Segment
    let wait: TimeInterval?
    /// Punkte und Abschnitte direkt (laufende Aufnahme); sonst aus dem Speicher.
    var data: TrackData?

    var body: some View {
        let resort = environment.resort(id: data?.resortID ?? day.resortID) ?? (data != nil ? environment.defaultResort : nil)
        List {
            Group {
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
                                        PisteDot(color: segment.kind == .lift ? Theme.lift
                                                                         : resort.piste(forGroup: key)?.difficulty.mapColor ?? .gray)
                                    }
                                }
                            } else {
                                LabeledContent("Abseits der Pisten", value: Format.distance(m.distance))
                            }
                        }
                    }
                    .accessibilityIdentifier("segment.elements")
                }
                RunAnalysisSection(day: day, segment: segment, data: data)
                NavigationLink {
                    DayMapView(day: day, highlight: segment, data: data)
                } label: {
                    Label("Große Karte", systemImage: "map.fill").foregroundStyle(Theme.accent)
                }
                .accessibilityIdentifier("segment.map")
                Section {
                    StatGroup(title: "Zeit", systemImage: "clock.fill") {
                        StatCell(title: "Start", value: segment.start.formatted(date: .omitted, time: .standard))
                        StatCell(title: "Ende", value: segment.end.formatted(date: .omitted, time: .standard))
                        StatCell(title: "Dauer", value: Format.duration(segment.duration))
                        if let wait { StatCell(title: "Warten davor", value: Format.duration(wait), tint: Theme.queue) }
                    }
                    StatGroup(title: "Strecke & Tempo", systemImage: "speedometer") {
                        StatCell(title: "Strecke", value: Format.distance(segment.distance))
                        StatCell(title: "Höchsttempo", value: Format.speed(segment.maxSpeed), highlight: Theme.record)
                        StatCell(title: "Durchschnitt", value: Format.speed(segment.averageSpeed))
                    }
                    StatGroup(title: "Höhe", systemImage: "mountain.2.fill") {
                        StatCell(title: "Start", value: Format.altitude(segment.startAltitude))
                        StatCell(title: "Ziel", value: Format.altitude(segment.endAltitude))
                        if segment.kind == .lift {
                            StatCell(title: "Bergauf", value: Format.altitude(segment.ascent))
                        } else {
                            StatCell(title: "Bergab", value: Format.altitude(segment.descent))
                            if segment.ascent > 0 {
                                StatCell(title: "Gegenanstiege", value: Format.altitude(segment.ascent))
                            }
                        }
                    }
                } header: {
                    Text("Kennzahlen")
                } footer: {
                    Text("\(segment.pointCount) GPS-Punkte")
                }
            }
            .themedRow()
        }
        .appScreen()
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
            Text("\(count)×")
                .font(.system(.subheadline, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, Spacing.s)
                .padding(.vertical, Spacing.xxs)
                .background(Theme.surfaceRaised, in: Capsule())
        } label: {
            Label {
                Text(title)
            } icon: {
                if let icon {
                    Image(systemName: icon).foregroundStyle(color)
                } else {
                    PisteDot(color: color)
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
