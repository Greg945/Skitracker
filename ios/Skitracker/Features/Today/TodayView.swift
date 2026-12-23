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
    // Karte
    @State private var follow: UserFollowMode = .off
    @State private var planCenter = 0
    @State private var selection: MapSelection?
    /// nil = automatisch (laufender Tag, sonst letzter Tag)
    @State private var selectedDayID: UUID?
    @State private var hideTrack = false
    @State private var dayTrack: MapTrack?
    /// UI-Test: `-mapSelect <groupKey>` öffnet beim ersten Anzeigen das Detailblatt.
    @State private var didApplyTestSelection = false
    @State private var openRuns = false

    private var tracking: TrackingService { environment.tracking }

    var body: some View {
        @Bindable var router = environment.router
        NavigationStack {
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    mapLayer
                        .ignoresSafeArea()
                    VStack(spacing: 0) {
                        topBar(mode: $router.mapMode)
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
                        TodayBoard(size: $boardSize, maxHeight: geo.size.height * 0.62, attribution: attribution) {
                            confirmStop = true
                        } onOpenRuns: {
                            openRuns = true
                        }
                        .padding(.horizontal, Spacing.m)
                        .padding(.bottom, Spacing.s)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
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
            .confirmationDialog("Skitag beenden?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Beenden und speichern", role: .destructive) { tracking.stop() }
                    .accessibilityIdentifier("today.confirmStop")
            } message: {
                Text("Die Aufzeichnung wird gestoppt und unter „Verlauf“ gespeichert.")
            }
            .onChange(of: tracking.state) { boardSize = .normal }
            .task { await environment.status.refresh() }
        }
    }

    private var finishedDay: SkiDayRecord? {
        tracking.finishedDayID.flatMap { id in days.first { $0.id == id } }
    }

    // MARK: Karte

    @ViewBuilder
    private var mapLayer: some View {
        if let resort = environment.defaultResort {
            Group {
                if environment.router.mapMode == .plan {
                    PistePlanView(resortID: resort.id, centerRequest: planCenter) { selection = $0 }
                } else {
                    ResortMap(resort: resort, track: currentTrack, follow: $follow,
                              overlays: MapOverlays(route: environment.navigation.route?.line ?? [], friends: environment.friendPins,
                                                    sun: environment.sun.isOn ? environment.sun.snapshot : nil,
                                                    closed: environment.closedLines(resort))) { selection = $0 }
                        .sunUpdates()
                }
            }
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

    private func topBar(mode: Binding<AppRouter.MapMode>) -> some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                if environment.defaultResort != nil {
                    GroupPicker(selection: mode, options: [(.map, String(localized: "Karte")), (.plan, String(localized: "Pistenplan"))])
                        .frame(maxWidth: 230)
                        .background(Theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: Sticker.border))
                        .accessibilityIdentifier("today.mapMode")
                }
                // Nur wenn es ein Problem gibt: gutes GPS ist keine Meldung wert.
                if tracking.isRecording, let acc = tracking.lastAccuracy, acc > 30 {
                    FrostChip(text: "GPS ungenau (±\(Format.distance(acc)))", systemImage: "location.slash")
                }
                SunChip()
            }
            Spacer(minLength: 0)
            VStack(spacing: Spacing.m) {
                SettingsButton(floating: true)
                if environment.defaultResort != nil {
                    if environment.router.mapMode == .map {
                        LocateButton(mode: $follow)
                    } else {
                        Button { planCenter += 1 } label: { Image(systemName: "location") }
                            .buttonStyle(RoundIconButtonStyle())
                            .accessibilityLabel("Zu meinem Standort")
                            .accessibilityIdentifier("plan.locate")
                    }
                    layersMenu
                }
            }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.top, Spacing.s)
    }

    /// Was auf der Karte liegt: Sonne, Freunde und welcher Tag. Ein Knopf statt drei.
    private var layersMenu: some View {
        Menu {
            Toggle(isOn: Bindable(environment.sun!).isOn) { Label("Sonne auf den Pisten", systemImage: "sun.max") }
            if environment.router.mapMode == .map {
                Section("Track") {
                    Picker("Track", selection: trackChoice) {
                        if tracking.isRecording { Text("Heute (live)").tag(TrackChoice.automatic) }
                        ForEach(days.prefix(10)) { day in
                            Text(day.startDate.formatted(date: .abbreviated, time: .omitted)).tag(TrackChoice.day(day.id))
                        }
                        Text("Kein Track").tag(TrackChoice.none)
                    }
                }
            }
        } label: {
            Image(systemName: "square.3.layers.3d")
        }
        .buttonStyle(RoundIconButtonStyle())
        .accessibilityLabel("Ebenen")
        .accessibilityIdentifier("map.layers")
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
        // Erst wenn ein Skitag gespeichert ist, damit das Blatt Fahrten zeigen kann.
        guard !didApplyTestSelection, !days.isEmpty,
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

    private var attribution: String? {
        guard let resort = environment.defaultResort else { return nil }
        if environment.router.mapMode == .plan { return PistePlanView.attribution() }
        return environment.mapSettings.onlineDetail
            ? resort.manifest.attribution + " · " + MapStyle.onlineAttribution
            : resort.manifest.attribution
    }
}

#Preview {
    TodayView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
