import SwiftData
import SwiftUI

/// Karte: Offline-Karte von Ischgl mit Pisten, Liften und deinem Track, oder der offizielle Pistenplan.
struct MapScreen: View {
    enum Mode: String, CaseIterable, Identifiable {
        case map = "Karte", plan = "Pistenplan"
        var id: String { rawValue }
    }

    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive }, sort: \SkiDayRecord.startDate, order: .reverse)
    private var days: [SkiDayRecord]
    @State private var mode: Mode = .map
    /// nil = automatisch (laufender Tag, sonst letzter Tag); `UUID()` mit „kein Track“ siehe `hideTrack`.
    @State private var selectedDayID: UUID?
    @State private var hideTrack = false
    @State private var selection: MapSelection?
    @State private var dayTrack: MapTrack?
    /// UI-Test: `-mapSelect <groupKey>` öffnet beim ersten Anzeigen das Detailblatt.
    @State private var didApplyTestSelection = false
    @State private var follow: UserFollowMode = .off

    private var tracking: TrackingService { environment.tracking }

    var body: some View {
        NavigationStack {
            Group {
                if let resort = environment.defaultResort {
                    switch mode {
                    case .map: map(resort)
                    case .plan: PistePlanView(resortID: resort.id)
                    }
                } else {
                    PlaceholderView(title: "Keine Kartendaten", systemImage: "map",
                                    message: LocalizedStringKey(environment.resortError ?? "Das Skigebiets-Paket fehlt."))
                }
            }
            .navigationTitle(environment.defaultResort?.manifest.name ?? "Karte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Ansicht", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                    .accessibilityIdentifier("map.mode")
                }
                if mode == .map { ToolbarItem(placement: .topBarTrailing) { trackMenu } }
            }
            .sheet(item: $selection) { item in
                if let resort = environment.defaultResort {
                    ElementDetailSheet(resort: resort, selection: item).presentationDetents([.medium, .large])
                }
            }
        }
    }

    private func map(_ resort: Resort) -> some View {
        ZStack(alignment: .bottom) {
            ResortMap(resort: resort, track: currentTrack, follow: $follow) { selection = $0 }
            VStack(alignment: .trailing, spacing: 8) {
                Spacer()
                LocateButton(mode: $follow)
                    .padding(.trailing, 12)
                MapAttribution(text: attribution(resort))
                    .frame(maxWidth: .infinity)
            }
        }
        .task(id: selectedDay?.id) { loadDayTrack() }
        .onAppear { applyTestSelection(resort) }
    }

    private func attribution(_ resort: Resort) -> String {
        environment.mapSettings.onlineDetail
            ? resort.manifest.attribution + " · " + MapStyle.onlineAttribution
            : resort.manifest.attribution
    }

    private func applyTestSelection(_ resort: Resort) {
        guard !didApplyTestSelection, let key = UserDefaults.standard.string(forKey: "mapSelect") else { return }
        didApplyTestSelection = true
        if let lift = resort.lift(forGroup: key) {
            selection = .lift(lift)
        } else if let piste = resort.piste(forGroup: key) {
            selection = .piste(piste)
        }
    }

    /// Welcher Tag gezeigt wird.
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
        let points = environment.repository.points(of: day)
        dayTrack = MapTrack(points: points, segments: environment.repository.segments(of: day),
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
            Label("Track", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
        }
        .accessibilityIdentifier("map.trackMenu")
    }
}

/// Wählt die Kartenansicht: MapLibre mit Offline-Basiskarte, wenn Metal verfügbar ist (jedes
/// iPhone), sonst die vereinfachte Karte (Simulator ohne GPU).
struct ResortMap: View {
    @Environment(AppEnvironment.self) private var environment
    let resort: Resort
    var track: MapTrack?
    var fitToTrack = false
    var marker: GeoPoint?
    /// In einer Liste: Karte mit zwei Fingern bewegen, ein Finger scrollt die Liste.
    var embedded = false
    /// Eigener Standort mit Blickrichtung und Folgen-Modus (nur die große Karte).
    var follow: Binding<UserFollowMode>?
    var onSelect: (MapSelection) -> Void = { _ in }

    var body: some View {
        if MetalSupport.isUsable,
           let style = try? MapStyle.prepare(resortID: resort.id, online: environment.mapSettings.onlineDetail) {
            ResortMapView(resort: resort, styleURL: style, track: track, fitToTrack: fitToTrack, marker: marker,
                          embedded: embedded, follow: follow, onSelect: onSelect)
                .ignoresSafeArea(edges: .bottom)
        } else {
            SchematicMapView(resort: resort, track: track, fitToTrack: fitToTrack, marker: marker,
                             embedded: embedded, onSelect: onSelect)
        }
    }
}

/// Quellenangabe (Pflicht laut ODbL), klein über der Karte.
struct MapAttribution: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 9))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
            .padding(.bottom, 6)
            .accessibilityIdentifier("map.attribution")
    }
}

/// Karte eines einzelnen Tages oder einer Abfahrt (aus dem Verlauf).
struct DayMapView: View {
    @Environment(AppEnvironment.self) private var environment
    let day: SkiDayRecord
    var highlight: Segment?
    /// Punkte und Abschnitte direkt (laufende Aufnahme); sonst aus dem Speicher.
    var data: TrackData?
    @State private var track: MapTrack?
    @State private var selection: MapSelection?

    var body: some View {
        Group {
            if let resort = environment.resort(id: data?.resortID ?? day.resortID) ?? environment.defaultResort {
                ZStack(alignment: .bottom) {
                    if let track {
                        ResortMap(resort: resort, track: track, fitToTrack: true) { selection = $0 }
                    } else {
                        ProgressView()
                    }
                    VStack(spacing: 6) {
                        if highlight?.kind == .run { SpeedLegend().padding(.horizontal) }
                        MapAttribution(text: resort.manifest.attribution)
                    }
                }
            } else {
                PlaceholderView(title: "Keine Kartendaten", systemImage: "map", message: "Für diesen Tag gibt es keine Karte.")
            }
        }
        .navigationTitle(highlight == nil ? "Karte" : "Abfahrt auf der Karte")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let points = data?.points ?? environment.repository.points(of: day)
            let segments = data?.segments ?? environment.repository.segments(of: day)
            track = MapTrack(points: points, segments: segments, revision: points.count,
                             highlight: highlight.map { $0.startIndex...$0.endIndex }, heatmap: highlight?.kind == .run)
        }
        .sheet(item: $selection) { item in
            if let resort = environment.resort(id: data?.resortID ?? day.resortID) ?? environment.defaultResort {
                ElementDetailSheet(resort: resort, selection: item).presentationDetents([.medium, .large])
            }
        }
    }
}

/// Was die Karte mit dem eigenen Standort macht.
enum UserFollowMode: CaseIterable {
    /// Standort-Punkt mit Blickrichtung wird gezeigt, die Karte bleibt, wo sie ist.
    case off
    /// Karte folgt dem Standort (Norden oben).
    case follow
    /// Karte folgt und dreht sich mit der Blickrichtung.
    case heading

    var next: UserFollowMode {
        switch self { case .off: .follow; case .follow: .heading; case .heading: .off }
    }
}

/// Knopf „Mein Standort“: aus → folgen → mit Blickrichtung drehen.
struct LocateButton: View {
    @Binding var mode: UserFollowMode

    var body: some View {
        Button {
            mode = mode.next
        } label: {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(mode == .off ? Color.primary : Color.accentColor)
        .accessibilityLabel(label)
        .accessibilityIdentifier("map.locate")
    }

    private var icon: String {
        switch mode {
        case .off: "location"
        case .follow: "location.fill"
        case .heading: "location.north.line.fill"
        }
    }

    private var label: String {
        switch mode {
        case .off: "Mein Standort"
        case .follow: "Karte folgt dem Standort"
        case .heading: "Karte dreht mit der Blickrichtung"
        }
    }
}
