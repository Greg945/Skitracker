import SwiftData
import SwiftUI

/// Heute: oben die Karte (oder der offizielle Pistenplan) mit deinem Track, unten eine Tafel. Vor dem Start zeigt
/// sie nur Wetter, wer schon am Berg ist, und den Start-Schieber; während der Aufnahme das Tempo und drei Werte.
/// Alles Weitere kommt beim Hochziehen (`TodayBoard`). Nach dem Beenden folgt der Rückblick auf den Tag.
struct TodayView: View {
    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive }, sort: \SkiDayRecord.startDate, order: .reverse)
    private var days: [SkiDayRecord]

    @State private var confirmStop = false
    @State private var boardSize: TodayBoard.Size = .normal
    /// Nur Karte bzw. Pistenplan mit ihren Knöpfen, ohne Tafel und Tab-Leiste.
    @State private var fullScreen = false
    /// Oberkante der Tafel und der Kartenknöpfe: Dazwischen ist Platz für die Leiste.
    @State private var boardTop: CGFloat = .infinity
    @State private var controlsTop: CGFloat = 0
    // Karte
    @State private var follow: UserFollowMode = .off
    @State private var planCenter = 0
    /// Der eigene Standort liegt auf dem Pistenplan.
    @State private var isOnPlan = false
    @State private var selection: MapSelection?
    /// Angetippte Piste auf der Karte; einmal je Auswahl gebaut, nicht bei jedem Messwert.
    @State private var highlight: MapHighlight?
    /// Im Höhenprofil gewählte Stelle.
    @State private var profileMarker: GeoPoint?
    /// nil = automatisch (laufender Tag, sonst letzter Tag)
    @State private var selectedDayID: UUID?
    @State private var hideTrack = false
    @State private var dayTrack: MapTrack?
    /// UI-Test: `-mapSelect <groupKey>` öffnet beim ersten Anzeigen das Detailblatt.
    @State private var didApplyTestSelection = false
    @State private var openRuns = false

    private var tracking: TrackingService { environment.tracking }
    /// Umschalter und Zahnrad bleiben immer frei.
    private static let topBarHeight: CGFloat = 64

    var body: some View {
        @Bindable var router = environment.router
        NavigationStack {
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    if isPoster {
                        TodayPoster(top: Self.topBarHeight, safeTop: geo.safeAreaInsets.top, bottom: geo.size.height - boardTop).ignoresSafeArea(edges: .bottom)
                    } else {
                        mapLayer
                            .ignoresSafeArea()
                    }
                    // Oben und unten getrennt: Eine hohe Tafel (große Schrift, kleines iPhone) legt sich über die Kartenknöpfe,
                    // statt mit „Skitag starten“ unter die Tab-Leiste zu rutschen.
                    VStack(spacing: 0) {
                        topBar(mode: $router.mapMode)
                        if environment.navigation.isActive {
                            NavigationBanner()
                                .padding(.horizontal, Spacing.m)
                                .padding(.top, Spacing.s)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        Spacer(minLength: 0)
                    }
                    VStack(spacing: 0) {
                        Spacer(minLength: Self.topBarHeight)
                        SunTimePanel()
                            .padding(.horizontal, Spacing.m)
                            .padding(.bottom, Spacing.s)
                            .hidden(behindSheet: selection != nil)
                        if fullScreen {
                            if let attribution { MapAttribution(text: attribution).padding(.horizontal, Spacing.m) }
                        } else {
                            TodayBoard(size: $boardSize, maxHeight: min(geo.size.height * 0.62, geo.size.height - Self.topBarHeight - TodayBoard.fixedHeight), attribution: attribution, poster: isPoster) {
                                confirmStop = true
                            } onOpenRuns: {
                                openRuns = true
                            }
                            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("today")).minY.rounded() } action: { boardTop = $0 }
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                            .hidden(behindSheet: selection != nil)
                        }
                    }
                }
            }
            .coordinateSpace(.named("today"))
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: fullScreen) { _, full in withAnimation(Motion.enter) { environment.router.hidesTabBar = full } }
            .sensoryFeedback(.selection, trigger: fullScreen)
            .navigationDestination(isPresented: $openRuns) { LiveDayView() }
            .animation(Motion.enter, value: environment.navigation.isActive)
            .animation(Motion.enter, value: environment.sun.preview == nil)
            // Zeitregler offen: Tafel einklappen, damit die Karte sichtbar bleibt.
            .onChange(of: environment.sun.preview == nil) { _, closed in if !closed { boardSize = .small } }
            .animation(Motion.enter, value: tracking.state)
            .sensoryFeedback(trigger: tracking.state) { _, new in
                switch new {
                case .recording: .success
                case .idle: .impact(weight: .medium)
                case .starting: nil
                }
            }
            .sheet(item: Binding(get: { tracking.fallAlert }, set: { tracking.fallAlert = $0 })) { alert in
                FallAlertView(alert: alert, sharesWithCrew: environment.crewLive.isMember && !environment.crewLive.isHidden) {
                    tracking.fallAlert = nil
                    FallNotifier.clear()
                }
                .presentationDetents([.large])
                .interactiveDismissDisabled()
            }
            .sheet(isPresented: Binding(get: { finishedDay != nil }, set: { if !$0 { tracking.finishedDayID = nil } })) {
                if let day = finishedDay { FinishedDayView(day: day) }
            }
            .sheet(isPresented: $router.showsEmergency) { EmergencyView() }
            .confirmationDialog("Skitag beenden?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Beenden und speichern", role: .destructive) { tracking.stop() }
                    .accessibilityIdentifier("today.confirmStop")
            } message: {
                Text("Die Aufzeichnung wird gestoppt und unter „Verlauf“ gespeichert.")
            }
            // Start und Ende eines Skitags gehören zur Tafel (auch wenn Siri oder die Automatik sie auslöst).
            .onChange(of: tracking.state) { boardSize = .normal; fullScreen = false }
            .onChange(of: environment.router.mapMode) { _, mode in if mode == .poster { fullScreen = false; selection = nil } }
            .onAppear { if UserDefaults.standard.string(forKey: "mapSelect") != nil { environment.router.mapMode = .map } }
            .onAppear { environment.crew.startLive() }
            .onDisappear { environment.crew.stopLive() }
            .onChange(of: tracking.trackRevision) { feedNavigation() }
            .onChange(of: environment.compass.location) { feedNavigation() }
            .onChange(of: environment.navigation.isActive) { _, active in
                // Ohne Aufnahme liefert der Kompass den Standort für die Führung.
                if active { environment.compass.start() } else { environment.compass.stop() }
            }
            .task { await environment.status.refresh() }
        }
    }

    private var finishedDay: SkiDayRecord? {
        tracking.finishedDayID.flatMap { id in days.first { $0.id == id } }
    }

    private var isPoster: Bool { environment.router.mapMode == .poster || environment.defaultResort == nil }

    // MARK: Karte

    @ViewBuilder
    private var mapLayer: some View {
        if let resort = environment.defaultResort {
            Group {
                if environment.router.mapMode == .plan {
                    PistePlanView(resortID: resort.id, centerRequest: planCenter, selected: highlight?.id, isLocated: $isOnPlan) { selection = $0 }
                } else {
                    ResortMap(resort: resort, track: currentTrack, coveredBottom: 0.42, marker: profileMarker, follow: $follow, overlays: overlays(resort)) { selection = $0 }
                        .sunUpdates()
                }
            }
            .task(id: selectedDay?.id) { await loadDayTrack() }
            .onChange(of: finishedDay?.id) { applyTestSelection(resort) }
            .elementSheet($selection, resort: resort, marker: $profileMarker)
            .onChange(of: selection) { _, new in highlight = new.map { MapHighlight($0, resort: resort) } }
            .task(id: environment.router.mapTarget) {
                guard let target = environment.router.mapTarget else { return }
                tracking.finishedDayID = nil
                // DEVICE-VERIFY: Das Blatt, aus dem man kommt, muss erst zu sein, sonst zeigt iOS das neue nicht.
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                selection = target
                environment.router.mapTarget = nil
            }
            .onChange(of: isInterrupted) { _, interrupted in if interrupted { selection = nil } }
        } else {
            AlpineScene(showRun: true, fadeToPage: false)
        }
    }

    private func overlays(_ resort: Resort) -> MapOverlays {
        MapOverlays(route: environment.navigation.route?.line ?? [], friends: environment.friendPins,
                    sun: environment.sun.isOn ? environment.sun.snapshot : nil, faded: environment.closedLines(resort), highlight: highlight)
    }

    /// Das Pistenblatt bleibt lange offen, und iOS zeigt immer nur eines: Wichtigeres muss es sofort schließen.
    private var isInterrupted: Bool {
        tracking.fallAlert != nil || finishedDay != nil || environment.router.showsEmergency || environment.router.tab != .today
    }

    /// Oben Karte oder Pistenplan und das Zahnrad, darunter links der Notfall, rechts alle Kartenknöpfe als eine Leiste.
    private func topBar(mode: Binding<AppRouter.MapMode>) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(spacing: Spacing.s) {
                if environment.defaultResort != nil {
                    GroupPicker(selection: mode, options: [(.poster, String(localized: "Plakat")), (.map, String(localized: "Karte")), (.plan, String(localized: "Pistenplan"))])
                        .accessibilityIdentifier("today.mapMode")
                }
                if isPoster { EmergencyButton() }
                if !fullScreen, selection == nil { SettingsButton(floating: true) }
            }
            if !isPoster {
                HStack(alignment: .top, spacing: Spacing.s) {
                    EmergencyButton()
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        SunChip()
                        // Nur wenn es ein Problem gibt: gutes GPS ist keine Meldung wert.
                        if tracking.isRecording, let acc = tracking.poorReception {
                            FrostChip(text: "GPS ungenau (±\(Format.distance(acc)))", systemImage: "location.slash")
                        }
                    }
                    .padding(.top, 6)   // Mitte des Knopfs daneben
                    Spacer(minLength: 0)
                    mapControls
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("today")).minY.rounded() } action: { controlsTop = $0 }
                }
            }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.top, Spacing.s)
    }

    /// Nur so viele Knöpfe, wie über der Tafel ganz zu sehen sind. Vollbild bleibt immer: Dort sind alle da.
    private var mapControls: some View {
        let onMap = environment.router.mapMode == .map
        let hasLocate = onMap || isOnPlan, hasTrack = onMap && (tracking.isRecording || !days.isEmpty)
        let room = fullScreen || selection != nil ? Int.max : ControlColumn.capacity(in: boardTop - controlsTop - Spacing.s)
        let fitsAll = room >= 2 + (hasLocate ? 1 : 0) + (hasTrack ? 1 : 0)
        return MapControls {
            if hasLocate, fitsAll || room >= 2 {
                if onMap {
                    LocateButton(mode: $follow)
                } else {
                    Button { planCenter += 1 } label: { Image(systemName: "location") }
                        .accessibilityLabel("Zu meinem Standort")
                        .accessibilityIdentifier("plan.locate")
                }
            }
            if fitsAll || room >= 3 { SunButton() }
            if hasTrack, fitsAll { trackMenu }
            fullScreenButton
        }
        .animation(Motion.enter, value: room)
    }

    private var fullScreenButton: some View {
        Button { withAnimation(Motion.enter) { fullScreen.toggle() } } label: {
            Image(systemName: fullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
        }
        .accessibilityLabel(fullScreen ? "Vollbild beenden" : "Vollbild")
        .accessibilityIdentifier("map.fullScreen")
    }

    /// Welcher Skitag auf der Karte liegt.
    private var trackMenu: some View {
        Menu {
            Picker("Skitag auf der Karte", selection: trackChoice) {
                if tracking.isRecording { Text("Heute (live)").tag(TrackChoice.automatic) }
                ForEach(days.prefix(10)) { day in
                    Text(day.startDate.formatted(date: .abbreviated, time: .omitted)).tag(TrackChoice.day(day.id))
                }
                Text("Kein Skitag").tag(TrackChoice.none)
            }
        } label: {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
        }
        .accessibilityLabel("Skitag auf der Karte")
        .accessibilityIdentifier("map.track")
    }

    private enum TrackChoice: Hashable { case automatic, day(UUID), none }

    private var trackChoice: Binding<TrackChoice> {
        Binding {
            if hideTrack { return .none }
            if let id = selectedDayID { return .day(id) }
            if tracking.isRecording { return .automatic }
            return days.first.map { .day($0.id) } ?? .none
        } set: { choice in
            switch choice {
            case .automatic: hideTrack = false; selectedDayID = nil
            case .day(let id): hideTrack = false; selectedDayID = id
            case .none: hideTrack = true
            }
        }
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
        // Erst wenn der Skitag fertig ist: Dann zeigt das Blatt Fahrten, und es ersetzt den Rückblick.
        guard !didApplyTestSelection, finishedDay != nil,
              let key = UserDefaults.standard.string(forKey: "mapSelect") else { return }
        didApplyTestSelection = true
        tracking.finishedDayID = nil   // sonst liegt der Rückblick darüber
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
            return MapTrack(points: tracking.livePoints, segments: tracking.segments, revision: tracking.trackRevision, isLive: true)
        }
        return dayTrack
    }

    private func loadDayTrack() async {
        guard let day = selectedDay else { dayTrack = nil; return }
        let track = await environment.repository.track(of: day)
        guard !Task.isCancelled, day.modelContext != nil else { return }
        dayTrack = MapTrack(points: track.points, segments: track.segments,
                            revision: day.pointCount, topSpeed: day.maxSpeed)
    }

    private var attribution: String? {
        guard !isPoster else { return nil }
        if environment.router.mapMode == .plan { return PistePlanView.attribution() }
        return environment.mapSettings.onlineDetail ? MapAttribution.online : MapAttribution.short
    }
}

private extension View {
    /// Unter dem Pistenblatt unsichtbar, behält aber seinen Zustand.
    func hidden(behindSheet covered: Bool) -> some View {
        opacity(covered ? 0 : 1).allowsHitTesting(!covered).accessibilityHidden(covered).animation(Motion.quick, value: covered)
    }
}

#Preview {
    TodayView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
