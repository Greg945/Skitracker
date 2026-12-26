import Charts
import SwiftUI

/// Ein Skiurlaub: Summen, Tage im Vergleich, Pisten, Zeit und die besten Momente.
struct TripView: View {
    @Environment(AppEnvironment.self) private var environment
    let trip: SkiTrip
    /// Alle gespeicherten Skitage, auch die vor dem Urlaub (für „neu gefahren“).
    let allDays: [SkiDayRecord]
    @State private var summary: TripSummary?
    @State private var metric: Metric = .descent
    @State private var selected: UUID?
    @State private var image: UIImage?

    enum Metric: String, CaseIterable, Hashable {
        case descent, runs, speed, skiing
        var title: String {
            switch self {
            case .descent: String(localized: "Bergab")
            case .runs: String(localized: "Abfahrten")
            case .speed: String(localized: "Spitze")
            case .skiing: String(localized: "Fahrzeit")
            }
        }

        func value(_ d: TripSummary.Day) -> Double {
            switch self {
            case .descent: d.descent
            case .runs: Double(d.runs)
            case .speed: d.topSpeed * 3.6
            case .skiing: d.skiing / 60
            }
        }

        func text(_ d: TripSummary.Day) -> String {
            switch self {
            case .descent: Format.altitude(d.descent)
            case .runs: Format.runs(d.runs)
            case .speed: Format.speed(d.topSpeed)
            case .skiing: Format.hoursMinutes(d.skiing)
            }
        }
    }

    var body: some View {
        PageScroll {
            if let summary {
                header(summary)
                comparison(summary)
                pistes(summary)
                time(summary)
                best(summary)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 240)
            }
        }
        .background { AppBackground() }
        .navigationTitle(trip.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let image {
                    ShareLink(item: Image(uiImage: image), preview: SharePreview(trip.title, image: Image(uiImage: image)))
                        .accessibilityIdentifier("trip.share")
                }
            }
        }
        .task(id: trip) { await load() }
        .accessibilityIdentifier("trip.screen")
    }

    private func load() async {
        await environment.repository.prepareSegments(of: allDays)
        guard !Task.isCancelled else { return }
        let ids = Set(trip.dayIDs)
        let days = allDays.filter { ids.contains($0.id) }
        let known = Set(allDays.filter { $0.mode == .ski && $0.startDate < trip.start }
            .flatMap { DaySummary(segments: environment.repository.segments(of: $0)).pisteCounts.keys })
        let inputs = days.map {
            RecordBook.DayInput(id: $0.id, date: $0.startDate, segments: environment.repository.segments(of: $0),
                                maxAltitude: $0.maxAltitude, descent: $0.descent)
        }
        let result = TripSummary(inputs: inputs, distances: Dictionary(uniqueKeysWithValues: days.map { ($0.id, $0.distance) }),
                                 topSpeeds: Dictionary(uniqueKeysWithValues: days.map { ($0.id, $0.maxSpeed) }), known: known)
        summary = result
        // Das Bild zum Teilen braucht einen Moment: erst, wenn die Seite fertig hereingeglitten ist.
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        let renderer = ImageRenderer(content: TripCard(trip: trip, summary: result, resortName: environment.defaultResort?.manifest.name))
        renderer.scale = 3
        image = renderer.uiImage
    }

    // MARK: Abschnitte

    private func header(_ s: TripSummary) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: 0) {
                BigNumber(formatted: Format.altitude(s.descent), style: .hero)
                Text("bergab an \(s.days.count) Skitagen" + (restDays(s) > 0 ? ", \(restDays(s)) ohne Ski" : ""))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            }
            TileGrid(columns: 3) {
                StatTile(title: "Abfahrten", value: "\(s.runs)", fill: Theme.violetSoft)
                StatTile(title: "Strecke", value: Format.distance(s.distance))
                StatTile(title: "Lifte", value: "\(s.lifts)")
            }
        }
        .card()
    }

    private func restDays(_ s: TripSummary) -> Int {
        trip.calendarDays() - Set(s.days.map { Calendar.current.startOfDay(for: $0.date) }).count
    }

    private func comparison(_ s: TripSummary) -> some View {
        let day = s.days.first { $0.id == selected } ?? s.days.max { metric.value($0) < metric.value($1) }
        return VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Tage im Vergleich").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
            GroupPicker(selection: $metric, options: Metric.allCases.map { ($0, $0.title) })
                .accessibilityIdentifier("trip.metric")
            HStack(alignment: .bottom, spacing: Spacing.s) {
                let top = max(s.days.map(metric.value).max() ?? 1, 1)
                ForEach(s.days) { d in
                    Button { withAnimation(Motion.bouncy) { selected = d.id } } label: {
                        VStack(spacing: Spacing.xs) {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(d.id == day?.id ? Theme.cobalt : Theme.cobaltSoft)
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                                .frame(height: max(8, 120 * metric.value(d) / top))
                            Text(d.date.formatted(.dateTime.weekday(.abbreviated).locale(TripFormat.locale)))
                                .font(.caption2.weight(.bold)).foregroundStyle(Theme.textSecondary).lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(d.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(TripFormat.locale))), \(metric.text(d))")
                    .accessibilityAddTraits(d.id == day?.id ? .isSelected : [])
                }
            }
            .frame(height: 144, alignment: .bottom)
            .sensoryFeedback(.selection, trigger: selected)
            if let day {
                NavigationLink(value: day.id) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(day.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(TripFormat.locale)))
                                .font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                            Text("\(Format.runs(day.runs)) · \(Format.altitude(day.descent)) · \(Format.speed(day.topSpeed))")
                                .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("trip.openDay")
            }
        }
        .card()
    }

    @ViewBuilder
    private func pistes(_ s: TripSummary) -> some View {
        if !s.pistes.isEmpty, let resort = environment.defaultResort {
            let favourites = s.pistes.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(5)
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(s.pistes.count) verschiedene Pisten").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    if !s.newPistes.isEmpty { StickerChip(text: "\(s.newPistes.count) neu", systemImage: "flag.fill", fill: Theme.marker) }
                }
                ForEach(Array(favourites), id: \.key) { key, count in
                    HStack(spacing: Spacing.s) {
                        PisteDot(color: resort.piste(forGroup: key)?.difficulty.mapColor ?? Theme.cobalt, size: 14)
                        Text(resort.title(forGroup: key)).lineLimit(1)
                        Spacer()
                        Text("\(count)×").fontWeight(.bold).monospacedDigit()
                    }
                    .font(.subheadline).foregroundStyle(Theme.textPrimary)
                    .accessibilityElement(children: .combine)
                }
            }
            .card()
        }
    }

    private func time(_ s: TripSummary) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Wie die Zeit verging").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
            ForEach(SegmentKind.allCases.filter { (s.time[$0] ?? 0) >= 60 }, id: \.self) { kind in
                HStack(spacing: Spacing.s) {
                    Circle().fill(kind.color).frame(width: 10, height: 10)
                    Text(kind.title)
                    Spacer()
                    Text(s.share(kind).formatted(.percent.precision(.fractionLength(0)))).foregroundStyle(Theme.textSecondary)
                    Text(Format.hoursMinutes(s.time[kind] ?? 0)).fontWeight(.bold).frame(width: 96, alignment: .trailing)
                }
                .font(.subheadline).monospacedDigit().foregroundStyle(Theme.textPrimary)
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }

    @ViewBuilder
    private func best(_ s: TripSummary) -> some View {
        if !s.records.orderedEntries.isEmpty {
            SectionTitle(title: "Das Beste", systemImage: "trophy.fill")
            // Wie bei den Bestwerten: der erste groß, die anderen zu zweit
            if let first = s.records.orderedEntries.first { record(first) { RecordTicket(entry: first) } }
            TileLayout(columns: 2, spacing: Spacing.m) {
                ForEach(s.records.orderedEntries.dropFirst()) { entry in record(entry) { RecordTile(entry: entry) } }
            }
        }
    }

    private func record(_ entry: RecordBook.Entry, @ViewBuilder label: () -> some View) -> some View {
        NavigationLink(value: entry.dayID, label: label)
            .buttonStyle(.pressable)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
    }
}

/// Zeile im Verlauf über den Tagen des Urlaubs.
struct TripRow: View {
    let trip: SkiTrip
    let days: [SkiDayRecord]

    var body: some View {
        HStack(spacing: Spacing.m) {
            Image(systemName: "suitcase.fill")
                .font(.title3.weight(.bold)).foregroundStyle(Theme.ink)
                .frame(width: 52, height: 52)
                .background(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).fill(Theme.marker)
                    .overlay(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5)))
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(trip.title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                Text("\(days.count) Skitage · \(Format.runs(days.map(\.runCount).reduce(0, +))) · \(Format.altitude(days.map(\.descent).reduce(0, +)))")
                    .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.textSecondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(.vertical, Spacing.xs)
        .accessibilityElement(children: .combine)
    }
}

/// Teilen-Bild des Urlaubs, gleiche Größe wie das eines Tages (360 × 450).
struct TripCard: View {
    let trip: SkiTrip
    let summary: TripSummary
    var resortName: String?

    var body: some View {
        let top = max(summary.days.map(\.descent).max() ?? 1, 1)
        VStack(alignment: .leading, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: 2) {
                Text(trip.title).font(.system(size: 26, weight: .heavy).width(.expanded)).foregroundStyle(.white)
                Text(resortName ?? "Skiurlaub").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(summary.days) { d in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(d.id == summary.best?.id ? Theme.marker : .white)
                            .frame(height: max(6, 130 * d.descent / top))
                        Text(d.date.formatted(.dateTime.weekday(.abbreviated).locale(TripFormat.locale)))
                            .font(.system(size: 11, weight: .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 150, alignment: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                Text(Format.altitude(summary.descent)).font(.system(size: 44, weight: .black).width(.expanded)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text("bergab an \(summary.days.count) Skitagen").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            }
            HStack {
                value("\(summary.runs)", "Abfahrten"); value(Format.distance(summary.distance), "Strecke")
                value(Format.speed(summary.topSpeed), "Spitze"); value("\(summary.pistes.count)", "Pisten")
            }
            Text("Skitracker").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
        }
        .padding(24)
        .frame(width: 360, height: 450)
        .background(Theme.gradient(Theme.cobalt))
        .environment(\.colorScheme, .light)
    }

    private func value(_ v: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v).font(.system(size: 17, weight: .heavy)).foregroundStyle(.white)
            Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
        }
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum TripFormat {
    static let locale = Locale(identifier: "de_AT")
}

extension SkiTrip {
    /// „21.–27. Dezember“ bzw. „29. Dezember – 3. Jänner“
    var title: String {
        let month = Date.FormatStyle.dateTime.day().month(.wide).locale(TripFormat.locale)
        let c = Calendar.current
        if c.isDate(start, equalTo: end, toGranularity: .month) {
            return "\(c.component(.day, from: start)).–\(end.formatted(month))"
        }
        return "\(start.formatted(month)) – \(end.formatted(month))"
    }
}

#Preview {
    NavigationStack { TripView(trip: SkiTrip(dayIDs: [UUID()], start: .now.addingTimeInterval(-4 * 86_400), end: .now), allDays: []) }
        .environment(AppEnvironment.preview)
}
