import SwiftData
import SwiftUI

/// Details eines Skitags im Stil von Nieve: Karte bildschirmfüllend mit dem Tag darauf, darüber ein
/// ziehbares Blatt (klein / mittel / groß) mit fünf Unter-Tabs: Übersicht · Abfahrten · Schwünge ·
/// Sprünge · Gebiet. Eine gewählte Abfahrt schwebt oben als Karte (Höhenprofil, Werte), Wischen wechselt.
struct DayDetailView: View {
    @Environment(AppEnvironment.self) private var environment
    let day: SkiDayRecord
    @State private var segments: [Segment]?
    @State private var points: [TrackPoint] = []
    /// Zeiträume mit Höhe aus dem GPS (Barometer reagierte nicht, KORREKTUR2 1.4)
    @State private var altitudeSpans: [VerticalReanalysis.Span] = []
    @State private var sharing = false
    @State private var confirmDelete = false
    @State private var page: Page = .overview
    @State private var detent: Detent = .medium
    @State private var selectedRun: Int?
    @State private var openRun: Int?
    @State private var mapSelection: MapSelection?
    @GestureState private var panelDrag: CGFloat = 0
    @Environment(\.dismiss) private var dismiss

    enum Page: Hashable { case overview, runs, turns, jumps, area }

    enum Detent: CaseIterable {
        case small, medium, large
        var fraction: CGFloat {
            switch self {
            case .small: 0.30
            case .medium: 0.58
            case .large: 0.9
            }
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                mapLayer
                    .ignoresSafeArea()
                if let i = selectedRun, let segments {
                    let runs = DaySummary(segments: segments).runs
                    if runs.indices.contains(i) {
                        RunFloatCard(number: i + 1, count: runs.count, run: runs[i], points: points,
                                     resort: environment.resort(id: day.resortID)) { delta in
                            withAnimation(Motion.bouncy) {
                                selectedRun = min(max(0, i + delta), runs.count - 1)
                            }
                        } onOpen: {
                            openRun = i
                        } onClose: {
                            withAnimation(Motion.enter) { selectedRun = nil }
                        }
                        .padding(.horizontal, Spacing.m)
                        .padding(.top, Spacing.s)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .zIndex(2)
                    }
                }
                panel(height: geo.size.height)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .zIndex(1)
            }
        }
        .navigationTitle(day.startDate.formatted(date: .abbreviated, time: .omitted))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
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
        .sheet(item: $mapSelection) { item in
            if let resort = environment.resort(id: day.resortID) {
                ElementDetailSheet(resort: resort, selection: item).presentationDetents([.medium, .large])
            }
        }
        .navigationDestination(item: $openRun) { i in
            if let segments, DaySummary(segments: segments).runs.indices.contains(i) {
                SegmentDetailView(title: "Abfahrt \(i + 1)", day: day, segment: DaySummary(segments: segments).runs[i], wait: nil)
            }
        }
        .sensoryFeedback(.selection, trigger: selectedRun)
        .sensoryFeedback(.impact(weight: .light), trigger: detent)
        .task(id: day.id) {
            segments = environment.repository.segments(of: day)
            let vertical = VerticalReanalysis.analyze(environment.repository.storedPoints(of: day))
            points = vertical.points
            altitudeSpans = vertical.spans
        }
    }

    // MARK: Karte

    @ViewBuilder
    private var mapLayer: some View {
        if let resort = environment.resort(id: day.resortID) ?? environment.defaultResort, points.count >= 2, let segments {
            let runs = DaySummary(segments: segments).runs
            let highlight = selectedRun.flatMap { runs.indices.contains($0) ? runs[$0].startIndex...runs[$0].endIndex : nil }
            ResortMap(resort: resort,
                      track: MapTrack(points: points, segments: segments, revision: points.count &+ (highlight?.lowerBound ?? -1) &* 31,
                                      highlight: highlight, heatmap: highlight != nil),
                      fitToTrack: true) { mapSelection = $0 }
        } else {
            AlpineScene(showRun: true, fadeToPage: false)
        }
    }

    // MARK: Blatt

    private func panel(height: CGFloat) -> some View {
        let base = height * detent.fraction
        let h = min(max(base - panelDrag, height * 0.18), height * 0.95)
        return VStack(spacing: 0) {
            VStack(spacing: Spacing.s) {
                Capsule().fill(Theme.ink).frame(width: 44, height: 5).padding(.top, Spacing.s)
                panelHeader
                SegmentTabs(selection: $page, options: [(.overview, String(localized: "Übersicht"), nil),
                                                        (.runs, String(localized: "Abfahrten"), nil),
                                                        (.turns, String(localized: "Schwünge"), nil),
                                                        (.jumps, String(localized: "Sprünge"), nil),
                                                        (.area, String(localized: "Gebiet"), nil)],
                            identifier: "detail.tabs")
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 8)
                .updating($panelDrag) { v, state, _ in state = v.translation.height }
                .onEnded { v in
                    let target = base - v.predictedEndTranslation.height
                    let next = Detent.allCases.min { abs($0.fraction * height - target) < abs($1.fraction * height - target) } ?? .medium
                    withAnimation(Motion.bouncy) { detent = next }
                })
            ScrollView {
                Group {
                    if let segments {
                        content(segments, DaySummary(segments: segments))
                    } else {
                        ProgressView("Abschnitte werden berechnet …").frame(maxWidth: .infinity, minHeight: 160)
                    }
                }
                .padding(.horizontal, Spacing.l)
                .padding(.top, Spacing.s)
                .padding(.bottom, Spacing.xxl * 2)
                .transition(.page)
                .animation(Motion.enter, value: page)
            }
            .scrollIndicators(.hidden)
        }
        .frame(height: h)
        .frame(maxWidth: .infinity)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: Radius.xl, topTrailingRadius: Radius.xl, style: .continuous)
                .fill(Theme.page)
                .overlay(UnevenRoundedRectangle(topLeadingRadius: Radius.xl, topTrailingRadius: Radius.xl, style: .continuous)
                    .strokeBorder(Theme.outline, lineWidth: Sticker.border))
                .ignoresSafeArea(edges: .bottom)
        }
        .animation(panelDrag == 0 ? Motion.bouncy : nil, value: h)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.panel")
    }

    private var panelHeader: some View {
        HStack(alignment: .center, spacing: Spacing.s) {
            VStack(alignment: .leading, spacing: 0) {
                Text(day.startDate.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "de_AT"))))
                    .font(.system(.headline, weight: .heavy).width(.expanded))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("\(environment.resort(id: day.resortID)?.manifest.name ?? "") · \(day.startDate.formatted(date: .omitted, time: .shortened))–\((day.endDate ?? day.startDate).formatted(date: .omitted, time: .shortened))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
            if points.count > 2 {
                NavigationLink {
                    DayReplayView(day: day)
                } label: {
                    Image(systemName: "play.fill")
                }
                .buttonStyle(RoundIconButtonStyle(dark: true, size: 40))
                .accessibilityLabel("Tag abspielen")
                .accessibilityIdentifier("detail.replay")
            }
            NavigationLink {
                DayMapView(day: day)
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(RoundIconButtonStyle(size: 40))
            .accessibilityLabel("Große Karte")
            .accessibilityIdentifier("detail.map")
        }
        .padding(.horizontal, Spacing.l)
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

    // MARK: Seiten

    @ViewBuilder
    private func content(_ segments: [Segment], _ summary: DaySummary) -> some View {
        let resort = environment.resort(id: day.resortID)
        switch page {
        case .overview: overview(segments, summary, resort)
        case .runs: DayRunsCards(day: day, segments: segments, summary: summary, resort: resort)
        case .turns: DayTurnsPage(points: points, runs: summary.runs) { i in selectRun(i) }
        case .jumps: DayJumpsPage(points: points, runs: summary.runs) { i in selectRun(i) }
        case .area: DayAreaPage(day: day, summary: summary, resort: resort) { mapSelection = $0 }
        }
    }

    private func selectRun(_ i: Int) {
        withAnimation(Motion.bouncy) {
            selectedRun = i
            detent = .small
        }
    }

    @ViewBuilder
    private func overview(_ segments: [Segment], _ summary: DaySummary, _ resort: Resort?) -> some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    BigNumber(formatted: Format.altitude(day.descent), style: .hero)
                    Text(resort.map { String(localized: "bergab in \($0.manifest.name)") } ?? String(localized: "bergab"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(summary.runs.count)")
                        .font(.system(.largeTitle, weight: .heavy).width(.expanded))
                        .foregroundStyle(Theme.ink)
                    Text("Abfahrten").font(.caption.weight(.bold)).foregroundStyle(Theme.textSecondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("detail.runCount")
            }
            let relief = points.count > 2 ? DayRelief.samples(points: points, segments: segments) : DayRelief.samples(segments: segments)
            if relief.count > 1 {
                DayRelief(samples: relief, lineWidth: 2.5)
                    .frame(height: 90)
                    .accessibilityLabel("Höhenrelief des Tages")
            }
            DayTiles(segments: segments, distance: day.distance, descent: day.descent, maxSpeed: day.maxSpeed) {
                withAnimation(Motion.enter) { page = .runs }
            }
            if !summary.runs.isEmpty {
                RunsBarChart(runs: summary.runs, resort: resort, title: "Abfahrten des Tages",
                             selected: Binding(get: { selectedRun }, set: { new in
                                 withAnimation(Motion.bouncy) { selectedRun = new }
                             })) { i in openRun = i }
                    .card()
            }
            if !segments.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Tagesablauf").appText(.eyebrow).foregroundStyle(Theme.textPrimary)
                    SegmentTimeline(segments: segments)
                    SegmentLegend(kinds: SegmentKind.allCases.filter { summary.time($0) > 0 })
                    TileGrid(columns: 3) {
                        ForEach(SegmentKind.allCases.filter { summary.time($0) > 0 }, id: \.self) { kind in
                            StatTile(title: LocalizedStringKey(kind.title), value: Format.duration(summary.time(kind)),
                                     systemImage: kind.systemImage)
                        }
                    }
                }
                .card()
            }
            if points.count > 2 {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Höhenverlauf").appText(.eyebrow).foregroundStyle(Theme.textPrimary)
                    DayProfileChart(points: points, segments: segments)
                    if let note = AltitudeSourceNote.text(altitudeSpans) {
                        Banner(text: note, systemImage: "barometer")
                            .accessibilityIdentifier("detail.altitudeSource")
                    }
                }
                .card()
            }
            Text("\(day.pointCount) GPS-Punkte").font(.caption2.weight(.semibold)).foregroundStyle(Theme.textTertiary)
        }
    }
}

// MARK: - Schwebende Abfahrt

/// Die gewählte Abfahrt über der Karte: Nummer, Piste, Höhenprofil und vier Werte. Wischen wechselt.
private struct RunFloatCard: View {
    let number: Int
    let count: Int
    let run: Segment
    let points: [TrackPoint]
    let resort: Resort?
    let onStep: (Int) -> Void
    let onOpen: () -> Void
    let onClose: () -> Void

    var body: some View {
        let piste = run.primaryKey.flatMap { resort?.piste(forGroup: $0) }
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                Text("Abfahrt \(number)").font(.system(.headline, weight: .heavy).width(.expanded))
                Text(run.start.formatted(date: .omitted, time: .shortened)).font(.caption.weight(.bold)).foregroundStyle(Theme.textSecondary)
                Spacer()
                if let piste {
                    HStack(spacing: 4) {
                        PisteDot(color: piste.difficulty.mapColor, size: 9)
                        Text(piste.title).font(.caption.weight(.bold)).lineLimit(1)
                    }
                    .padding(.horizontal, Spacing.s).frame(height: 26)
                    .background(Capsule().fill(Theme.field))
                }
                Button(action: onClose) { Image(systemName: "xmark") }
                    .buttonStyle(RoundIconButtonStyle(size: 30))
                    .accessibilityLabel("Schließen")
            }
            .foregroundStyle(Theme.textPrimary)
            RunProfileSparkline(points: points, range: run.startIndex...min(run.endIndex, max(points.count - 1, 0)))
                .frame(height: 44)
            HStack(spacing: Spacing.s) {
                mini("Bergab", Format.altitude(run.descent), "arrow.down.right")
                mini("Zeit", Format.duration(run.duration), "clock")
                mini("Spitze", Format.speed(run.maxSpeed), "gauge.with.dots.needle.67percent")
                mini("Strecke", Format.distance(run.distance), "ruler")
            }
            HStack {
                Button { onStep(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(RoundIconButtonStyle(size: 32)).disabled(number == 1).opacity(number == 1 ? 0.3 : 1)
                Spacer()
                Button(action: onOpen) {
                    Label("Analyse öffnen", systemImage: "arrow.up.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, Spacing.m).frame(height: 32)
                        .background { CapsuleSticker(fill: Theme.marker, offset: 2) }
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("detail.float.open")
                Spacer()
                Button { onStep(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(RoundIconButtonStyle(size: 32)).disabled(number == count).opacity(number == count ? 0.3 : 1)
            }
        }
        .card(padding: Spacing.m)
        .gesture(DragGesture(minimumDistance: 20).onEnded { v in
            if v.translation.width < -50 { onStep(1) } else if v.translation.width > 50 { onStep(-1) }
        })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.float")
    }

    private func mini(_ title: LocalizedStringKey, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: icon).font(.caption2.weight(.bold)).foregroundStyle(Theme.textSecondary).lineLimit(1)
            BigNumber(formatted: value, style: .metricSmall)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.s)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
    }
}

/// Höhenprofil einer Abfahrt als kleine Fläche: oben Kobalt, nach unten heller.
private struct RunProfileSparkline: View {
    let points: [TrackPoint]
    let range: ClosedRange<Int>

    var body: some View {
        Canvas { ctx, size in
            guard range.count > 1, range.upperBound < points.count else { return }
            let step = max(1, range.count / 120)
            let slice = Swift.stride(from: range.lowerBound, through: range.upperBound, by: step).map { points[$0].altitude }
            guard let lo = slice.min(), let hi = slice.max(), slice.count > 1 else { return }
            let span = max(hi - lo, 20)
            func pt(_ i: Int) -> CGPoint {
                CGPoint(x: size.width * Double(i) / Double(slice.count - 1), y: 3 + (1 - (slice[i] - lo) / span) * (size.height - 6))
            }
            var line = Path(); line.move(to: pt(0))
            for i in 1..<slice.count { line.addLine(to: pt(i)) }
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height)); area.addLine(to: CGPoint(x: 0, y: size.height)); area.closeSubpath()
            ctx.fill(area, with: .linearGradient(Gradient(colors: [Theme.cobalt.opacity(0.45), Theme.cobalt.opacity(0.05)]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            ctx.stroke(line, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .overlay(alignment: .bottomLeading) {
            if range.upperBound < points.count {
                Text(Format.altitude(points[range.lowerBound].altitude)).font(.caption2.weight(.bold)).foregroundStyle(Theme.textTertiary)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if range.upperBound < points.count {
                Text(Format.altitude(points[range.upperBound].altitude)).font(.caption2.weight(.bold)).foregroundStyle(Theme.textTertiary)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Abfahrten als Karten

/// Abfahrten, Liftfahrten, Pisten und Lifte eines Tages als Karten, umschaltbar.
struct DayRunsCards: View {
    let day: SkiDayRecord
    let segments: [Segment]
    let summary: DaySummary
    let resort: Resort?
    @State private var group: DayRunsSection.ListGroup = .runs

    private var options: [(value: DayRunsSection.ListGroup, title: String)] {
        var out: [(value: DayRunsSection.ListGroup, title: String)] = []
        if !summary.runs.isEmpty { out.append((.runs, String(localized: "Abfahrten"))) }
        if !summary.lifts.isEmpty { out.append((.lifts, String(localized: "Lifte"))) }
        if resort != nil, !summary.pisteCounts.isEmpty { out.append((.pistes, String(localized: "Pisten"))) }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if !options.isEmpty {
                GroupPicker(selection: $group, options: options)
                    .accessibilityIdentifier("detail.listGroup")
            }
            switch group {
            case .runs, .liftTypes:
                ForEach(Array(summary.runs.enumerated()), id: \.element.id) { i, run in
                    NavigationLink {
                        SegmentDetailView(title: "Abfahrt \(i + 1)", day: day, segment: run, wait: nil)
                    } label: {
                        SegmentCard(number: i + 1, segment: run, resort: resort)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("detail.run.\(i + 1)")
                }
            case .lifts:
                ForEach(Array(summary.lifts.enumerated()), id: \.element.id) { i, lift in
                    let wait = DaySummary.waitBefore(lift, in: segments)
                    NavigationLink {
                        SegmentDetailView(title: "Liftfahrt \(i + 1)", day: day, segment: lift, wait: wait)
                    } label: {
                        SegmentCard(number: i + 1, segment: lift, wait: wait, resort: resort)
                    }
                    .buttonStyle(.pressable)
                }
            case .pistes:
                if let resort {
                    VStack(spacing: 0) {
                        ForEach(summary.pisteCounts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }, id: \.key) { key, count in
                            ElementCountRow(title: resort.title(forGroup: key),
                                            color: resort.piste(forGroup: key)?.difficulty.mapColor ?? .gray, count: count)
                                .padding(.vertical, Spacing.s)
                        }
                    }
                    .card(padding: Spacing.m)
                    .accessibilityIdentifier("detail.pistes")
                }
            }
        }
    }
}

/// Eine Abfahrt oder Liftfahrt als Karte: Nummer im Sticker, Piste, Werte.
private struct SegmentCard: View {
    let number: Int
    let segment: Segment
    var wait: TimeInterval?
    var resort: Resort?

    var body: some View {
        let piste = segment.kind == .run ? segment.primaryKey.flatMap { resort?.piste(forGroup: $0) } : nil
        HStack(spacing: Spacing.m) {
            Text("\(number)")
                .font(.system(.headline, weight: .heavy).width(.expanded))
                .foregroundStyle(segment.kind == .run ? Theme.ink : Theme.marker)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(segment.kind == .run ? (piste?.difficulty.mapColor.opacity(0.9) ?? Theme.cobalt) : Theme.ink)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5)))
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    Spacer()
                    Text(segment.start.formatted(date: .omitted, time: .shortened)).font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
                }
                HStack(spacing: Spacing.s) {
                    Text(Format.duration(segment.duration))
                    if segment.kind == .lift {
                        Text("↑ \(Format.altitude(segment.ascent))")
                        if let wait { Text("⏳ \(Format.duration(wait))") }
                    } else {
                        Text("↓ \(Format.altitude(segment.descent))")
                        Text(Format.speed(segment.maxSpeed)).foregroundStyle(Theme.accentText)
                    }
                }
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
            }
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
        }
        .card(padding: Spacing.m, radius: Radius.m)
    }

    private var title: String {
        guard let resort, let key = segment.primaryKey else { return "\(segment.kind.title) \(number)" }
        return resort.title(forGroup: key)
    }
}

// MARK: - Schwünge

/// Schwünge des Tages: je Abfahrt Anzahl, Kurvenlage und G-Kraft (Bewegungssensoren), sonst GPS-Schätzung.
private struct DayTurnsPage: View {
    let points: [TrackPoint]
    let runs: [Segment]
    let onSelect: (Int) -> Void

    private struct Row: Identifiable {
        var id: Int
        var turns: Int
        var lean: Double?
        var g: Double?
        var style: String?
    }

    private var rows: [Row] {
        runs.enumerated().compactMap { i, run in
            guard run.endIndex < points.count else { return nil }
            let slice = points[run.startIndex...run.endIndex]
            if let tech = MotionTechnique.analyze(slice), tech.turns > 0 {
                return Row(id: i, turns: tech.turns, lean: tech.maxLean, g: tech.maxG)
            }
            if let gps = TurnAnalysis.analyze(slice) {
                return Row(id: i, turns: gps.turns, style: gps.style.title)
            }
            return nil
        }
    }

    var body: some View {
        let rows = rows
        VStack(alignment: .leading, spacing: Spacing.m) {
            if rows.isEmpty {
                Text("Keine Schwünge erkannt.").font(.footnote).foregroundStyle(Theme.textSecondary)
            } else {
                let total = rows.reduce(0) { $0 + $1.turns }
                let deepest = rows.compactMap(\.lean).max()
                let hardest = rows.compactMap(\.g).max()
                TileGrid(columns: 3) {
                    StatTile(title: "Schwünge", value: "\(total)", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                             chart: .bars(rows.map { Double($0.turns) }))
                    StatTile(title: "Tiefste Lage", value: deepest.map { "\(Int($0.rounded()))°" } ?? "–", systemImage: "angle")
                    StatTile(title: "Härtester", value: hardest.map { $0.formatted(.number.precision(.fractionLength(2))) + " G" } ?? "–",
                             systemImage: "bolt.fill")
                }
                if let deepest {
                    HStack {
                        SketchNote(text: "\(Int(deepest.rounded()))° – tief gelegen!")
                        Spacer()
                    }
                }
                ForEach(rows) { row in
                    Button { onSelect(row.id) } label: {
                        HStack(spacing: Spacing.m) {
                            Text("\(row.id + 1)").font(.headline.weight(.heavy)).frame(width: 30)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(row.turns) Schwünge").font(.subheadline.weight(.bold))
                                if let style = row.style {
                                    Text(style).font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                                }
                                if let lean = row.lean {
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Theme.field)
                                            Capsule().fill(Theme.cobalt).frame(width: geo.size.width * min(lean, 60) / 60)
                                        }
                                    }
                                    .frame(height: 8)
                                }
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                if let lean = row.lean { Text("\(Int(lean.rounded()))°").font(.subheadline.weight(.heavy)) }
                                if let g = row.g { Text(g.formatted(.number.precision(.fractionLength(2))) + " G").font(.caption.weight(.bold)).foregroundStyle(Theme.textSecondary) }
                            }
                        }
                        .foregroundStyle(Theme.textPrimary)
                        .card(padding: Spacing.m, radius: Radius.m)
                    }
                    .buttonStyle(.pressable)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.turns")
    }
}

// MARK: - Sprünge

/// Sprünge des Tages wie bei Nieve: Flugzeit, Höhe und Landung je Sprung, dazu Punkte je Abfahrt.
private struct DayJumpsPage: View {
    let points: [TrackPoint]
    let runs: [Segment]
    let onSelect: (Int) -> Void

    var body: some View {
        let perRun: [(run: Int, jumps: [MotionTechnique.Jump])] = runs.enumerated().compactMap { i, run in
            guard run.endIndex < points.count, let tech = MotionTechnique.analyze(points[run.startIndex...run.endIndex]) else { return nil }
            return (i, tech.jumps)
        }
        let all = perRun.flatMap { r in r.jumps.map { (r.run, $0) } }
        VStack(alignment: .leading, spacing: Spacing.m) {
            if all.isEmpty {
                VStack(spacing: Spacing.m) {
                    SketchSkier().frame(width: 160, height: 110)
                    Text("Heute keine Sprünge erkannt. Sprünge misst die App mit den Bewegungssensoren.")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            } else {
                let best = all.max { $0.1.airtime < $1.1.airtime }!
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Wie hoch war das?").appText(.title).foregroundStyle(Theme.ink).markerMark()
                    HStack(spacing: Spacing.s) {
                        jumpFigure("Airtime", best.1.airtime.formatted(.number.precision(.fractionLength(1))), "s")
                        jumpFigure("Höhe", best.1.height.formatted(.number.precision(.fractionLength(1))), "m")
                        jumpFigure("Landung", best.1.landingG.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "–", "G")
                    }
                    Text("Bester Sprung in Abfahrt \(best.0 + 1)").font(.caption.weight(.bold)).foregroundStyle(Theme.textSecondary)
                }
                .card(fill: Theme.cobaltSoft)
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Sprünge je Abfahrt").appText(.eyebrow).foregroundStyle(Theme.textPrimary)
                    HStack(alignment: .bottom, spacing: Spacing.xs) {
                        ForEach(perRun, id: \.run) { r in
                            Button { onSelect(r.run) } label: {
                                VStack(spacing: 3) {
                                    ForEach(0..<r.jumps.count, id: \.self) { _ in
                                        Circle().fill(Theme.cobalt).frame(width: 9, height: 9)
                                    }
                                    Text("\(r.run + 1)").font(.caption2.weight(.bold)).foregroundStyle(Theme.textTertiary)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                    .frame(minHeight: 60, alignment: .bottom)
                }
                .card()
                ForEach(Array(all.enumerated()), id: \.offset) { k, item in
                    Button { onSelect(item.0) } label: {
                        HStack {
                            Image(systemName: "arrow.up.forward").font(.footnote.weight(.heavy)).foregroundStyle(Theme.ink)
                                .frame(width: 32, height: 32).background(Circle().fill(Theme.marker))
                            Text("Sprung \(k + 1) · Abfahrt \(item.0 + 1)").font(.subheadline.weight(.bold))
                            Spacer()
                            Text("\(item.1.airtime.formatted(.number.precision(.fractionLength(1)))) s").font(.subheadline.weight(.heavy)).monospacedDigit()
                        }
                        .foregroundStyle(Theme.textPrimary)
                        .card(padding: Spacing.m, radius: Radius.m)
                    }
                    .buttonStyle(.pressable)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.jumps")
    }

    private func jumpFigure(_ title: LocalizedStringKey, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).appText(.eyebrow).foregroundStyle(Theme.textSecondary)
            BigNumber(value: value, unit: unit, style: .metric)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Spacing.s, radius: Radius.m)
    }
}

// MARK: - Gebiet

/// Pisten und Lifte des Tages, neue Pisten und der Fortschritt im Skigebiet.
private struct DayAreaPage: View {
    @Environment(AppEnvironment.self) private var environment
    let day: SkiDayRecord
    let summary: DaySummary
    let resort: Resort?
    let onSelect: (MapSelection) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if let resort {
                let pistes = summary.pisteCounts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
                let lifts = summary.liftCounts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
                TileGrid(columns: 2) {
                    StatTile(title: "Pisten", value: "\(pistes.count)", systemImage: "flag.fill",
                             chart: .bars(pistes.map { Double($0.value) }))
                    StatTile(title: "Lifte", value: "\(lifts.count)", systemImage: "cablecar.fill",
                             chart: .bars(lifts.map { Double($0.value) }), tint: Theme.lift)
                }
                SectionTitle(title: "Pisten des Tages", systemImage: "flag.fill")
                FlowChips(items: pistes.map { (key: $0.key, title: resort.piste(forGroup: $0.key)?.ref ?? resort.title(forGroup: $0.key),
                                               color: resort.piste(forGroup: $0.key)?.difficulty.mapColor ?? Theme.run, count: $0.value) }) { key in
                    if let p = resort.piste(forGroup: key) { onSelect(.piste(p)) }
                }
                SectionTitle(title: "Lifte des Tages", systemImage: "cablecar.fill")
                VStack(spacing: 0) {
                    ForEach(lifts, id: \.key) { key, count in
                        Button {
                            if let l = resort.lift(forGroup: key) { onSelect(.lift(l)) }
                        } label: {
                            ElementCountRow(title: resort.title(forGroup: key), color: Theme.lift, count: count, icon: "cablecar")
                                .padding(.vertical, Spacing.s)
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .card(padding: Spacing.m)
            } else {
                Text("Für diesen Tag gibt es keine Skigebiets-Daten.").font(.footnote).foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.area")
    }
}

/// Pisten als Sticker-Chips in Zeilen: Nummer in der Pistenfarbe, darunter wie oft.
private struct FlowChips: View {
    let items: [(key: String, title: String, color: Color, count: Int)]
    let onTap: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: Spacing.s)], spacing: Spacing.s) {
            ForEach(items, id: \.key) { item in
                Button { onTap(item.key) } label: {
                    VStack(spacing: 0) {
                        Text(item.title).font(.system(.subheadline, weight: .heavy).width(.expanded)).lineLimit(1).minimumScaleFactor(0.5)
                        Text("\(item.count)×").font(.caption2.weight(.bold)).opacity(0.85)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).fill(item.color)
                        .overlay(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5)))
                }
                .buttonStyle(.pressable)
            }
        }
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
            Text("\(number)")
                .font(.system(.title3, weight: .light))
                .monospacedDigit()
                .foregroundStyle(segment.kind.color)
                .frame(width: 32, height: 32)
                .background(segment.kind.color.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("\(segment.kind.title) \(number) · \(segment.start.formatted(date: .omitted, time: .shortened))")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                if let elements {
                    Text(segment.kind == .run ? "Piste \(elements)" : elements)
                        .font(.caption)
                        .lineLimit(1)
                }
                HStack(spacing: Spacing.s + 2) {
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
                    Label("Große Karte", systemImage: "map").foregroundStyle(Theme.accent)
                }
                .accessibilityIdentifier("segment.map")
                Section {
                    StatGroup(title: "Zeit") {
                        StatCell(title: "Start", value: segment.start.formatted(date: .omitted, time: .standard))
                        StatCell(title: "Ende", value: segment.end.formatted(date: .omitted, time: .standard))
                        StatCell(title: "Dauer", value: Format.duration(segment.duration))
                        if let wait { StatCell(title: "Warten davor", value: Format.duration(wait), tint: Theme.queue) }
                    }
                    StatGroup(title: "Strecke und Tempo") {
                        StatCell(title: "Strecke", value: Format.distance(segment.distance))
                        StatCell(title: "Höchsttempo", value: Format.speed(segment.maxSpeed), highlight: Theme.record)
                        StatCell(title: "Durchschnitt", value: Format.speed(segment.averageSpeed))
                    }
                    StatGroup(title: "Höhe") {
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
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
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
    NavigationStack {
        PlaceholderView(title: "Tagesdetail", systemImage: "calendar", message: "Vorschau über „Saison“")
    }
    .environment(AppEnvironment.preview)
}

/// Hinweis, wenn die Höhe zeitweise aus dem GPS kam (KORREKTUR2 1.4).
enum AltitudeSourceNote {
    static func text(_ spans: [VerticalReanalysis.Span]) -> String? {
        guard !spans.isEmpty else { return nil }
        if spans.allSatisfy(\.noBarometer) { return String(localized: "Höhe aus GPS: Barometer fehlt oder reagiert nicht.") }
        let times = spans.prefix(3).map { s in
            "\(s.start.formatted(date: .omitted, time: .shortened))–\(s.end.formatted(date: .omitted, time: .shortened))"
        }.joined(separator: ", ")
        let more = spans.count > 3 ? " …" : ""
        if let k = spans.compactMap(\.slope).first {
            let value = (abs(k) < 0.05 ? 0 : k).formatted(.number.precision(.fractionLength(1)))
            return String(localized: "Höhe aus GPS (\(times)\(more)), Barometer reagierte nicht (k = \(value)).")
        }
        return String(localized: "Höhe aus GPS (\(times)\(more)), Barometer reagierte nicht.")
    }
}
