import SwiftUI

/// Tafel auf „Heute“. Ein Bedienweg: der Griff oben (tippen oder ziehen).
/// Klein = eine Zeile, normal = das Wichtigste, groß = alle Werte, Fahrten und Technik zum Scrollen.
struct TodayBoard: View {
    enum Size: Int, Comparable {
        case small, normal, large
        static func < (a: Size, b: Size) -> Bool { a.rawValue < b.rawValue }
    }

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openURL) private var openURL
    @Binding var size: Size
    let maxHeight: CGFloat
    let attribution: String?
    /// Unter dem Plakat steht nur, was das Plakat nicht schon sagt.
    var poster = false
    let onStop: () -> Void
    let onOpenRuns: () -> Void
    @State private var selectedRun: Int?
    @State private var showsAllNotes = false
    /// Pisten der fertigen Abfahrten, je Startzeit.
    @State private var runMatches: [Date: DayAnalyzer.FinishedRun] = [:]

    private var tracking: TrackingService { environment.tracking }
    private var isRecording: Bool { tracking.state == .recording }

    var body: some View {
        Group {
            if poster, isRecording, size != .large { posterBoard } else { fullBoard }
        }
        .gesture(DragGesture(minimumDistance: 12).onEnded { v in
            if v.translation.height > 40 { step(-1) } else if v.translation.height < -40 { step(1) }
        })
        .animation(Motion.enter, value: size)
        .task(id: tracking.segments.dropLast().last { $0.kind == .run }?.end) {   // auch wenn sich ihr Ende noch verschiebt
            guard isRecording, let resort = environment.defaultResort else { return }
            let matches = await tracking.matchFinishedRuns(known: runMatches, resort: resort)
            if !Task.isCancelled { runMatches = matches }
        }
        .sensoryFeedback(.selection, trigger: size)
        .onChange(of: size) { showsAllNotes = false }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.board")
    }

    /// Schriftzeile des Plakats: Hinweise und letzte Abfahrt auf Papier, darunter nachtblau der Knopf zum Beenden.
    private var posterBoard: some View {
        VStack(spacing: 0) {
            Group(subviews: urgentNotes) { ForEach($0.prefix(1)) { $0 } }
            if showsLastRun {
                VStack(alignment: .leading, spacing: 0) {
                    LastRunRow(runs: tracking.summary.runs.map(matched), onOpen: onOpenRuns)
                    if let prompt = environment.ratingPrompt.current { RateRunRow(keys: prompt.keys) }
                    if let lift = tracking.liftStatus, !lift.endsAtMiddleStation { LiftExitsRow(key: lift.key).padding(.bottom, Spacing.xs) }
                }
                .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.s)
                .frame(maxWidth: .infinity)
                .background(Theme.paper)
                .transition(.swap)
            }
            VStack(spacing: 0) {
                Button { withAnimation(Motion.enter) { size = .large } } label: {
                    HStack {
                        Text(Format.runs(tracking.summary.runs.count)).accessibilityIdentifier("today.runs")
                        Spacer()
                        Label("Mehr", systemImage: "chevron.up")
                    }
                    .font(.body.weight(.semibold)).monospacedDigit()
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("today.expand")
                Button(action: onStop) {
                    HStack {
                        Text("Skitag beenden").font(.title2.weight(.bold))
                        Spacer()
                        Text("\(Int(tracking.skiDescent.rounded()).formatted(.number.locale(Locale(identifier: "de_DE")))) Hm").font(.title3.weight(.medium)).monospacedDigit()
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(minHeight: 56)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("today.stop")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .padding(.horizontal, Spacing.l)
            .padding(.bottom, Spacing.xs)
            .background(Theme.night)
        }
        .animation(Motion.enter, value: showsLastRun)
        .animation(Motion.enter, value: environment.ratingPrompt.current)
    }

    private var fullBoard: some View {
        VStack(spacing: Spacing.m) {
            grabber
            if isRecording {
                switch size {
                case .small:
                    mostUrgentNote
                    compactLive
                case .normal:
                    capped {
                        notes
                        liveContent
                    }
                    stopButton
                case .large:
                    ScrollView {
                        VStack(alignment: .leading, spacing: Spacing.m) {
                            notes
                            liveContent
                            moreContent
                        }
                        .padding(.horizontal, 1)
                    }
                    .scrollIndicators(.hidden)
                    .frame(maxHeight: maxHeight)
                    stopButton
                }
            } else {
                if size == .small { mostUrgentNote } else { capped { idleContent } }
                startControl
            }
            if let attribution {
                Text(attribution)
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("map.attribution")
            }
        }
        .padding(.top, -Spacing.s)
        .card(padding: Spacing.l)
    }

    /// Griff, Knopf, Quellenangabe und Ränder: So viel braucht die Tafel außer ihrem Inhalt.
    static let fixedHeight: CGFloat = 170

    /// So hoch wie der Inhalt, aber nie höher als der Platz: Dann lässt er sich scrollen, und der Knopf darunter bleibt sichtbar.
    private func capped(@ViewBuilder _ content: () -> some View) -> some View {
        let stack = VStack(alignment: .leading, spacing: Spacing.m, content: content)
        return CappedHeight(maxHeight: maxHeight) {
            ViewThatFits(in: .vertical) {
                stack
                ScrollView { stack.padding(.horizontal, 1) }.scrollIndicators(.visible)
            }
        }
    }

    /// Vor dem Start gibt es nur klein und normal.
    private var largest: Size { isRecording ? .large : .normal }

    private func step(_ delta: Int) {
        let next = Size(rawValue: min(max(size.rawValue + delta, 0), largest.rawValue)) ?? .normal
        withAnimation(Motion.enter) { size = next }
    }

    private var grabber: some View {
        Button {
            // Hinauf, bis alles zu sehen ist, dann wieder auf normal.
            withAnimation(Motion.enter) { size = size == largest ? (largest == .large ? .normal : .small) : Size(rawValue: size.rawValue + 1)! }
        } label: {
            HStack(spacing: Spacing.xs) {
                if isRecording, size != .small {
                    Text(size == .large ? "Weniger" : "Mehr")
                    Image(systemName: size == .large ? "chevron.down" : "chevron.up")
                } else {
                    Rectangle().fill(Theme.ink).frame(width: 40, height: 5)
                }
            }
            .font(.footnote.weight(.bold))
            .foregroundStyle(Theme.accentText)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(size == largest ? "Tafel verkleinern" : "Tafel vergrößern")
        .accessibilityIdentifier("today.expand")
    }

    // MARK: Vor dem Start

    private var idleContent: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            notes
            if environment.weather.isAvailable { WeatherStrip() }
            ForEach(environment.friendsOnMountain.prefix(2)) { FriendRow(pin: $0) }
            if environment.friendsOnMountain.count > 2 {
                Text("und \(environment.friendsOnMountain.count - 2) weitere am Berg")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    @ViewBuilder
    private var startControl: some View {
        if tracking.state == .starting {
            HStack(spacing: Spacing.s) {
                ProgressView().tint(Theme.accent)
                Text("Starte …").foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 56)
        } else {
            SwipeStartButton(title: "Skitag starten", identifier: "today.start") {
                Task { await tracking.start() }
            }
        }
    }

    // MARK: Aufnahme

    /// Eine Zeile: Tempo, Tätigkeit und Abfahrten.
    private var compactLive: some View {
        let kmh = Int((tracking.metrics.currentSpeed * 3.6).rounded())
        return HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            activityDot
            Text("\(kmh)")
                .font(.system(.title, weight: .heavy).width(.expanded))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .contentTransition(.numericText(value: Double(kmh)))
            Text("km/h").font(.subheadline.weight(.bold)).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text("\(Format.runs(tracking.summary.runs.count)) · \(Format.altitude(tracking.skiDescent))")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, Spacing.xs)
        .contentShape(Rectangle())
        .onTapGesture { step(1) }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today.compact")
    }

    private var activityDot: some View {
        Rectangle().fill(tracking.currentActivity?.color ?? Theme.danger)
            .frame(width: 10, height: 10)
            .overlay(Rectangle().strokeBorder(Theme.outline, lineWidth: 1.5))
    }

    /// Das Wichtigste auf einen Blick: was gerade passiert, Tempo, drei Tageswerte.
    private var liveContent: some View {
        let m = tracking.metrics
        return VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                activityDot
                Text(tracking.currentActivity?.activityTitle ?? String(localized: "Aufzeichnung läuft"))
                    .foregroundStyle(Theme.textPrimary)
                    .contentTransition(.opacity)
                    .accessibilityIdentifier("today.activity")
                if let piste = tracking.currentPiste.flatMap({ environment.defaultResort?.piste(forGroup: $0) }), let ref = piste.ref, !ref.isEmpty {
                    PisteNumber(ref: ref, difficulty: piste.difficulty)
                        .accessibilityLabel("Piste \(ref)")
                        .accessibilityIdentifier("today.piste")
                }
                Spacer()
                Text(Format.timer(m.elapsed))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
            }
            .font(.subheadline.weight(.bold))
            if let lift = tracking.liftStatus {
                LiftProgressRow(status: lift).transition(.swap)
                // An der Mittelstation steigt kaum jemand aus.
                if !lift.endsAtMiddleStation { LiftExitsRow(key: lift.key).transition(.swap) }
            }
            // Im Lift zählt die Abfahrt davor, nicht das Tempo der Gondel.
            if showsLastRun {
                VStack(alignment: .leading, spacing: 0) {
                    LastRunRow(runs: tracking.summary.runs.map(matched), onOpen: onOpenRuns)
                    if let prompt = environment.ratingPrompt.current { RateRunRow(keys: prompt.keys) }
                }
                .padding(.horizontal, Spacing.m).padding(.vertical, Spacing.xs)
                .background(Theme.field, in: Rectangle())
                .transition(.swap)
            } else {
                SpeedReadout(speed: m.currentSpeed, maxSpeed: tracking.topSpeed).transition(.swap)
            }
            HStack(alignment: .top, spacing: Spacing.m) {
                FigureLabel(value: "\(tracking.summary.runs.count)", title: "Abfahrten")
                    .accessibilityIdentifier("today.runs")
                FigureLabel(value: Format.altitude(tracking.skiDescent), title: "Bergab")
                if showsLastRun {
                    FigureLabel(value: Format.speed(tracking.topSpeed), title: "Höchsttempo").transition(.swap)
                } else {
                    FigureLabel(value: Format.distance(m.distance), title: "Strecke").transition(.swap)
                        .accessibilityIdentifier("today.distance")
                }
            }
        }
        .padding(.horizontal, Spacing.xs)
        .animation(Motion.enter, value: tracking.liftStatus == nil)
        .animation(Motion.enter, value: showsLastRun)
        .animation(Motion.enter, value: environment.ratingPrompt.current)
    }

    /// Im Lift, beim Anstehen und in der Pause ist Zeit zum Schauen.
    private var showsLastRun: Bool {
        [.lift, .queue, .pause].contains(tracking.currentActivity) && !tracking.summary.runs.isEmpty
    }

    private func matched(_ run: Segment) -> Segment {
        var run = run
        if let known = runMatches[run.start], known.end == run.end { run.matches = known.matches }
        return run
    }

    /// Alles Weitere beim Hochziehen, von oben nach unten.
    @ViewBuilder
    private var moreContent: some View {
        let m = tracking.metrics, summary = tracking.summary
        // Kommt man ohne Lift heim, gibt es nichts zu beachten.
        if environment.wayHome.info?.lift != nil || environment.wayHome.info == nil { WayHomeRow() }
        Grid(alignment: .leading, horizontalSpacing: Spacing.m, verticalSpacing: Spacing.m) {
            GridRow {
                FigureLabel(value: "\(summary.lifts.count)", title: "Lifte")
                FigureLabel(value: Format.altitude(m.ascent), title: "Bergauf")
                FigureLabel(value: Format.altitude(m.currentAltitude), title: "Höhe")
            }
            GridRow {
                FigureLabel(value: Format.speed(m.averageMovingSpeed), title: "Ø in Bewegung")
                FigureLabel(value: Format.hoursMinutes(m.movingTime), title: "In Bewegung")
                if let battery = tracking.batteryOutlook {
                    FigureLabel(value: "≈ " + battery.lastsUntil.clockTime, title: "Akku reicht bis")
                        .accessibilityIdentifier("today.battery")
                } else {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                }
            }
        }
        .padding(.horizontal, Spacing.xs)   // auf einer Linie mit den drei Werten darüber
        if !summary.runs.isEmpty {
            if summary.runs.count > 1 {   // ein Balken allein vergleicht nichts
                RunsBarChart(runs: summary.runs.map(matched), resort: environment.defaultResort, selected: $selectedRun) { _ in onOpenRuns() }
                    .insetPanel(padding: Spacing.m)
            }
            LiveRunsCard()
        }
        if tracking.technique.hasData { LiveTechniqueCard() }
        LiveMeasurementCard()
        Label("\(tracking.powerState.title) · \(environment.power.power.activeProfile().title)",
              systemImage: tracking.powerState.systemImage)
            .font(.caption)
            .foregroundStyle(Theme.textTertiary)
            .accessibilityIdentifier("today.power")
    }

    private var stopButton: some View {
        Button(role: .destructive, action: onStop) {
            Label("Skitag beenden", systemImage: "stop.fill")
        }
        .buttonStyle(SecondaryButtonStyle(tint: Theme.danger))
        .accessibilityIdentifier("today.stop")
    }

    // MARK: Hinweise

    /// So viele Hinweise stehen auf der normalen Tafel, sonst verdecken sie die Karte.
    private static let shownNotes = 2

    /// Die wichtigsten Hinweise, der Rest auf Antippen (hochgezogen immer alle).
    private var notes: some View {
        Group(subviews: allNotes) { all in
            let shown = size == .large || showsAllNotes || all.count <= Self.shownNotes ? all.count : Self.shownNotes
            ForEach(all.prefix(shown)) { $0 }
            if shown < all.count {
                let more = all.count - shown
                Button {
                    withAnimation(Motion.enter) { showsAllNotes = true }
                } label: {
                    Label(more == 1 ? "1 weiterer Hinweis" : "\(more) weitere Hinweise", systemImage: "chevron.down")
                        .font(.footnote.weight(.bold)).foregroundStyle(Theme.accentText)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("today.moreNotes")
            }
        }
    }

    /// Auf der kleinen Tafel höchstens einer: Wer sie klein lässt, darf trotzdem nichts Dringendes verpassen.
    private var mostUrgentNote: some View {
        Group(subviews: urgentNotes) { ForEach($0.prefix(1)) { $0 } }
    }

    /// Nur was jetzt zählt, je eine Zeile, das Wichtigste zuerst.
    @ViewBuilder
    private var allNotes: some View {
        urgentNotes
        information
    }

    /// Hier muss man etwas tun: Menschen, Datenverlust, Heimweg, Akku.
    @ViewBuilder
    private var urgentNotes: some View {
        FriendFallBanner()
        if environment.settings.replayFileName == nil, let problem = environment.permissions.locationProblem {
            Button { openURL(URL(string: UIApplication.openSettingsURLString)!) } label: {
                Banner(text: problem.text, systemImage: "location.slash.fill", tint: Theme.danger)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet die iOS-Einstellungen")
            .accessibilityIdentifier("today.locationProblem")
        }
        if let storage = environment.storageError {
            Banner(text: String(localized: "Speicher nicht verfügbar, Skitage werden nicht gesichert: \(storage)"),
                   systemImage: "externaldrive.badge.exclamationmark", tint: Theme.danger)
        }
        if let error = tracking.errorMessage {
            Banner(text: error, systemImage: "exclamationmark.triangle", tint: Theme.danger)
        }
        if let info = environment.wayHome.info, info.lift != nil, (0...(size == .small ? 1800 : 3600)).contains(info.remaining(at: .now)), isRecording, size != .large {
            WayHomeRow()
        }
        if isRecording, let battery = tracking.batteryOutlook, battery.isTooShort {
            Banner(text: environment.power.power.activeProfile() == .batterySaver || tracking.savingReason != nil
                       ? String(localized: "Der Akku reicht nur bis etwa \(battery.lastsUntil.clockTime).")
                       : String(localized: "Der Akku reicht nur bis etwa \(battery.lastsUntil.clockTime). Der Akku-Sparer in den Einstellungen hilft."),
                   systemImage: "battery.25percent", tint: Theme.warning)
                .accessibilityIdentifier("today.batteryShort")
        }
    }

    @ViewBuilder
    private var information: some View {
        if let warning = environment.storageWarning {
            Banner(text: warning, systemImage: "internaldrive", tint: Theme.warning)
                .accessibilityIdentifier("today.lowStorage")
        }
        if environment.settings.replayFileName == nil, environment.permissions.locationProblem == nil, isRecording, tracking.metrics.pointCount == 0 {
            Banner(text: String(localized: "Suche GPS … Am besten kurz unter freiem Himmel warten."), systemImage: "location.magnifyingglass", tint: Theme.accent)
                .accessibilityIdentifier("today.searchingGPS")
        }
        if isRecording, let accuracy = tracking.poorReception {
            Banner(text: String(localized: "GPS seit einigen Minuten nur auf ±\(Int(accuracy.rounded())) m genau. Trag das iPhone weiter außen, nicht unter Rucksack oder Metall."),
                   systemImage: "location.slash", tint: Theme.warning)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("today.poorReception")
        }
        if let profile = environment.signature.profile, profile.needsWarning() {
            Banner(text: profile.warningText, systemImage: "clock.badge.exclamationmark")
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("today.signatureWarning")
        }
        if isRecording ? tracking.mode == .walkingTest : environment.settings.walkingTest {
            Banner(text: String(localized: "Testmodus Gehen: Gehen zählt als Abfahrt, bergauf als Lift"),
                   systemImage: "figure.walk", tint: Theme.accent)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("today.walkingTest")
        }
        if !isRecording, let replay = environment.settings.replayFileName {
            Banner(text: String(localized: "Testmodus: Replay „\(replay)“ statt echter Sensoren"), systemImage: "testtube.2", tint: Theme.accent)
        }
        if let reason = tracking.autoStopReason, tracking.state == .idle {
            Banner(text: reason == .leftResort ? String(localized: "Skitag automatisch beendet: Skigebiet verlassen")
                                               : String(localized: "Skitag automatisch beendet: lange keine Bewegung"),   // auch vergessene Tage
                   systemImage: "stop.circle", tint: Theme.textSecondary)
        }
        if let reason = tracking.savingReason {
            Banner(text: reason.text, systemImage: "battery.25percent", tint: Theme.warning)
                .accessibilityIdentifier("today.autoSave")
        }
        if tracking.resumedAfterRestart && isRecording {
            Banner(text: String(localized: "Aufzeichnung nach Neustart fortgesetzt"),
                   systemImage: "arrow.clockwise", tint: Theme.accent)
        }
    }
}

/// Im Lift: welcher es ist und wie lange es noch dauert.
struct LiftProgressRow: View {
    @Environment(AppEnvironment.self) private var environment
    let status: LiftProgress.Status

    private var time: String {
        let minutes = Int((status.remaining / 60).rounded(.up))
        return status.remaining < 45 ? String(localized: "gleich da") : String(localized: "noch \(minutes) min")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.s) {
                Text(environment.defaultResort?.title(forGroup: status.key) ?? String(localized: "Lift"))
                    .foregroundStyle(Theme.textPrimary).lineLimit(1)
                Spacer(minLength: Spacing.s)
                Text(status.endsAtMiddleStation ? String(localized: "\(time) bis zur Mittelstation") : time)
                    .foregroundStyle(Theme.accentText).monospacedDigit().lineLimit(1).layoutPriority(1)
            }
            .font(.subheadline.weight(.bold))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.field)
                    Rectangle().fill(Theme.cobalt).frame(width: max(8, geo.size.width * status.fraction))
                }
            }
            .frame(height: 8)
            .animation(Motion.quick, value: status.fraction)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(environment.defaultResort?.title(forGroup: status.key) ?? String(localized: "Lift"))
        .accessibilityValue(time)
        .accessibilityIdentifier("today.lift")
    }
}

/// Welche Pisten oben losgehen, ohne die heute geschlossenen.
struct LiftExitsRow: View {
    @Environment(AppEnvironment.self) private var environment
    /// `Lift.groupKey`
    let key: String

    /// Mehr passt nicht in eine Zeile.
    private static let limit = 6

    var body: some View {
        let closed = environment.status.fresh?.closedGroups ?? []
        let exits = (environment.navigation.exits?[lift: key] ?? []).filter { !closed.contains($0.key) }.prefix(Self.limit)
        HStack(spacing: Spacing.xs) {
            if !exits.isEmpty {
                Text("Oben").font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                ForEach(exits) { PisteNumber(ref: $0.ref, difficulty: $0.difficulty) }
            }
            Spacer(minLength: 0)
        }
        .task {
            guard environment.navigation.exits == nil, let resort = environment.defaultResort else { return }
            await environment.navigation.prepare(resort: resort)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(exits.isEmpty)
        .accessibilityLabel("Pisten ab der Bergstation: \(exits.map(\.ref).joined(separator: ", "))")
        .accessibilityIdentifier("today.liftExits")
    }
}

/// Die eben gefahrene Abfahrt: Piste und die drei Werte, die man im Lift wissen will. Antippen zeigt alle Fahrten.
struct LastRunRow: View {
    @Environment(AppEnvironment.self) private var environment
    /// Alle Abfahrten des Tages, die letzte wird gezeigt.
    let runs: [Segment]
    let onOpen: () -> Void

    /// Die Piste mit dem größten Anteil.
    private var piste: String? {
        runs.last?.primaryKey.flatMap { environment.defaultResort?.title(forGroup: $0) }
    }

    var body: some View {
        if let run = runs.last {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Spacing.s) {
                        Text("Abfahrt \(runs.count)").fontWeight(.bold).foregroundStyle(Theme.textPrimary)
                        if let piste { Text(piste).foregroundStyle(Theme.textSecondary).lineLimit(1) }
                        Spacer(minLength: Spacing.s)
                        if RunAnnouncement.isFastest(runs) {
                            Label("Schnellste", systemImage: "trophy.fill")
                                .font(.caption.weight(.bold)).foregroundStyle(Theme.ink)
                                .padding(.horizontal, Spacing.s).padding(.vertical, 2)
                                .background(Theme.marker, in: Rectangle())
                                .layoutPriority(1)
                        }
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
                    }
                    Text("\(Format.speed(run.maxSpeed)) Spitze · \(Format.altitude(run.descent)) · \(Format.distance(run.distance)) · \(Format.duration(run.duration))")
                        .monospacedDigit().foregroundStyle(Theme.textPrimary)
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
                .font(.subheadline)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("today.lastRun")
        }
    }
}

/// Ein Freund am Berg in einer Zeile.
struct FriendRow: View {
    let pin: FriendPin

    var body: some View {
        HStack(spacing: Spacing.m) {
            AvatarSticker(initial: pin.initial, color: pin.color, size: 32)
            Text(pin.name).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
            Text(pin.detail).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// Ein Freund hat nach einem Sturz nicht geantwortet: deutlich, mit Weg dorthin.
struct FriendFallBanner: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let live = environment.crewLive
        ForEach(live.friends.filter { $0.fallTime(at: live.clock) != nil }) { friend in
            VStack(alignment: .leading, spacing: Spacing.s) {
                Banner(text: String(localized: "\(friend.name) hat um \(friend.fallTime(at: live.clock)!.clockTime) abrupt angehalten und antwortet nicht. Ruf kurz an."),
                       systemImage: "figure.fall", tint: Theme.danger)
                if let p = friend.position?.point { GuideButton(title: "Hinführen", point: p, name: friend.name) }
            }
            .accessibilityIdentifier("today.friendFall")
        }
    }
}

extension PowerSettings.AutoSave.Reason {
    var text: String {
        switch self {
        case .lowBattery(let p): String(localized: "Gespart wegen Akku unter \(p) %")
        case .lowPowerMode: String(localized: "Gespart wegen Stromsparmodus")
        }
    }
}

#Preview {
    TodayBoard(size: .constant(.normal), maxHeight: 400, attribution: "© OpenStreetMap", onStop: {}, onOpenRuns: {})
        .padding()
        .environment(AppEnvironment.preview)
}
