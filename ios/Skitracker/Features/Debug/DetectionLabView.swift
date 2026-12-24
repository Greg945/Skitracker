import SwiftUI

/// Entwickler: Schwellwerte der Erkennung an einem gespeicherten Tag oder Replay verändern und sofort sehen, welche Fahrten
/// dazukommen oder wegfallen. Gespeichert wird nichts, die App erkennt weiter mit den eingebauten Werten.
struct DetectionLabView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var sources: [Source] = []
    @State private var source: Source?
    @State private var points: [TrackPoint] = []
    /// Eingebaute Werte für die Art dieses Tages (Ski oder Test beim Gehen).
    @State private var standard = SegmentTuning.standard
    @State private var tuning = SegmentTuning.standard
    @State private var before: [Segment] = []
    @State private var after: [Segment] = []
    @State private var problem: String?

    private enum Source: Hashable, Identifiable {
        case day(UUID, title: String)
        case replay(ReplayCatalog.Item)

        var id: Self { self }
        var title: String {
            switch self {
            case .day(_, let title): title
            case .replay(let item): item.displayName
            }
        }
    }

    /// Ein Regler.
    private struct Parameter: Identifiable {
        var title: String
        var key: WritableKeyPath<SegmentTuning, Double>
        var range: ClosedRange<Double>
        var step: Double
        var unit: String
        var id: String { title }

        func text(_ value: Double) -> String {
            value.formatted(.number.precision(.fractionLength(step < 0.1 ? 2 : step < 1 ? 1 : 0)).locale(Locale(identifier: "de_AT"))) + " " + unit
        }
    }

    private static let groups: [(title: String, parameters: [Parameter])] = [
        ("Abfahrt", [
            Parameter(title: "Sinkrate ab", key: \.runSinkRate, range: 0...1, step: 0.05, unit: "m/s"),
            Parameter(title: "Höhenmeter mindestens", key: \.minRunDescent, range: 0...100, step: 5, unit: "m"),
            Parameter(title: "Spitze mindestens", key: \.minRunMaxSpeed, range: 0...10, step: 0.5, unit: "m/s"),
            Parameter(title: "Ziehweg ab Tempo", key: \.flatRunSpeed, range: 0...8, step: 0.1, unit: "m/s"),
            Parameter(title: "Halt überbrücken bis", key: \.maxRunInterruption, range: 0...600, step: 15, unit: "s"),
        ]),
        ("Lift", [
            Parameter(title: "Steigrate ab", key: \.liftClimbRate, range: 0...1, step: 0.05, unit: "m/s"),
            Parameter(title: "Höhenmeter mindestens", key: \.minLiftAscent, range: 0...150, step: 2, unit: "m"),
            Parameter(title: "Dauer mindestens", key: \.minLiftDuration, range: 0...300, step: 10, unit: "s"),
            Parameter(title: "Tempo höchstens", key: \.maxLiftSpeed, range: 1...30, step: 1, unit: "m/s"),
        ]),
        ("Allgemein", [
            Parameter(title: "Fenster für die Steigrate", key: \.verticalWindow, range: 2...30, step: 1, unit: "s"),
            Parameter(title: "Stehend unter", key: \.stationarySpeed, range: 0...3, step: 0.05, unit: "m/s"),
            Parameter(title: "Kürzester Abschnitt", key: \.minSegmentDuration, range: 5...60, step: 5, unit: "s"),
        ]),
    ]

    var body: some View {
        PageScroll(spacing: Spacing.m) {
            sourcePicker
            if let problem { Banner(text: problem, systemImage: "exclamationmark.triangle", tint: Theme.danger) }
            if !points.isEmpty {
                result
                ForEach(Self.groups, id: \.title) { group in
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        Text(group.title).font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                        ForEach(group.parameters) { slider($0) }
                    }
                    .card()
                }
            }
        }
        .background { AppBackground() }
        .navigationTitle("Erkennung ausprobieren")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !points.isEmpty {
                ShareLink(item: report) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Bericht teilen")
            }
        }
        .task { loadSources() }
        .task(id: source) { await load() }
        .task(id: tuning) { await recalculate() }
    }

    // MARK: Teile

    private var sourcePicker: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Menu {
                Picker("Tag", selection: $source) {
                    ForEach(sources) { Text($0.title).tag(Optional($0)) }
                }
            } label: {
                HStack {
                    Text(source?.title ?? "Tag wählen").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    Spacer(minLength: Spacing.s)
                    Image(systemName: "chevron.up.chevron.down").foregroundStyle(Theme.accentText)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("detectionLab.source")
            Text("Hier wird nichts gespeichert. Die App erkennt weiter mit den eingebauten Werten.")
                .font(.footnote).foregroundStyle(Theme.textSecondary)
        }
        .card()
    }

    private var result: some View {
        let old = DaySummary(segments: before), new = DaySummary(segments: after)
        let changes = SegmentComparison(from: before, to: after).changes
        return VStack(alignment: .leading, spacing: Spacing.m) {
            StatGrid {
                cell("Abfahrten", "\(old.runs.count)", "\(new.runs.count)")
                cell("Liftfahrten", "\(old.lifts.count)", "\(new.lifts.count)")
                cell("Bergab", Format.altitude(old.runs.map(\.descent).reduce(0, +)), Format.altitude(new.runs.map(\.descent).reduce(0, +)))
                cell("Anstehen", Format.duration(Self.waiting(before)), Format.duration(Self.waiting(after)))
            }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Eingebaut").font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                SegmentTimeline(segments: before)
                Text("Mit deinen Werten").font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                SegmentTimeline(segments: after)
            }
            if changes.isEmpty {
                Text("Gleiche Abfahrten und Lifte wie eingebaut.").font(.footnote).foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(changes) { change in
                    Label {
                        Text(Self.text(change)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.textPrimary)
                    } icon: {
                        Image(systemName: change.kind == .added ? "plus.circle.fill" : "minus.circle.fill")
                            .foregroundStyle(change.kind == .added ? Theme.success : Theme.danger)
                            .accessibilityLabel(change.kind == .added ? "Neu" : "Fällt weg")
                    }
                }
            }
            if tuning != standard {
                Button { tuning = standard } label: { Label("Eingebaute Werte", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("detectionLab.reset")
            }
        }
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detectionLab.result")
    }

    private func cell(_ title: LocalizedStringKey, _ old: String, _ new: String) -> StatCell {
        StatCell(title: title, value: new, detail: old == new ? nil : "eingebaut \(old)")
    }

    private func slider(_ p: Parameter) -> some View {
        let value = tuning[keyPath: p.key], builtIn = standard[keyPath: p.key]
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(p.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                Spacer(minLength: Spacing.s)
                Text(p.text(value)).font(.subheadline.weight(.heavy)).monospacedDigit()
                    .foregroundStyle(value == builtIn ? Theme.textPrimary : Theme.accentText)
            }
            // Gerundet, sonst liefert der Regler 0,30000000000000004 und gilt nie wieder als „eingebaut“.
            Slider(value: Binding(get: { value }, set: { tuning[keyPath: p.key] = ($0 * 100).rounded() / 100 }), in: p.range, step: p.step) { Text(p.title) }
                .accessibilityValue(p.text(value))
            if value != builtIn {
                Text("eingebaut \(p.text(builtIn))").font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    // MARK: Rechnen

    private func loadSources() {
        guard sources.isEmpty else { return }
        let days = ((try? environment.repository.allDays()) ?? []).filter { !$0.isActive }.sorted { $0.startDate > $1.startDate }.prefix(30)
        sources = days.map { .day($0.id, title: $0.startDate.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "de_AT")))) }
            + environment.replayCatalog.items().map { .replay($0) }
        source = sources.first
    }

    private func load() async {
        guard let source else { return }
        points = []
        problem = nil
        var mode = TrackingMode.ski
        let loaded: [TrackPoint]
        switch source {
        case .day(let id, _):
            guard let day = try? environment.repository.day(id: id) else { return }
            mode = day.mode
            loaded = day.edits.adjust(environment.repository.storedPoints(of: day))
        case .replay(let item):
            let url = item.url, usesBarometer = environment.settings.usesBarometer
            loaded = await Task.detached(priority: .userInitiated) {
                guard let log = try? ReplayParser.parse(Data(contentsOf: url)) else { return [] }
                var settings = TrackingTuning.standard
                settings.vertical.usesBarometer = usesBarometer
                var engine = TrackingEngine(tuning: settings)
                return log.entries.compactMap { engine.process($0.event) }
            }.value
        }
        guard !Task.isCancelled else { return }
        guard loaded.count >= 2 else {
            problem = String(localized: "Hier sind keine Punkte gespeichert.")
            return
        }
        let builtIn = mode.segmentTuning
        let segments = await analyze(loaded, builtIn)
        guard !Task.isCancelled else { return }
        // Verstellte Werte bleiben beim Wechsel des Tages, damit man sie an mehreren prüfen kann.
        let changed = tuning != standard
        standard = builtIn
        before = segments
        points = loaded
        if changed { await recalculate() } else { tuning = builtIn; after = segments }
    }

    private func recalculate() async {
        guard !points.isEmpty else { return }
        // Beim Ziehen nicht jeden Zwischenwert rechnen
        try? await Task.sleep(for: .milliseconds(80))
        guard !Task.isCancelled else { return }
        let segments = await analyze(points, tuning)
        if !Task.isCancelled { after = segments }
    }

    private func analyze(_ points: [TrackPoint], _ tuning: SegmentTuning) async -> [Segment] {
        var analyzer = environment.repository.analyzer
        analyzer.tuning = tuning
        return await Task.detached(priority: .userInitiated) { [analyzer] in analyzer.analyze(points).segments }.value
    }

    // MARK: Texte

    private static func waiting(_ segments: [Segment]) -> TimeInterval { segments.filter { $0.kind == .queue }.map(\.duration).reduce(0, +) }

    private static func text(_ change: SegmentComparison.Change) -> String {
        let s = change.segment
        return "\(SunText.time(s.start))–\(SunText.time(s.end)) \(s.kind.title), \(Format.altitude(s.kind == .lift ? s.ascent : s.descent))"
    }

    private var report: String {
        let old = DaySummary(segments: before), new = DaySummary(segments: after)
        let values = Self.groups.flatMap { group in
            group.parameters.filter { tuning[keyPath: $0.key] != standard[keyPath: $0.key] }
                .map { "\(group.title), \($0.title): \($0.text(tuning[keyPath: $0.key])) (eingebaut \($0.text(standard[keyPath: $0.key])))" }
        }
        let changes = SegmentComparison(from: before, to: after).changes.map { ($0.kind == .added ? "+ " : "− ") + Self.text($0) }
        return (["Skitracker \(AppVersion.display), Erkennung ausprobiert", source?.title ?? "",
                 "Abfahrten \(old.runs.count) → \(new.runs.count), Liftfahrten \(old.lifts.count) → \(new.lifts.count)"]
            + (values.isEmpty ? ["Nur eingebaute Werte"] : values) + changes).joined(separator: "\n")
    }
}

#Preview {
    NavigationStack { DetectionLabView() }
        .environment(AppEnvironment.preview)
}
