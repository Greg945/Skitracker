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
    /// Nur Karte bzw. Pistenplan bis an alle Ränder und ein Knopf zum Schließen (Test: `-mapFullScreen YES`).
    @State private var fullScreen = UserDefaults.standard.bool(forKey: "mapFullScreen")
    // Karte
    /// Unterkante der Knöpfe (und der Navigation) oben, darunter steht der Kompass.
    @State private var compassTop: CGFloat = 0
    @State private var follow: UserFollowMode = .off
    @State private var planCenter = 0
    /// Der eigene Standort liegt auf dem Pistenplan.
    @State private var isOnPlan = false
    @State private var selection: MapSelection?
    /// Angetippte Hütte oder WC; dann ist `selection` nil.
    @State private var place: ResortPlace?
    /// Ausgefahrenes Kartenmenü (Test: `-mapMenuOpen YES` öffnet es gleich).
    @State private var menuOpen = UserDefaults.standard.bool(forKey: "mapMenuOpen")
    /// Angetippte Piste, Hütte … auf der Karte; einmal je Auswahl gebaut, nicht bei jedem Messwert.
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
    @State private var takingPhoto = false

    private var tracking: TrackingService { environment.tracking }
    /// Ein Blatt zu etwas Angetipptem liegt über der Karte.
    private var isSheetOpen: Bool { selection != nil || place != nil }
    /// Umschalter und Zahnrad bleiben immer frei.
    private static let topBarHeight: CGFloat = 64

    var body: some View {
        @Bindable var router = environment.router
        NavigationStack {
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    mapLayer
                        .ignoresSafeArea()
                    if fullScreen { closeFullScreen } else {
                        statusBarFade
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
                            Color.clear.frame(height: 0)
                                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { compassTop = $0 }
                            Spacer(minLength: 0)
                        }
                        .zIndex(menuOpen ? 1 : 0)
                        VStack(spacing: 0) {
                            Spacer(minLength: Self.topBarHeight)
                            SunTimePanel()
                                .padding(.horizontal, Spacing.m)
                                .padding(.bottom, Spacing.s)
                                .hidden(behindSheet: isSheetOpen || menuOpen)
                            TodayBoard(size: shownBoardSize, maxHeight: min(geo.size.height * 0.62, geo.size.height - Self.topBarHeight - TodayBoard.fixedHeight)) {
                                confirmStop = true
                            } onOpenRuns: {
                                openRuns = true
                            }
                            .padding(.horizontal, Spacing.m)
                            .padding(.bottom, Spacing.s)
                            .hidden(behindSheet: isSheetOpen)
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(fullScreen ? .hidden : .automatic, for: .tabBar)
            .statusBarHidden(fullScreen)
            .persistentSystemOverlays(fullScreen ? .hidden : .automatic)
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
                FallAlertView(alert: alert, sharesWithFriends: environment.crewLive.hasFriends && !environment.crewLive.isHidden) {
                    tracking.fallAlert = nil
                    FallNotifier.clear()
                }
                .presentationDetents([.large])
                .interactiveDismissDisabled()
            }
            .sheet(isPresented: Binding(get: { finishedDay != nil }, set: { if !$0 { tracking.finishedDayID = nil } })) {
                if let day = finishedDay { FinishedDayView(day: day) }
            }
            .dayPhotoCamera(isPresented: $takingPhoto, dayID: tracking.activeDayID)
            .sheet(isPresented: $router.showsEmergency) { EmergencyView() }
            .confirmationDialog("Skitag beenden?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Beenden und speichern", role: .destructive) { Task { await tracking.finish() } }
                    .accessibilityIdentifier("today.confirmStop")
            } message: {
                Text("Die Aufzeichnung wird gestoppt und unter „Verlauf“ gespeichert.")
            }
            // Start und Ende eines Skitags gehören zur Tafel (auch wenn Siri oder die Automatik sie auslöst).
            .onChange(of: tracking.state) { boardSize = .normal; fullScreen = false }
            .task { await environment.status.refresh() }
        }
    }

    /// Offenes Kartenmenü: Tafel klein, damit das Menü nichts verdeckt. Danach ist sie wieder wie vorher; wer sie anfasst, schließt das Menü.
    private var shownBoardSize: Binding<TodayBoard.Size> {
        Binding { menuOpen ? .small : boardSize } set: { boardSize = $0; closeMenu() }
    }

    /// Heller Verlauf unter der Statusleiste, sonst stehen Ortsnamen der Karte hinter Uhrzeit und Empfang.
    private var statusBarFade: some View {
        Color.clear
            .frame(height: Spacing.m)
            .background {
                LinearGradient(stops: [.init(color: Theme.page.opacity(0.95), location: 0), .init(color: Theme.page.opacity(0.8), location: 0.7),
                                       .init(color: Theme.page.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .top)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var finishedDay: SkiDayRecord? {
        tracking.finishedDayID.flatMap { id in days.first { $0.id == id } }
    }

    // MARK: Karte

    @ViewBuilder
    private var mapLayer: some View {
        if let resort = environment.defaultResort {
            mapOrPlan(resort)
            .task(id: selectedDay?.id) { await loadDayTrack() }
            .onAppear { environment.crew.startLive() }
            .onDisappear { environment.crew.stopLive() }
            .onChange(of: tracking.trackRevision) { feedNavigation() }
            .onChange(of: environment.compass.location) { feedNavigation() }
            .onChange(of: environment.navigation.isActive) { _, active in
                // Ohne Aufnahme liefert der Kompass den Standort für die Führung.
                if active { environment.compass.start() } else { environment.compass.stop() }
            }
            .onChange(of: finishedDay?.id) { applyTestSelection(resort) }
            .elementSheet($selection, place: $place, resort: resort, marker: $profileMarker)
            .onChange(of: selection) { updateHighlight(resort) }
            .onChange(of: place) { updateHighlight(resort) }
            .onChange(of: environment.router.mapMode) { closeMenu() }
            .task(id: environment.router.mapTarget) {
                guard let target = environment.router.mapTarget else { return }
                tracking.finishedDayID = nil
                // DEVICE-VERIFY: Das Blatt, aus dem man kommt, muss erst zu sein, sonst zeigt iOS das neue nicht.
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                openElement(target)
                environment.router.mapTarget = nil
            }
            .onChange(of: isInterrupted) { _, interrupted in if interrupted { selection = nil; place = nil; fullScreen = false; closeMenu() } }
        } else {
            AlpineScene(showRun: true, fadeToPage: false)
        }
    }

    @ViewBuilder
    private func mapOrPlan(_ resort: Resort) -> some View {
        if environment.router.mapMode == .plan {
            PistePlanView(resortID: resort.id, centerRequest: planCenter, fillsScreen: fullScreen, selected: highlight?.id, isLocated: $isOnPlan, onSelect: openElement)
        } else {
            ResortMap(resort: resort, track: currentTrack, coveredBottom: 0.42, marker: profileMarker, showsCompass: !fullScreen, compassTop: compassTop, follow: $follow, overlays: overlays(resort),
                      onPlace: openPlace, onSelect: openElement)
                .sunUpdates()
        }
    }

    private func openElement(_ new: MapSelection) { place = nil; selection = new; closeMenu() }
    private func openPlace(_ new: ResortPlace) { selection = nil; place = new; closeMenu() }

    private func closeMenu() {
        guard menuOpen else { return }
        withAnimation(Motion.enter) { menuOpen = false }
    }

    private func updateHighlight(_ resort: Resort) {
        highlight = place.map { MapHighlight($0) } ?? selection.map { MapHighlight($0, resort: resort) }
    }

    private func overlays(_ resort: Resort) -> MapOverlays {
        MapOverlays(route: environment.navigation.route?.line ?? [], friends: environment.friendPins + environment.homePins,
                    sun: environment.sunOverlay, faded: environment.closedLines(resort), places: environment.placesOnMap, highlight: highlight)
    }

    /// Das Pistenblatt bleibt lange offen, und iOS zeigt immer nur eines: Wichtigeres muss es sofort schließen.
    private var isInterrupted: Bool {
        tracking.fallAlert != nil || finishedDay != nil || environment.router.showsEmergency || environment.router.tab != .today
    }

    /// Oben Karte oder Pistenplan und das Zahnrad, darunter links der Notfall, rechts das Kartenmenü.
    private func topBar(mode: Binding<AppRouter.MapMode>) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(spacing: Spacing.s) {
                if environment.defaultResort != nil {
                    GroupPicker(selection: mode, options: [(.map, String(localized: "Karte")), (.plan, String(localized: "Pistenplan"))])
                        .frame(maxWidth: 250)
                        .background(Theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: Sticker.border))
                        .accessibilityIdentifier("today.mapMode")
                }
                Spacer(minLength: 0)
                if !isSheetOpen { SettingsButton(floating: true) }
            }
            if environment.defaultResort != nil {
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
                    mapMenu
                }
            }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.top, Spacing.s)
    }

    /// Alles, was die Karte kann, hinter einem Knopf. Auf dem Pistenplan nur, was es dort gibt.
    private var mapMenu: some View {
        let onMap = environment.router.mapMode == .map
        return MapMenu(isOpen: $menuOpen) {
            if onMap {
                LocateButton(mode: $follow)
            } else if isOnPlan {
                Button { planCenter += 1 } label: { Image(systemName: "location") }
                    .accessibilityLabel("Zu meinem Standort")
                    .accessibilityIdentifier("plan.locate")
            }
            if onMap, !environment.places.isEmpty {
                MapLayerToggle(title: "Restaurants auf der Karte", systemImage: "fork.knife", tint: ResortPlace.Kind.hut.color,
                               isOn: Bindable(environment.mapSettings).showsHuts)
                    .accessibilityIdentifier("map.huts")
                MapLayerToggle(title: "WCs auf der Karte", systemImage: "toilet.fill", tint: ResortPlace.Kind.toilet.color,
                               isOn: Bindable(environment.mapSettings).showsToilets)
                    .accessibilityIdentifier("map.toilets")
            }
            SunButton()
            if onMap, tracking.isRecording || !days.isEmpty { trackMenu }
            if tracking.isRecording {
                Button { closeMenu(); takingPhoto = true } label: { Image(systemName: "camera") }
                    .accessibilityLabel("Foto zum Skitag")
                    .accessibilityIdentifier("map.photo")
            }
            fullScreenButton
        }
    }

    private var fullScreenButton: some View {
        Button { withAnimation(Motion.enter) { fullScreen = true; menuOpen = false } } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
        }
        .accessibilityLabel("Vollbild")
        .accessibilityIdentifier("map.fullScreen")
    }

    /// Das Einzige, was im Vollbild über der Karte liegt.
    private var closeFullScreen: some View {
        Button { withAnimation(Motion.enter) { fullScreen = false } } label: { Image(systemName: "xmark") }
            .buttonStyle(RoundIconButtonStyle())
            .accessibilityLabel("Vollbild schließen")
            .accessibilityIdentifier("map.fullScreen.close")
            .padding(.horizontal, Spacing.l)
            .padding(.top, Spacing.s)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .transition(.opacity)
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
