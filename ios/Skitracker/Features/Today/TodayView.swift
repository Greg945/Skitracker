import SwiftData
import SwiftUI

/// Heute: die Karte von Ischgl mit deinem Track, darüber die Live-Tafel. Vor dem Start zeigt die
/// Tafel Wetter und den Start-Schieber, während der Aufnahme Tempo und Tageswerte. „Mehr“ klappt
/// alle Werte, Technik und die bisherigen Fahrten auf.
struct TodayView: View {
    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive }, sort: \SkiDayRecord.startDate, order: .reverse)
    private var days: [SkiDayRecord]

    @State private var confirmStop = false
    @State private var expanded = false
    /// Tafel eingeklappt: Karte fast bildschirmfüllend.
    @State private var minimized = false
    // Karte
    @State private var follow: UserFollowMode = .off
    @State private var selection: MapSelection?
    /// nil = automatisch (laufender Tag, sonst letzter Tag)
    @State private var selectedDayID: UUID?
    @State private var hideTrack = false
    @State private var dayTrack: MapTrack?
    /// UI-Test: `-mapSelect <groupKey>` öffnet beim ersten Anzeigen das Detailblatt.
    @State private var didApplyTestSelection = false
    /// Unter-Tab der Tafel während der Aufnahme.
    @State private var boardPage: BoardPage = .live
    @State private var selectedRun: Int?
    @State private var showLiveDay = false

    enum BoardPage: Hashable { case live, runs, technique }

    private var tracking: TrackingService { environment.tracking }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    mapLayer
                        .ignoresSafeArea()
                    VStack(spacing: 0) {
                        topBar
                        if environment.navigation.isActive {
                            NavigationBanner()
                                .padding(.horizontal, Spacing.m)
                                .padding(.top, Spacing.s)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        Spacer(minLength: Spacing.l)
                        SunTimePanel()
                            .padding(.horizontal, Spacing.m)
                            .padding(.bottom, Spacing.s)
                        board(maxHeight: geo.size.height * 0.68)
                            .padding(.horizontal, Spacing.m)
                            .padding(.bottom, Spacing.s)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showLiveDay) { LiveDayView() }
            .animation(Motion.enter, value: environment.navigation.isActive)
            .animation(Motion.enter, value: environment.sun.preview == nil)
            // Zeitregler offen: Tafel einklappen, damit die Karte sichtbar bleibt.
            .onChange(of: environment.sun.preview == nil) { _, closed in if !closed { minimized = true } }
            .animation(Motion.enter, value: boardPage)
            .animation(Motion.enter, value: tracking.state)
            .animation(Motion.enter, value: expanded)
            .animation(Motion.enter, value: minimized)
            .sensoryFeedback(trigger: tracking.state) { _, new in
                switch new {
                case .recording: .success
                case .idle: .impact(weight: .medium)
                case .starting: nil
                }
            }
            .sheet(item: Binding(get: { tracking.fallAlert }, set: { tracking.fallAlert = $0 })) { alert in
                FallAlertView(alert: alert) {
                    tracking.fallAlert = nil
                    FallNotifier.clear()
                }
                .presentationDetents([.large])
                .interactiveDismissDisabled()
            }
            .confirmationDialog("Skitag beenden?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Beenden und speichern", role: .destructive) { tracking.stop() }
                    .accessibilityIdentifier("today.confirmStop")
            } message: {
                Text("Die Aufzeichnung wird gestoppt und unter „Verlauf“ gespeichert.")
            }
            .onChange(of: tracking.state) { _, new in if new != .recording { expanded = false } }
        }
    }

    // MARK: Karte

    @ViewBuilder
    private var mapLayer: some View {
        if let resort = environment.defaultResort {
            ResortMap(resort: resort, track: currentTrack, follow: $follow,
                      overlays: MapOverlays(route: environment.navigation.route?.line ?? [], friends: environment.friendPins,
                                            sun: environment.sun.isOn ? environment.sun.snapshot : nil)) { selection = $0 }
                .sunUpdates()
                .task(id: selectedDay?.id) { loadDayTrack() }
                .onAppear { environment.crew.startLive() }
                .onDisappear { environment.crew.stopLive() }
                .onChange(of: tracking.trackRevision) { feedNavigation() }
                .onChange(of: environment.compass.location) { feedNavigation() }
                .onChange(of: environment.navigation.isActive) { _, active in
                    // Ohne Aufnahme liefert der Kompass den Standort für die Führung.
                    if active { environment.compass.start() } else { environment.compass.stop() }
                }
                .onAppear { applyTestSelection(resort) }
                .onChange(of: days.count) { applyTestSelection(resort) }
                .sheet(item: $selection) { item in
                    ElementDetailSheet(resort: resort, selection: item).presentationDetents([.medium, .large])
                }
        } else {
            AlpineScene(showRun: true, fadeToPage: false)
        }
    }

    private var topBar: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                if tracking.isRecording, let acc = tracking.lastAccuracy {
                    FrostChip(text: "GPS ±\(Format.distance(acc))", systemImage: "location")
                }
                if let w = environment.weather.weather {
                    FrostChip(text: "\(Int(w.summit.current.temperature.rounded()))° am Berg",
                              systemImage: "thermometer.snowflake")
                }
                SunChip()
            }
            Spacer()
            VStack(spacing: Spacing.s) {
                SettingsButton(floating: true)
                if environment.defaultResort != nil {
                    LocateButton(mode: $follow)
                    trackMenu
                    SunButton()
                }
            }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.top, Spacing.s)
    }

    /// Neuer Standort für die Navigation: aus der Aufnahme, sonst vom Kompass.
    private func feedNavigation() {
        guard environment.navigation.isActive else { return }
        if tracking.isRecording, let last = tracking.livePoints.last {
            environment.navigation.update(location: last.coordinate)
        } else if let l = environment.compass.location {
            environment.navigation.update(location: l)
        }
    }

    private func applyTestSelection(_ resort: Resort) {
        // Erst wenn ein Skitag gespeichert ist, damit das Blatt Fahrten zeigen kann.
        guard !didApplyTestSelection, !days.isEmpty,
              let key = UserDefaults.standard.string(forKey: "mapSelect") else { return }
        didApplyTestSelection = true
        if let lift = resort.lift(forGroup: key) {
            selection = .lift(lift)
        } else if let piste = resort.piste(forGroup: key) {
            selection = .piste(piste)
        }
    }

    /// Welcher gespeicherte Tag auf der Karte liegt.
    private var selectedDay: SkiDayRecord? {
        if hideTrack || (tracking.isRecording && selectedDayID == nil) { return nil }
        if let id = selectedDayID { return days.first { $0.id == id } }
        return days.first
    }

    private var currentTrack: MapTrack? {
        if hideTrack { return nil }
        if tracking.isRecording && selectedDayID == nil {
            return MapTrack(points: tracking.livePoints, segments: tracking.segments, revision: tracking.trackRevision)
        }
        return dayTrack
    }

    private func loadDayTrack() {
        guard let day = selectedDay else { dayTrack = nil; return }
        dayTrack = MapTrack(points: environment.repository.points(of: day),
                            segments: environment.repository.segments(of: day),
                            revision: day.pointCount)
    }

    private var trackMenu: some View {
        Menu {
            Button("Kein Track", systemImage: "eye.slash") { hideTrack = true }
            if tracking.isRecording {
                Button("Heute (live)", systemImage: "dot.radiowaves.left.and.right") { hideTrack = false; selectedDayID = nil }
            }
            Section("Skitage") {
                ForEach(days.prefix(15)) { day in
                    Button(day.startDate.formatted(date: .abbreviated, time: .omitted)) {
                        hideTrack = false; selectedDayID = day.id
                    }
                }
            }
        } label: {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
        }
        .buttonStyle(RoundIconButtonStyle())
        .accessibilityLabel("Track")
        .accessibilityIdentifier("map.trackMenu")
    }

    // MARK: Tafel

    private func board(maxHeight: CGFloat) -> some View {
        VStack(spacing: Spacing.m) {
            grabber
            if minimized {
                if tracking.state == .recording { compactLive }
                if tracking.state != .recording { controls }
            } else {
                if expanded {
                    ScrollView { boardContent }
                        .scrollIndicators(.hidden)
                        .frame(maxHeight: maxHeight)
                } else {
                    boardContent
                }
                controls
            }
            if let resort = environment.defaultResort {
                Text(attribution(resort))
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("map.attribution")
            }
        }
        .padding(.top, -Spacing.s)
        .card(padding: Spacing.m, radius: Radius.xl)
        .sensoryFeedback(.selection, trigger: boardPage)
        .gesture(DragGesture(minimumDistance: 12).onEnded { value in
            if value.translation.height > 40 { withAnimation(Motion.enter) { minimized = true } }
            if value.translation.height < -40 { withAnimation(Motion.enter) { minimized = false } }
        })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.board")
    }

    /// Griff oben auf der Tafel: Tippen oder Ziehen klappt sie ein, damit die Karte Platz hat.
    private var grabber: some View {
        Button {
            withAnimation(Motion.enter) { minimized.toggle() }
        } label: {
            Capsule()
                .fill(Theme.ink)
                .frame(width: 40, height: 5)
                .frame(maxWidth: .infinity)
                .frame(height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(minimized ? "Tafel aufklappen" : "Tafel einklappen, Karte groß")
        .accessibilityIdentifier("today.minimize")
    }

    /// Eingeklappte Tafel während der Aufnahme: Tempo, Tätigkeit und Abfahrten in einer Zeile.
    private var compactLive: some View {
        let kmh = Int((tracking.metrics.currentSpeed * 3.6).rounded())
        return Button {
            withAnimation(Motion.enter) { minimized = false }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Circle().fill(tracking.currentActivity?.color ?? Theme.danger).frame(width: 10, height: 10)
                Text("\(kmh)")
                    .font(.system(.title, weight: .heavy).width(.expanded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                    .contentTransition(.numericText(value: Double(kmh)))
                Text("km/h").font(.subheadline.weight(.bold)).foregroundStyle(Theme.textSecondary)
                Spacer()
                Text("\(tracking.summary.runs.count) Abfahrten · \(Format.altitude(tracking.metrics.descent))")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, Spacing.xs)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today.compact")
    }

    private func attribution(_ resort: Resort) -> String {
        environment.mapSettings.onlineDetail
            ? resort.manifest.attribution + " · " + MapStyle.onlineAttribution
            : resort.manifest.attribution
    }

    private var boardContent: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            notes
            switch tracking.state {
            case .idle, .starting:
                idleContent
            case .recording:
                activityRow
                GroupPicker(selection: $boardPage, options: [(.live, String(localized: "Live")), (.runs, String(localized: "Fahrten")),
                                                             (.technique, String(localized: "Technik"))])
                    .accessibilityIdentifier("today.page")
                switch boardPage {
                case .live:
                    liveContent
                    if expanded { expandedContent }
                case .runs:
                    runsContent
                case .technique:
                    techniqueContent
                }
            }
        }
        .padding(Spacing.xs)
    }

    /// Hinweise oben auf der Tafel, je eine Zeile.
    @ViewBuilder
    private var notes: some View {
        if let profile = environment.signature.profile, profile.needsWarning() {
            Banner(text: profile.warningText, systemImage: "clock.badge.exclamationmark")
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("today.signatureWarning")
        }
        if tracking.state == .idle ? environment.settings.walkingTest : tracking.mode == .walkingTest {
            Banner(text: String(localized: "Testmodus Gehen: Gehen zählt als Abfahrt, bergauf als Lift"),
                   systemImage: "figure.walk", tint: Theme.accent)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("today.walkingTest")
        }
        if let reason = tracking.savingReason {
            Banner(text: reason.text, systemImage: "battery.25percent", tint: Theme.warning)
                .accessibilityIdentifier("today.autoSave")
        }
        if tracking.resumedAfterRestart && tracking.isRecording {
            Banner(text: String(localized: "Aufzeichnung nach Neustart fortgesetzt"),
                   systemImage: "arrow.clockwise", tint: Theme.accent)
        }
        if let storage = environment.storageError {
            Banner(text: String(localized: "Speicher nicht verfügbar, Skitage werden nicht gesichert: \(storage)"),
                   systemImage: "externaldrive.badge.exclamationmark", tint: Theme.danger)
        }
        if let error = tracking.errorMessage {
            Banner(text: error, systemImage: "exclamationmark.triangle", tint: Theme.danger)
        }
        if let reason = tracking.autoStopReason, tracking.state == .idle {
            Banner(text: reason == .leftResort ? String(localized: "Skitag automatisch beendet: Skigebiet verlassen")
                                               : String(localized: "Skitag automatisch beendet: lange keine Bewegung"),
                   systemImage: "stop.circle", tint: Theme.textSecondary)
        }
    }

    private var idleContent: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("Bereit für die Piste")
                    .appText(.title)
                    .foregroundStyle(Theme.textPrimary)
                    .markerMark()
                Text(idleSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            if environment.weather.isAvailable { WeatherStrip() }
            MaximumTodayToggle()
        }
    }

    private var idleSubtitle: String {
        if let replay = environment.settings.replayFileName {
            return String(localized: "Testmodus: Replay „\(replay)“ statt echter Sensoren")
        }
        let name = environment.defaultResort?.manifest.name ?? String(localized: "Skigebiet")
        return String(localized: "\(name) · läuft im Hintergrund weiter, auch gesperrt")
    }

    /// Was gerade passiert (Piste, Lift …) und wie lange der Tag schon läuft.
    private var activityRow: some View {
        HStack(spacing: Spacing.s) {
            Circle().fill(tracking.currentActivity?.color ?? Theme.danger)
                .frame(width: 10, height: 10)
                .overlay(Circle().strokeBorder(Theme.outline, lineWidth: 1.5))
            Text(tracking.currentActivity?.activityTitle ?? String(localized: "Aufzeichnung läuft"))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .contentTransition(.opacity)
                .accessibilityIdentifier("today.activity")
            Spacer()
            Text(Format.duration(tracking.metrics.elapsed))
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .contentTransition(.numericText())
        }
        .accessibilityElement(children: .contain)
    }

    /// Fahrten-Seite der Tafel: Balken je Abfahrt (Farbe der Piste) und die Liste.
    private var runsContent: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if tracking.summary.runs.isEmpty {
                HStack(spacing: Spacing.m) {
                    Doodle(kind: .skis, size: 48, blob: Theme.cobaltSoft)
                    Text("Noch keine Abfahrt erkannt. Die erste erscheint hier als Balken.")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            } else {
                RunsBarChart(runs: tracking.summary.runs, resort: environment.defaultResort, selected: $selectedRun) { _ in
                    showLiveDay = true
                }
                .insetPanel(padding: Spacing.m)
            }
            LiveRunsCard()
        }
    }

    /// Technik-Seite der Tafel.
    @ViewBuilder
    private var techniqueContent: some View {
        if tracking.technique.hasData || environment.power.power.usesMotionSensors {
            LiveTechniqueCard()
        } else {
            Banner(text: String(localized: "Technik live braucht die Bewegungssensoren (Einstellungen → Technik-Analyse)."),
                   systemImage: "waveform.path.ecg", tint: Theme.accentText)
        }
    }

    private var liveContent: some View {
        let m = tracking.metrics
        let summary = tracking.summary
        return VStack(alignment: .leading, spacing: Spacing.s) {
            SpeedReadout(speed: m.currentSpeed, maxSpeed: m.maxSpeed)
            Grid(alignment: .leading, horizontalSpacing: Spacing.m, verticalSpacing: Spacing.m) {
                GridRow {
                    FigureLabel(value: "\(summary.runs.count)", title: "Abfahrten")
                        .accessibilityIdentifier("today.runs")
                    FigureLabel(value: "\(summary.lifts.count)", title: "Lifte")
                    FigureLabel(value: Format.distance(m.distance), title: "Strecke")
                        .accessibilityIdentifier("today.distance")
                }
                GridRow {
                    FigureLabel(value: Format.altitude(m.descent), title: "Bergab")
                    FigureLabel(value: Format.altitude(m.ascent), title: "Bergauf")
                    FigureLabel(value: Format.altitude(m.currentAltitude), title: "Höhe")
                }
            }
            .insetPanel(padding: Spacing.m)
        }
    }

    @ViewBuilder
    private var expandedContent: some View {
        let m = tracking.metrics
        HStack(spacing: Spacing.m) {
            FigureLabel(value: Format.speed(m.averageMovingSpeed), title: "Ø in Bewegung")
            FigureLabel(value: Format.duration(m.movingTime), title: "In Bewegung")
        }
        .insetPanel(padding: Spacing.m)
        MaximumTodayToggle()
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Label("\(tracking.powerState.title) · \(environment.power.power.activeProfile().title)",
                  systemImage: tracking.powerState.systemImage)
                .accessibilityIdentifier("today.power")
            Text("Quelle: \(tracking.sourceName)")
        }
        .font(.caption)
        .foregroundStyle(Theme.textTertiary)
        .padding(.horizontal, Spacing.xs)
    }

    @ViewBuilder
    private var controls: some View {
        switch tracking.state {
        case .idle:
            SwipeStartButton(title: "Skitag starten", identifier: "today.start") {
                Task { await tracking.start() }
            }
        case .starting:
            HStack(spacing: Spacing.s) {
                ProgressView().tint(Theme.accent)
                Text("Starte …").foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 56)
        case .recording:
            HStack(spacing: Spacing.m) {
                Button {
                    expanded.toggle()
                } label: {
                    Image(systemName: expanded ? "chevron.down" : "chevron.up")
                }
                .buttonStyle(RoundIconButtonStyle(dark: true, size: 56))
                .accessibilityLabel(expanded ? "Weniger anzeigen" : "Mehr anzeigen")
                .accessibilityIdentifier("today.expand")
                Button(role: .destructive) {
                    confirmStop = true
                } label: {
                    Label("Skitag beenden", systemImage: "stop.fill")
                }
                .buttonStyle(SecondaryButtonStyle(tint: Theme.danger))
                .accessibilityIdentifier("today.stop")
            }
        }
    }
}

/// Schnellschalter „Maximal für heute“ (FUSION_PLAN 3.4): höchste Genauigkeit nur für diesen Tag,
/// danach gilt wieder das gewählte Profil. Wirkt sofort, auch während der Aufnahme.
struct MaximumTodayToggle: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let store = environment.power
        let on = store.power.isMaximumForToday()
        Button {
            store.power.maximumForDay = on ? nil : .now
            environment.tracking.settingsChanged()
        } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: on ? "scope" : "circle.dashed")
                VStack(alignment: .leading, spacing: 0) {
                    Text("Maximal für heute").font(.subheadline.weight(.medium))
                    Text(on ? String(localized: "Höchste Genauigkeit, braucht mehr Akku")
                            : String(localized: "Sonst: \(store.power.profile.title)"))
                        .font(.caption)
                        .foregroundStyle(on ? Theme.accent : Theme.textTertiary)
                }
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(on ? Theme.accent : Theme.textTertiary)
            }
            .foregroundStyle(Theme.textPrimary)
            .insetPanel(padding: Spacing.m)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("today.maximumToday")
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
    TodayView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
