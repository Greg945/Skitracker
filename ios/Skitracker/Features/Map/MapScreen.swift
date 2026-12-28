import SwiftData
import SwiftUI

/// Wählt die Kartenansicht: MapLibre mit Offline-Basiskarte, wenn Metal verfügbar ist (jedes
/// iPhone), sonst die vereinfachte Karte (Simulator ohne GPU).
struct ResortMap: View {
    @Environment(AppEnvironment.self) private var environment
    let resort: Resort
    var track: MapTrack?
    var fitToTrack = false
    /// Anteil der Höhe, den eine Tafel unten verdeckt (für den ersten Ausschnitt).
    var coveredBottom: CGFloat = 0
    var marker: GeoPoint?
    /// Text an der Markierung, z. B. das Tempo dort.
    var markerLabel: String?
    /// In einer Liste: Karte mit zwei Fingern bewegen, ein Finger scrollt die Liste.
    var embedded = false
    /// Eigene Zeichen von MapLibre: Kompass (sobald die Karte gedreht ist) und das „i“ mit den Quellen. Im Vollbild aus.
    var showsOrnaments = true
    /// Eigener Standort mit Blickrichtung und Folgen-Modus (nur die große Karte).
    var follow: Binding<UserFollowMode>?
    /// Route und Freunde über der Karte.
    var overlays: MapOverlays = .none
    /// Freien Punkt wählen statt Pisten und Lifte zu öffnen.
    var onTap: ((GeoPoint) -> Void)?
    /// Hütte oder WC angetippt (`overlays.places`).
    var onPlace: (ResortPlace) -> Void = { _ in }
    var onSelect: (MapSelection) -> Void = { _ in }

    var body: some View {
        if MetalSupport.isUsable,
           let style = try? MapStyle.prepare(resortID: resort.id, online: environment.mapSettings.onlineDetail) {
            ResortMapView(resort: resort, styleURL: style, track: track, fitToTrack: fitToTrack, coveredBottom: coveredBottom, marker: marker, markerLabel: markerLabel,
                          embedded: embedded, showsOrnaments: showsOrnaments, follow: follow, overlays: overlays, onTap: onTap, onPlace: onPlace, onSelect: onSelect)
                .ignoresSafeArea(edges: .bottom)
        } else {
            SchematicMapView(resort: resort, track: track, fitToTrack: fitToTrack, marker: marker, markerLabel: markerLabel,
                             embedded: embedded, overlays: overlays, onTap: onTap, onPlace: onPlace, onSelect: onSelect)
        }
    }
}

/// Quellenangabe (Pflicht laut ODbL), klein über der Karte.
struct MapAttribution: View {
    /// Ausführlich stehen die Quellen in den Einstellungen.
    static let short = "© OpenStreetMap · OpenSkiMap"
    static let online = short + " · OpenFreeMap © OpenMapTiles"
    let text: String
    var body: some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, Spacing.s).padding(.vertical, Spacing.xs)
            .background(Theme.surface, in: Capsule())
            .padding(.bottom, Spacing.s)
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
    /// Angetippte Piste (`highlight` ist die Abfahrt).
    @State private var tapped: MapHighlight?
    @State private var marker: GeoPoint?

    private var resort: Resort? { environment.resort(id: data?.resortID ?? day.resortID) ?? environment.defaultResort }

    var body: some View {
        Group {
            if let resort {
                ZStack(alignment: .bottom) {
                    if let track {
                        ResortMap(resort: resort, track: track, fitToTrack: true, marker: marker,
                                  overlays: MapOverlays(highlight: tapped)) { selection = $0 }
                    } else {
                        ProgressView()
                    }
                    VStack(spacing: Spacing.s) {
                        if highlight?.kind == .run { SpeedLegend().padding(.horizontal) }
                        MapAttribution(text: MapAttribution.short)
                    }
                }
            } else {
                PlaceholderView(title: "Keine Kartendaten", systemImage: "map", message: "Für diesen Tag gibt es keine Karte.")
            }
        }
        .navigationTitle(highlight == nil ? "Karte" : "Abfahrt auf der Karte")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let points: [TrackPoint], segments: [Segment]
            if let data {
                (points, segments) = (data.points, data.segments)
            } else {
                let stored = await environment.repository.track(of: day)
                guard !Task.isCancelled, day.modelContext != nil else { return }
                (points, segments) = (stored.points, stored.segments)
            }
            track = MapTrack(points: points, segments: segments, revision: points.count,
                             highlight: highlight.map { $0.startIndex...$0.endIndex }, heatmap: highlight?.kind == .run,
                             topSpeed: highlight == nil ? (data == nil ? day.maxSpeed : segments.map(\.maxSpeed).max()) : nil)
        }
        .elementSheet($selection, resort: resort, marker: $marker)
        .onChange(of: selection) { _, new in tapped = new.flatMap { s in resort.map { MapHighlight(s, resort: $0) } } }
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
                .foregroundStyle(mode == .off ? Theme.textPrimary : Theme.accent)
        }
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
