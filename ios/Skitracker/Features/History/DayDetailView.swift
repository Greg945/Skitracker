import SwiftData
import SwiftUI

/// Details eines Skitags im Stil von Nieve: Karte bildschirmfüllend mit dem Tag darauf, darüber ein
/// ziehbares Blatt (klein / mittel / groß) mit zwei Unter-Tabs: „Tag“ (die Zahlen) und „Fahrten“ (Abfahrten,
/// Lifte, Pisten). Schwünge und Sprünge stehen bei der jeweiligen Abfahrt.
/// Eine gewählte Abfahrt schwebt oben als Karte (Höhenprofil, Werte), Wischen wechselt.
struct DayDetailView: View {
    @Environment(AppEnvironment.self) private var environment
    let day: SkiDayRecord
    @State private var segments: [Segment]?
    /// Zu `segments` gerechnet, damit nicht jedes Zeichnen neu zählt.
    @State private var summary = DaySummary(segments: [])
    @State private var points: [TrackPoint] = []
    /// Zeiträume mit Höhe aus dem GPS (Barometer reagierte nicht, KORREKTUR2 1.4)
    @State private var altitudeSpans: [VerticalReanalysis.Span] = []
    @State private var standing: DayStanding?
    @State private var jumps = DayJumps()
    /// Pisten des Tages ohne Bewertung.
    @State private var toRate: [String] = []
    @State private var sharing = false
    @State private var editing = false
    @State private var addingPhotos = false
    @State private var confirmDelete = false
    @State private var page: Page = .overview
    @State private var detent: Detent = .medium
    @State private var selectedRun: Int?
    @State private var openRun: Int?
    /// Im Höhenverlauf gewählter Punkt, auf der Karte markiert
    @State private var profileSelection: Int?
    /// Auf der Karte angetippte Piste oder Lift: Blatt darüber, markiert, die Karte bleibt beweglich.
    @State private var mapSelection: MapSelection?
    @State private var highlight: MapHighlight?
    /// Im Höhenprofil des Pistenblatts gewählter Ort.
    @State private var pisteMarker: GeoPoint?
    /// Höhe des Tagesblatts vor dem Antippen.
    @State private var detentBefore: Detent?
    @Environment(\.dismiss) private var dismiss

    enum Page: Hashable { case overview, runs, data }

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
                if let i = selectedRun {
                    let runs = summary.runs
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
                Button { closePiste { sharing = true } } label: { Label("Teilen", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("detail.share")
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Korrigieren", systemImage: "scissors") { closePiste { editing = true } }
                    .accessibilityIdentifier("detail.edit")
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Fotos hinzufügen", systemImage: "photo.badge.plus") { closePiste { addingPhotos = true } }
                    .accessibilityIdentifier("detail.addPhotos")
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Skitag löschen", systemImage: "trash", role: .destructive) { closePiste { confirmDelete = true } }
                    .accessibilityIdentifier("detail.delete")
            }
        }
        .confirmationDialog("Skitag löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { deleteDay() }
                .accessibilityIdentifier("detail.confirmDelete")
        } message: {
            Text("Alle Fahrten, Trackpunkte und Fotos dieses Tages werden gelöscht. Das lässt sich nicht rückgängig machen (außer über ein Backup).")
        }
        .dayPhotoPicker(isPresented: $addingPhotos, dayID: day.id, dayStart: day.startDate)
        .sheet(isPresented: $sharing) { ShareDayView(day: day) }
        .sheet(isPresented: $editing, onDismiss: { Task { await load() } }) { DayEditView(day: day) }
        .elementSheet($mapSelection, resort: mapResort, marker: $pisteMarker)
        .onChange(of: mapSelection) { _, new in showHighlight(new) }
        .onChange(of: environment.router.tab) { mapSelection = nil }
        .onChange(of: openRun) { _, new in if new != nil { mapSelection = nil } }
        .onDisappear { mapSelection = nil }
        .navigationDestination(item: $openRun) { i in
            if summary.runs.indices.contains(i) {
                SegmentDetailView(title: "Abfahrt \(i + 1)", day: day, segment: summary.runs[i], wait: nil)
            }
        }
        .sensoryFeedback(.selection, trigger: selectedRun)
        .sensoryFeedback(.impact(weight: .light), trigger: detent)
        .task(id: day.id) { await load() }
    }

    private var mapResort: Resort? { environment.resort(id: day.resortID) ?? environment.defaultResort }

    /// Solange das Pistenblatt offen ist, macht das Tagesblatt der Karte Platz.
    private func showHighlight(_ new: MapSelection?) {
        highlight = new.flatMap { s in mapResort.map { MapHighlight(s, resort: $0) } }
        withAnimation(Motion.bouncy) {
            if new != nil, detentBefore == nil {
                detentBefore = detent
                detent = .small
            } else if new == nil, let before = detentBefore {
                detent = before
                detentBefore = nil
            }
        }
    }

    /// iOS zeigt nur ein Blatt auf einmal: Erst das Pistenblatt schließen, dann `next`.
    private func closePiste(then next: @escaping () -> Void) {
        guard mapSelection != nil else { return next() }
        mapSelection = nil
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            next()
        }
    }

    private func load() async {
        selectedRun = nil
        profileSelection = nil
        let track = await environment.repository.track(of: day)
        guard !Task.isCancelled, day.modelContext != nil else { return }
        let segments = track.segments
        self.segments = segments
        summary = DaySummary(segments: segments)
        toRate = day.mode == .ski ? RatePistesCard.unrated(segments, environment: environment) : []
        points = track.points
        altitudeSpans = track.spans
        let season = SkiSeason(containing: day.startDate)
        let others = ((try? environment.repository.allDays()) ?? []).filter {
            $0.id != day.id && !$0.isActive && $0.mode == .ski && SkiSeason(containing: $0.startDate) == season
        }
        standing = day.mode == .ski ? DayStanding(descent: day.descent, others: others.map(\.descent)) : nil
        let runs = summary.runs, all = track.points, tuning = day.mode.trackingTuning.motion
        let found = await Task.detached(priority: .userInitiated) { DayJumps(runs: runs, points: all, tuning: tuning) }.value
        if !Task.isCancelled { jumps = found }
    }

    // MARK: Karte

    @ViewBuilder
    private var mapLayer: some View {
        if let resort = mapResort, points.count >= 2, let segments {
            let runs = summary.runs
            let run = selectedRun.flatMap { runs.indices.contains($0) ? runs[$0].startIndex...runs[$0].endIndex : nil }
            let chosen = profileSelection.flatMap { points.indices.contains($0) ? points[$0] : nil }
            ResortMap(resort: resort,
                      track: MapTrack(points: points, segments: segments, revision: points.count &+ (run?.lowerBound ?? -1) &* 31,
                                      highlight: run, heatmap: run != nil,
                                      topSpeed: run == nil ? day.maxSpeed : nil),
                      fitToTrack: true, coveredBottom: detent.fraction,
                      marker: pisteMarker ?? chosen?.coordinate,
                      markerLabel: pisteMarker == nil ? chosen.map { Format.speed($0.speed) } : nil,
                      overlays: MapOverlays(highlight: highlight)) { mapSelection = $0 }
        } else {
            AlpineScene(showRun: true, fadeToPage: false)
        }
    }

    // MARK: Blatt

    private func panel(height: CGFloat) -> some View {
        DayPanel(height: height, detent: $detent) {
            panelHeader
            SegmentTabs(selection: $page, options: [(.overview, String(localized: "Tag"), "sun.max.fill"),
                                                    (.runs, String(localized: "Fahrten"), "figure.skiing.downhill"),
                                                    (.data, String(localized: "Daten"), "waveform.path.ecg")],
                        identifier: "detail.tabs")
        } content: {
            ScrollView {
                Group {
                    if let segments {
                        content(segments, summary)
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 160)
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
    }

    private var panelHeader: some View {
        HStack(alignment: .center, spacing: Spacing.s) {
            VStack(alignment: .leading, spacing: 0) {
                Text(day.startDate.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "de_AT"))))
                    .font(.system(.headline, weight: .heavy).width(.expanded))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("\(day.startDate.clockTime)–\((day.endDate ?? day.startDate).clockTime)")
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
                .buttonStyle(RoundIconButtonStyle(dark: true))
                .accessibilityLabel("Tag abspielen")
                .accessibilityIdentifier("detail.replay")
            }
            NavigationLink {
                DayMapView(day: day)
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(RoundIconButtonStyle())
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
        case .runs: DayRunsCards(day: day, segments: segments, summary: summary, resort: resort, onShow: selectRun) { mapSelection = $0 }
        case .data: DayDataPage(day: day, points: points, segments: segments)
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
                    Text("bergab")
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
            if let standing {
                Label(standing.text, systemImage: standing.rank == 1 ? "trophy.fill" : "chart.bar.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(standing.rank == 1 ? Theme.markerInk : Theme.textSecondary)
                    .accessibilityIdentifier("detail.standing")
            }
            DayPhotoStrip(dayID: day.id) { PhotoPlace.title(at: $0, segments: segments, points: points, resort: resort) }
            TileGrid(columns: 3) {
                StatTile(title: "Spitze", value: Format.speed(day.maxSpeed))
                StatTile(title: "Strecke", value: Format.distance(day.distance))
                StatTile(title: "Lifte", value: "\(summary.lifts.count)")
            }
            if !segments.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text("Wie die Zeit verging").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                    SegmentTimeline(segments: segments)
                    ForEach(SegmentKind.allCases.filter { summary.time($0) >= 60 }, id: \.self) { kind in
                        HStack(spacing: Spacing.s) {
                            Circle().fill(kind.color).frame(width: 10, height: 10)
                            Text(kind.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                            Spacer()
                            Text(Format.hoursMinutes(summary.time(kind))).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(Theme.textPrimary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .card()
            }
            if points.count > 2 {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Höhenverlauf").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                    DayProfileChart(points: points, segments: segments, selection: $profileSelection)
                        .padding(.top, Spacing.s)   // die Werte der gewählten Stelle legen sich über die Überschrift
                        .zIndex(1)
                    if let note = AltitudeSourceNote.text(altitudeSpans) {
                        Banner(text: note, systemImage: "barometer")
                            .accessibilityIdentifier("detail.altitudeSource")
                    }
                }
                .card()
            }
            if !jumps.isEmpty { DayJumpsCard(jumps: jumps) { openRun = $0 } }
            if !toRate.isEmpty { RatePistesCard(keys: toRate) }
            if !day.edits.isEmpty {
                Label("Von Hand korrigiert", systemImage: "scissors").font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            }
        }
    }
}

// MARK: - Sprünge

/// Die längsten Sprünge des Tages. Antippen öffnet die Abfahrt, dort stehen alle.
private struct DayJumpsCard: View {
    let jumps: DayJumps
    let onOpen: (Int) -> Void

    private func number(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1))) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("Sprünge").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(jumps.entries.count) · \(number(jumps.totalAirtime)) s in der Luft")
                    .font(.subheadline.weight(.bold)).foregroundStyle(Theme.textSecondary)
            }
            ForEach(jumps.longest(3)) { entry in
                Button { onOpen(entry.run) } label: {
                    HStack(spacing: Spacing.m) {
                        JumpDot()
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(number(entry.jump.airtime)) s in der Luft").font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                            Text("Abfahrt \(entry.run + 1) · \(Format.distance(entry.jump.distance)) weit")
                                .font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                        }
                        Spacer(minLength: Spacing.s)
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
                    }
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Öffnet die Abfahrt")
            }
        }
        .monospacedDigit()
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.jumps")
    }
}

// MARK: - Ziehbares Blatt

/// Das Tagesblatt mit Griff. Eine eigene Ansicht, weil sich beim Ziehen nur die Höhe ändert: Karte, Zahlen und Diagramme
/// darin werden dabei nicht neu gerechnet, das Blatt folgt dem Finger ohne Ruckeln.
private struct DayPanel<Header: View, Content: View>: View {
    let height: CGFloat
    @Binding var detent: DayDetailView.Detent
    let header: Header
    let content: Content
    @GestureState private var drag: CGFloat = 0

    init(height: CGFloat, detent: Binding<DayDetailView.Detent>, @ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content) {
        self.height = height
        _detent = detent
        self.header = header()
        self.content = content()
    }

    var body: some View {
        let base = height * detent.fraction
        let h = min(max(base - drag, height * 0.18), height * 0.95)
        VStack(spacing: 0) {
            VStack(spacing: Spacing.s) {
                Capsule().fill(Theme.ink).frame(width: 44, height: 5).padding(.top, Spacing.s)
                header
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .updating($drag) { v, state, _ in state = v.translation.height }
                .onEnded { v in
                    let target = base - v.predictedEndTranslation.height
                    let next = DayDetailView.Detent.allCases.min { abs($0.fraction * height - target) < abs($1.fraction * height - target) } ?? .medium
                    withAnimation(Motion.bouncy) { detent = next }
                })
            content
        }
        .frame(height: h)
        .frame(maxWidth: .infinity)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: Radius.xl, topTrailingRadius: Radius.xl, style: .continuous)
                .fill(Theme.sky(Theme.page))
                .overlay(UnevenRoundedRectangle(topLeadingRadius: Radius.xl, topTrailingRadius: Radius.xl, style: .continuous)
                    .strokeBorder(Theme.outline, lineWidth: Sticker.border))
                .ignoresSafeArea(edges: .bottom)
        }
        .animation(drag == 0 ? Motion.bouncy : nil, value: h)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.panel")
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
                Text(run.start.clockTime).font(.caption.weight(.bold)).foregroundStyle(Theme.textSecondary)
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
                    .buttonStyle(RoundIconButtonStyle(size: 40))
                    .accessibilityLabel("Schließen")
            }
            .foregroundStyle(Theme.textPrimary)
            RunProfileSparkline(points: points, range: run.startIndex...min(run.endIndex, max(points.count - 1, 0)))
                .frame(height: 44)
            HStack(alignment: .top, spacing: Spacing.m) {
                FigureLabel(value: Format.speed(run.maxSpeed), title: "Spitze")
                FigureLabel(value: Format.altitude(run.descent), title: "Bergab")
                FigureLabel(value: Format.duration(run.duration), title: "Zeit")
            }
            HStack {
                Button { onStep(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(RoundIconButtonStyle()).disabled(number == 1).opacity(number == 1 ? 0.3 : 1)
                Spacer()
                Button(action: onOpen) {
                    Label("Analyse öffnen", systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, Spacing.l).frame(height: 44)
                        .background { CapsuleSticker(fill: Theme.marker, offset: 2) }
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("detail.float.open")
                Spacer()
                Button { onStep(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(RoundIconButtonStyle()).disabled(number == count).opacity(number == count ? 0.3 : 1)
            }
        }
        .card(padding: Spacing.m, raised: true)
        .gesture(DragGesture(minimumDistance: 20).onEnded { v in
            if v.translation.width < -50 { onStep(1) } else if v.translation.width > 50 { onStep(-1) }
        })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.float")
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
    /// Live-Daten der laufenden Aufnahme; nil = gespeicherter Tag.
    var data: TrackData?
    /// Abfahrt auf der Karte zeigen (nil = keine Karte dahinter).
    var onShow: ((Int) -> Void)?
    var onSelect: (MapSelection) -> Void = { _ in }
    @State private var group: ListGroup = .runs
    @State private var selectedBar: Int?

    private enum ListGroup: Hashable { case runs, lifts, pistes }

    private var options: [(value: ListGroup, title: String)] {
        var out: [(value: ListGroup, title: String)] = []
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
            case .runs:
                if summary.runs.count > 1 {
                    RunsBarChart(runs: summary.runs, resort: resort, title: "Höhenmeter", selected: $selectedBar) { onShow?($0) }
                        .card(padding: Spacing.m)
                }
                ForEach(Array(summary.runs.enumerated()), id: \.element.id) { i, run in
                    NavigationLink {
                        SegmentDetailView(title: "Abfahrt \(i + 1)", day: day, segment: run, wait: nil, data: data)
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
                        SegmentDetailView(title: "Liftfahrt \(i + 1)", day: day, segment: lift, wait: wait, data: data)
                    } label: {
                        SegmentCard(number: i + 1, segment: lift, wait: wait, resort: resort)
                    }
                    .buttonStyle(.pressable)
                }
            case .pistes:
                if let resort {
                    let pistes = summary.pisteCounts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
                    FlowChips(items: pistes.map { (key: $0.key, title: resort.piste(forGroup: $0.key)?.ref ?? resort.title(forGroup: $0.key),
                                                   color: resort.piste(forGroup: $0.key)?.difficulty.mapColor ?? Theme.cobalt, count: $0.value) }) { key in
                        if let p = resort.piste(forGroup: key) { onSelect(.piste(p)) }
                    }
                    .accessibilityElement(children: .contain)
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
                .foregroundStyle(segment.kind == .run ? Theme.onFill(piste?.difficulty.mapColor ?? Theme.cobalt) : Theme.marker)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(segment.kind == .run ? (piste?.difficulty.mapColor ?? Theme.cobalt) : Theme.ink)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5)))
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    Spacer()
                    Text(segment.start.clockTime).font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
                }
                HStack(spacing: Spacing.s) {
                    Text(Format.duration(segment.duration))
                    if segment.kind == .lift {
                        Text("\(segment.isDownhillRide ? "↓" : "↑") \(Format.altitude(segment.rideElevation))")
                        if let wait { Label(Format.duration(wait), systemImage: "hourglass").labelStyle(CompactLabelStyle()).accessibilityLabel("Angestanden \(Format.duration(wait))") }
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

    /// Weiß auf Pistenfarben, Tinte nur auf dem hellen Orange der Skirouten.
    private var title: String {
        guard let resort, let key = segment.primaryKey else { return "\(segment.kind.title) \(number)" }
        return resort.title(forGroup: key)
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
                        Text("\(item.count)×").font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(Theme.onFill(item.color))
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

/// Statistik einer einzelnen Abfahrt oder Liftfahrt.
struct SegmentDetailView: View {
    @Environment(AppEnvironment.self) private var environment
    let title: String
    let day: SkiDayRecord
    let segment: Segment
    let wait: TimeInterval?
    /// Punkte und Abschnitte direkt (laufende Aufnahme); sonst aus dem Speicher.
    var data: TrackData?
    @State private var comparison: PisteComparison?
    @State private var duel: RunDuel?
    /// Gefälle an der schnellsten Stelle (nur Abfahrten).
    @State private var slope: TopSpeedSlope?

    var body: some View {
        let resort = environment.resort(id: data?.resortID ?? day.resortID) ?? (data != nil ? environment.defaultResort : nil)
        PageScroll(spacing: Spacing.m) {
            RunAnalysisSection(day: day, segment: segment, data: data) {
                figures
                if let comparison, let resort { PisteComparisonRow(comparison: comparison, title: resort.title(forGroup: comparison.key)) }
            }
            if let duel, let comparison { RunDuelCard(duel: duel, otherDate: comparison.bestOtherDate) }
            if let resort, let matches = segment.matches, !matches.isEmpty { elements(matches, resort) }
            FoldCard("Alle Zahlen", identifier: "segment.numbers") { numbers } footer: {
                Text(slope == nil ? "\(segment.pointCount) GPS-Punkte"
                     : "\(segment.pointCount) GPS-Punkte. Das GPS misst waagrecht, am Hang ist man etwas schneller: geschätzt aus dem Gefälle des Geländes. „Spitze“ bleibt der gemessene Wert.")
            }
        }
        .background { AppBackground() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("segment.detail")
        .task(id: segment.start) {
            comparison = await compare()
            let points = if let data { data.points } else { await environment.repository.track(of: day).points }
            guard !Task.isCancelled else { return }
            if let terrain = environment.terrain(resortID: data?.resortID ?? day.resortID ?? "") {
                slope = TopSpeedSlope(segment, points: points, terrain: terrain)
            }
            duel = await loadDuel(points)
        }
    }

    private func loadDuel(_ points: [TrackPoint]) async -> RunDuel? {
        guard let c = comparison else { return nil }
        let repository = environment.repository, segment = segment
        // Kein gespeicherter Tag = die andere Fahrt gehört zur laufenden Aufnahme.
        var others = points
        if c.bestOtherDay != day.id, let other = (try? repository.day(id: c.bestOtherDay)) ?? nil { others = await repository.track(of: other).points }
        let otherPoints = others
        return await Task.detached(priority: .userInitiated) {
            guard let a = segment.points(on: c.key, of: points), let b = c.bestOtherSegment.points(on: c.key, of: otherPoints) else { return nil }
            // Unter 1 s Unterschied sagt der Vergleich nichts, so genau ist das GPS nicht.
            return RunDuel(a, against: b).flatMap { duel in duel.samples.contains { abs($0.gap) >= 1 } ? duel : nil }
        }.value
    }

    private func compare() async -> PisteComparison? {
        guard segment.kind == .run else { return nil }
        let repository = environment.repository
        let days = ((try? repository.allDays()) ?? []).filter { !$0.isActive && $0.mode == .ski }
        await repository.prepareSegments(of: days)
        guard !Task.isCancelled else { return nil }
        var inputs = days.filter { $0.modelContext != nil }.map { RecordBook.DayInput(id: $0.id, date: $0.startDate, segments: repository.segments(of: $0)) }
        if let data { inputs.append(.init(id: UUID(), date: segment.start, segments: data.segments)) }   // läuft gerade
        return PisteComparison(run: segment, days: inputs)
    }

    /// Vier Werte, die jeder sehen will.
    private var figures: some View {
        TileGrid(columns: 2) {
            if segment.kind == .lift {
                StatTile(title: "Fahrzeit", value: Format.duration(segment.duration), systemImage: "clock")
                StatTile(title: "Angestanden", value: wait.map(Format.duration) ?? String(localized: "gar nicht"), systemImage: "hourglass")
                StatTile(title: segment.isDownhillRide ? "Talfahrt" : "Bergauf", value: Format.altitude(segment.rideElevation),
                         systemImage: segment.isDownhillRide ? "arrow.down.right" : "arrow.up.right")
                StatTile(title: "Strecke", value: Format.distance(segment.distance), systemImage: "ruler")
            } else {
                StatTile(title: "Spitze", value: Format.speed(segment.maxSpeed), systemImage: "gauge.with.dots.needle.67percent")
                StatTile(title: "Bergab", value: Format.altitude(segment.descent), systemImage: "arrow.down.right", fill: Theme.violetSoft)
                StatTile(title: "Zeit", value: Format.duration(segment.duration), systemImage: "clock")
                StatTile(title: "Strecke", value: Format.distance(segment.distance), systemImage: "ruler")
            }
        }
    }

    private func elements(_ matches: [ElementMatch], _ resort: Resort) -> some View {
        FoldCard(segment.kind == .lift ? "Lift" : "Pisten",
                 summary: matches.compactMap(\.key).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                     .map { segment.kind == .lift ? resort.title(forGroup: $0) : resort.piste(forGroup: $0)?.ref ?? "–" }.joined(separator: " → "),
                 identifier: "segment.elements") {
            ForEach(Array(matches.enumerated()), id: \.offset) { _, m in
                HStack(spacing: Spacing.s) {
                    PisteDot(color: segment.kind == .lift ? Theme.lift : m.key.flatMap { resort.piste(forGroup: $0)?.difficulty.mapColor } ?? Theme.pisteGrey)
                    Text(m.key.map(resort.title(forGroup:)) ?? String(localized: "Abseits der Pisten")).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(Format.distance(m.distance)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.textSecondary)
                }
                .foregroundStyle(Theme.textPrimary)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var numbers: some View {
        StatGrid {
            StatCell(title: "Start", value: segment.start.clockTime, detail: Format.altitude(segment.startAltitude))
            StatCell(title: "Ende", value: segment.end.clockTime, detail: Format.altitude(segment.endAltitude))
            StatCell(title: "Durchschnitt", value: Format.speed(segment.averageSpeed))
            if segment.kind == .lift {
                StatCell(title: "Höchsttempo", value: Format.speed(segment.maxSpeed))
            } else if segment.ascent > 0 {
                StatCell(title: "Gegenanstiege", value: Format.altitude(segment.ascent))
            }
            if let slope {
                StatCell(title: "Gefälle bei der Spitze", value: "\(Int(slope.gradient.rounded())) %")
                StatCell(title: "Spitze am Hang", value: "≈ " + Format.speed(slope.speed))
            }
        }
    }
}

/// „Deine schnellste von 6 Fahrten“ bzw. „0:12 hinter deiner Bestzeit“, auf derselben Piste.
struct PisteComparisonRow: View {
    let comparison: PisteComparison
    let title: String

    var body: some View {
        let c = comparison
        HStack(spacing: Spacing.m) {
            Image(systemName: c.isBest ? "trophy.fill" : "stopwatch")
                .font(.headline).foregroundStyle(c.isBest ? Theme.markerInk : Theme.accentText)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(c.isBest ? "Deine schnellste Fahrt auf \(title)" : "\(Format.duration(c.gap)) hinter deiner Bestzeit auf \(title)")
                    .font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                Text(detail).font(.footnote).monospacedDigit().foregroundStyle(Theme.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(Spacing.m)
        .background(c.isBest ? Theme.markerSoft : Theme.cobaltSoft, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("run.comparison")
    }

    private var detail: String {
        let c = comparison
        let day = c.bestOtherDate.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "de_AT")))
        return c.isBest
            ? String(localized: "\(Format.duration(c.duration)), bisher \(Format.duration(c.bestOther)) am \(day)")
            : String(localized: "\(Format.duration(c.duration)), Platz \(c.rank) von \(c.count). Bestzeit \(Format.duration(c.bestOther)) am \(day)")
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
        if spans.allSatisfy(\.noBarometer) { return String(localized: "Höhe aus GPS: Barometer ist aus, fehlt oder reagiert nicht.") }
        let times = spans.prefix(3).map { s in
            "\(s.start.clockTime)–\(s.end.clockTime)"
        }.joined(separator: ", ")
        let more = spans.count > 3 ? " …" : ""
        if let k = spans.compactMap(\.slope).first {
            let value = (abs(k) < 0.05 ? 0 : k).formatted(.number.precision(.fractionLength(1)))
            return String(localized: "Höhe aus GPS (\(times)\(more)), Barometer reagierte nicht (k = \(value)).")
        }
        return String(localized: "Höhe aus GPS (\(times)\(more)), Barometer war aus oder reagierte nicht.")
    }
}
