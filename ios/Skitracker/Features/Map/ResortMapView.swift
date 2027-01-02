import MapLibre
import SwiftUI

/// Ein Track für die Karte: Punkte plus Abschnitte (für die Färbung Abfahrt/Lift).
struct MapTrack: Equatable {
    var points: [TrackPoint]
    var segments: [Segment]
    /// Ändert sich, wenn neue Punkte dazukommen (Live-Aufzeichnung).
    var revision: Int
    /// Optional: nur diesen Punktbereich hervorheben (eine Abfahrt).
    var highlight: ClosedRange<Int>?
    /// Den hervorgehobenen Bereich nach Geschwindigkeit einfärben (Heatmap) und den schnellsten
    /// Punkt markieren.
    var heatmap = false
    /// Was die Farbe der Heatmap zeigt. Bei `.lean` steht im Tempo-Feld der Punkte die Kurvenlage,
    /// umgerechnet auf die Tempo-Skala (0–60° ↔ 0–80 km/h), siehe `MapTrack.fused`.
    var coloring: Coloring = .speed
    /// Höchstgeschwindigkeit der Abfahrt aus der Auswertung. Die fusionierte Bahn misst etwas anders;
    /// die Karte soll trotzdem dieselbe Zahl nennen wie die Werte darunter. Ohne `highlight` (ganzer Tag): Spitze des Tages,
    /// die Karte markiert dann nur diese Stelle.
    var topSpeed: Double?
    /// Sprünge, wenn sie nicht in den Punkten stehen (die fusionierte Bahn hat keine Bewegungsdaten); nil = aus den Punkten.
    var jumps: [JumpMark]?
    /// Laufende Aufnahme: Es kommen nur Punkte dazu, die alten bleiben, wie sie sind.
    var isLive = false

    /// Ein Sprung auf der Karte: Ort der Landung und Flugzeit.
    struct JumpMark: Equatable {
        var coordinate: GeoPoint
        var airtime: Double
    }

    enum Coloring: Equatable { case speed, lean }

    static func == (a: MapTrack, b: MapTrack) -> Bool {
        a.revision == b.revision && a.points.count == b.points.count && a.highlight == b.highlight
            && a.heatmap == b.heatmap && a.coloring == b.coloring && a.topSpeed == b.topSpeed && a.jumps == b.jumps
            && a.points.first?.timestamp == b.points.first?.timestamp
    }

    /// Kurvenlage in Grad, die auf den Höchstwert der Tempo-Skala fällt.
    static let leanScaleMax = 60.0

    /// Beschriftung des markierten Punkts (schnellster bzw. stärkste Kurvenlage).
    func label(at index: Int) -> String {
        switch coloring {
        case .speed: Format.speed(topSpeed ?? SpeedHeatmap.held(points, index))
        case .lean: "\(Int((points[index].speed / (SpeedScale.maxKmh / 3.6) * Self.leanScaleMax).rounded()))°"
        }
    }

    /// Fusionierte Bahn als Track (5 Punkte pro Sekunde), eingefärbt nach Tempo oder Kurvenlage.
    static func fused(_ run: FusedRun, lean: [Double]?, coloring: Coloring, highlight: ClosedRange<Int>? = nil,
                      jumps: [MotionTechnique.Jump] = []) -> MapTrack {
        let step = max(1, Int((0.2 / max((run.samples.last?.t ?? 1) / Double(max(run.samples.count, 1)), 0.01)).rounded()))
        var points: [TrackPoint] = []
        var index: [Int] = []
        for i in Swift.stride(from: 0, to: run.samples.count, by: step) {
            let s = run.samples[i]
            let c = run.coordinate(of: s)
            let value: Double
            switch coloring {
            case .speed: value = s.bodySpeed
            case .lean: value = min(abs(lean?[i] ?? 0), leanScaleMax) / leanScaleMax * (SpeedScale.maxKmh / 3.6)
            }
            points.append(TrackPoint(timestamp: run.date(of: s), coordinate: GeoPoint(latitude: c.latitude, longitude: c.longitude),
                                     altitude: c.altitude, speed: value, horizontalAccuracy: max(s.sigmaEast, s.sigmaNorth)))
            index.append(i)
        }
        guard points.count >= 2 else { return MapTrack(points: [], segments: [], revision: 0) }
        let segment = Segment(kind: .run, start: points[0].timestamp, end: points[points.count - 1].timestamp,
                              startIndex: 0, endIndex: points.count - 1)
        // Hervorhebung in Abtastungen → Punkte
        let mapped = highlight.map { h in
            let lo = index.firstIndex { $0 >= h.lowerBound } ?? 0
            let hi = index.lastIndex { $0 <= h.upperBound } ?? points.count - 1
            return lo...max(lo, hi)
        }
        return MapTrack(points: points, segments: [segment],
                        revision: points.count &+ (coloring == .lean ? 1_000_000 : 0) &+ (mapped?.lowerBound ?? -1) * 7,
                        highlight: mapped ?? 0...(points.count - 1), heatmap: true, coloring: coloring,
                        jumps: jumps.compactMap { jump in
                            points.min { abs($0.timestamp.timeIntervalSince(jump.time)) < abs($1.timestamp.timeIntervalSince(jump.time)) }
                                .map { JumpMark(coordinate: $0.coordinate, airtime: jump.airtime) }
                        })
    }

    /// Stücke, die als Abschnitt (Abfahrt/Lift/Rest) gezeichnet werden, und die Heatmap-Stücke.
    struct Parts {
        struct Part: Equatable { var range: ClosedRange<Int>; var kind: SegmentKind; var dim: Bool }
        var segments: [Part] = []
        var heat: [SpeedHeatmap.Piece] = []
        var fastest: Int?
        /// Sprünge (Flugzeit aus den Bewegungssensoren) der gezeigten Abfahrt; auf der Karte des ganzen Tages keine (Gregs Wunsch).
        var jumps: [JumpMark] = []
    }

    /// So viele Abschnitte am Ende können sich während der Aufnahme noch ändern.
    static let openParts = 2

    /// Während der Aufnahme: fertige Stücke, die auf der Karte stehen bleiben, und das Ende, das alle paar Sekunden neu kommt.
    /// Sonst müsste die Karte am Nachmittag jedes Mal den ganzen Tag neu aufbauen.
    func split(_ parts: Parts) -> (done: [Parts.Part], open: [Parts.Part]) {
        guard isLive, highlight == nil else { return (parts.segments, []) }
        return (Array(parts.segments.dropLast(Self.openParts)), Array(parts.segments.suffix(Self.openParts)))
    }

    /// Gemeinsame Zerlegung für MapLibre und die vereinfachte Karte.
    func parts() -> Parts {
        var out = Parts()
        guard points.count >= 2 else { return out }
        let segs = segments.isEmpty
            ? [Segment(kind: .other, start: .distantPast, end: .distantPast, startIndex: 0, endIndex: points.count - 1)]
            : segments
        let heatRange = heatmap ? highlight : nil
        if highlight == nil, let topSpeed, topSpeed > 0 { out.fastest = SpeedHeatmap.index(ofTopSpeed: topSpeed, in: points) }
        for s in segs {
            let lo = s.startIndex, hi = min(s.endIndex + 1, points.count - 1)   // lückenlos anschließen
            guard hi > lo else { continue }
            if let h = heatRange, h.contains(s.startIndex), h.contains(s.endIndex) { continue }
            let dim = highlight.map { !$0.overlaps(lo...hi) } ?? false
            out.segments.append(.init(range: lo...hi, kind: s.kind, dim: dim))
        }
        if let h = heatRange {
            let r = h.lowerBound...min(h.upperBound + 1, points.count - 1)
            out.heat = SpeedHeatmap.pieces(points, range: r)
            out.fastest = SpeedHeatmap.fastestIndex(points, range: h)
            // Ein Punkt trägt die Flugzeit seit dem vorigen: Die Landung am Ende der Abfahrt steht im Punkt danach (in `r`).
            out.jumps = jumps ?? points[r].compactMap { p in
                guard let air = p.motion?.airtime, air > 0 else { return nil }
                return JumpMark(coordinate: p.coordinate, airtime: air)
            }
        }
        return out
    }
}

/// Offline-Karte eines Skigebiets (MapLibre) mit Pisten, Liften und optional einem Track.
/// Einzige Stelle, die MapLibre kennt; der Rest der App sieht nur diese View.
struct ResortMapView: UIViewRepresentable {
    let resort: Resort
    let styleURL: URL
    var track: MapTrack?
    /// Kamera beim Laden auf den Track statt aufs ganze Skigebiet setzen.
    var fitToTrack = false
    /// Anteil der Höhe, den eine Tafel unten verdeckt. Der erste Ausschnitt liegt darüber.
    var coveredBottom: CGFloat = 0
    /// Erster Ausschnitt um diese Punkte statt ums ganze Skigebiet.
    var area: [GeoPoint] = []
    /// Markierung, z. B. die Stelle, die im Höhenprofil gewählt ist.
    var marker: GeoPoint?
    /// Text an der Markierung, z. B. das Tempo an dieser Stelle.
    var markerLabel: String?
    /// Karte in einer Liste: mit zwei Fingern verschieben, zoomen und drehen, ein Finger scrollt die
    /// Liste. Sonst (große Karte) alles mit einem Finger. Karten sind immer beweglich (7.12.2026).
    var embedded = false
    var showsCompass = true
    var compassTop: CGFloat = 0
    /// Eigener Standort (Punkt mit Blickrichtung) und Folgen-Modus; nil = kein Standort.
    var follow: Binding<UserFollowMode>?
    /// Route (Navigation) und Freunde.
    var overlays: MapOverlays = .none
    var onTap: ((GeoPoint) -> Void)?
    var onPlace: (ResortPlace) -> Void = { _ in }
    var onSelect: (MapSelection) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: .zero, styleURL: styleURL)
        map.delegate = context.coordinator
        map.logoView.isHidden = true
        map.attributionButton.isHidden = true   // Quellen stehen unter Einstellungen → Quellen und Lizenzen
        map.compassViewPosition = .topRight
        // Weltkarte: ganz herauszoomen erlaubt (offline grob, online genau).
        map.minimumZoomLevel = 1
        map.maximumZoomLevel = 17.5
        map.setCenter(CLLocationCoordinate2D(latitude: resort.manifest.center[1], longitude: resort.manifest.center[0]),
                      zoomLevel: resort.manifest.zoom, animated: false)
        // UI-Test: `-mapZoom <n>` (z. B. 2 = Weltkarte), da Kartengesten im Test nicht gehen.
        if follow != nil, UserDefaults.standard.object(forKey: "mapZoom") != nil {
            map.setZoomLevel(UserDefaults.standard.double(forKey: "mapZoom"), animated: false)
        }
        context.coordinator.installTapRecognizer(on: map)
        if follow != nil {
            // MapLibre zeichnet Punkt, Genauigkeitskreis und Blickrichtung (Kompass) selbst und
            // misst nur, solange die Karte sichtbar ist.
            map.showsUserLocation = true
            map.showsUserHeadingIndicator = true
        }
        map.accessibilityIdentifier = "map.view"
        if embedded {
            // Zwei-Finger-Ziehen würde sonst neigen statt verschieben.
            map.isPitchEnabled = false
            for case let pan as UIPanGestureRecognizer in map.gestureRecognizers ?? [] {
                pan.minimumNumberOfTouches = 2
            }
            // Während die Karte bewegt wird, darf die Liste nicht mitscrollen.
            for gesture in map.gestureRecognizers ?? []
            where gesture is UIPanGestureRecognizer || gesture is UIPinchGestureRecognizer
                || gesture is UIRotationGestureRecognizer {
                gesture.addTarget(context.coordinator, action: #selector(Coordinator.embeddedMapGesture(_:)))
            }
        }
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        context.coordinator.parent = self
        let compass: MLNOrnamentVisibility = showsCompass ? .adaptive : .hidden
        if map.compassView.compassVisibility != compass { map.compassView.compassVisibility = compass }
        // DEVICE-VERIFY: MapLibre misst den Abstand ab der Safe Area, `compassTop` ab dem Bildschirmrand.
        let margins = CGPoint(x: 16, y: max(8, compassTop - map.safeAreaInsets.top + 8))
        if map.compassViewMargins != margins { map.compassViewMargins = margins }
        if map.styleURL != styleURL { map.styleURL = styleURL }   // z. B. Online-Karte umgeschaltet
        context.coordinator.applyFollow(on: map)
        context.coordinator.updateTrack(on: map)
        context.coordinator.updateMarker()
        context.coordinator.updateOverlays()
        context.coordinator.updateHighlight(on: map)
    }

    @MainActor
    final class Coordinator: NSObject, MLNMapViewDelegate, UIGestureRecognizerDelegate {
        var parent: ResortMapView
        private var trackSource: MLNShapeSource?
        /// Das Ende der laufenden Aufnahme, siehe `MapTrack.split`.
        private var openTrackSource: MLNShapeSource?
        /// Fertige Stücke, die gerade auf der Karte liegen, und der Beginn ihres Tages; nil = neu aufbauen.
        private var shownDone: (start: Date?, parts: [MapTrack.Parts.Part])?
        private var pointSource: MLNShapeSource?
        /// Schnellster Punkt und Sprünge des Tracks.
        private var trackPointFeatures: [MLNPointFeature] = []
        private var shownMarker: GeoPoint?
        private var shownMarkerLabel: String?
        private var shownTrack: MapTrack?
        private var didFit = false

        init(_ parent: ResortMapView) { self.parent = parent }

        /// Liste (umgebende Scroll-Ansicht) sperren, solange eine Kartengeste läuft.
        @objc func embeddedMapGesture(_ gesture: UIGestureRecognizer) {
            var view = gesture.view?.superview
            while let v = view, !(v is UIScrollView) { view = v.superview }
            guard let scroll = view as? UIScrollView else { return }
            switch gesture.state {
            case .began: activeMapGestures += 1
            case .ended, .cancelled, .failed: activeMapGestures = max(0, activeMapGestures - 1)
            default: return
            }
            scroll.isScrollEnabled = activeMapGestures == 0
        }

        /// Verschieben, Zoomen und Drehen laufen oft gleichzeitig.
        private var activeMapGestures = 0

        nonisolated func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            MainActor.assumeIsolated {
                // Neuer Stil (auch nach dem Umschalten): Track und Markierung neu setzen.
                shownTrack = nil
                shownDone = nil
                shownMarker = nil
                addSunLayer(to: style)   // zuerst, damit sie unter den Pisten liegt
                addResortLayers(to: style)
                addTrackLayers(to: style)
                addOverlayLayers(to: style)
                shownOverlays = nil
                fitResort(on: mapView)
                updateTrack(on: mapView)
                updateMarker()
                updateOverlays()
                updateHighlight(on: mapView)
            }
        }

        /// Erster Ausschnitt ohne Track: das ganze Skigebiet im freien Teil der Karte.
        private func fitResort(on map: MLNMapView) {
            guard !didFit, !parent.fitToTrack, parent.overlays.highlight == nil, parent.follow?.wrappedValue ?? .off == .off,
                  parent.follow == nil || UserDefaults.standard.object(forKey: "mapZoom") == nil else { return }
            didFit = true
            if !parent.area.isEmpty { fit(parent.area, on: map); return }
            fit(parent.resort.pistes.flatMap(\.line) + parent.resort.lifts.flatMap(\.line), on: map)
        }

        private func fit(_ points: [GeoPoint], on map: MLNMapView) {
            let lats = points.map(\.latitude), lons = points.map(\.longitude)
            guard map.bounds.height > 0, let south = lats.min(), let north = lats.max(), let west = lons.min(), let east = lons.max() else { return }
            let bounds = MLNCoordinateBounds(sw: CLLocationCoordinate2D(latitude: south, longitude: west),
                                             ne: CLLocationCoordinate2D(latitude: north, longitude: east))
            let isCovered = parent.coveredBottom > 0
            let padding = UIEdgeInsets(top: parent.follow != nil ? 170 : isCovered ? 110 : 60, left: isCovered ? 24 : 40,
                                       bottom: isCovered ? map.bounds.height * parent.coveredBottom + 24 : 60, right: isCovered ? 24 : 40)
            map.setVisibleCoordinateBounds(bounds, edgePadding: padding, animated: false, completionHandler: nil)
        }

        // MARK: Eigener Standort

        private var appliedFollow: UserFollowMode?

        func applyFollow(on map: MLNMapView) {
            guard let mode = parent.follow?.wrappedValue, mode != appliedFollow else { return }
            appliedFollow = mode
            let target: MLNUserTrackingMode = switch mode {
            case .off: .none
            case .follow: .follow
            case .heading: .followWithHeading
            }
            if map.userTrackingMode != target {
                if mode != .off, map.zoomLevel < 13 { map.setZoomLevel(15, animated: false) }
                map.setUserTrackingMode(target, animated: true, completionHandler: nil)
            }
        }

        /// Verschieben beendet das Folgen (macht MapLibre selbst); den Knopf nachziehen.
        nonisolated func mapView(_ mapView: MLNMapView, didChange mode: MLNUserTrackingMode, animated: Bool) {
            MainActor.assumeIsolated {
                let follow: UserFollowMode = switch mode {
                case .follow: .follow
                case .followWithHeading, .followWithCourse: .heading
                default: .off
                }
                appliedFollow = follow
                if let binding = parent.follow, binding.wrappedValue != follow { binding.wrappedValue = follow }
            }
        }

        // MARK: Pisten und Lifte

        private static func pisteColor(_ d: PisteDifficulty) -> UIColor {
            switch d {
            case .novice, .easy: UIColor(red: 0x2a / 255, green: 0x6f / 255, blue: 0xdb / 255, alpha: 1)
            case .intermediate: UIColor(red: 0xd9 / 255, green: 0x2a / 255, blue: 0x2a / 255, alpha: 1)
            case .advanced, .expert: UIColor(red: 0x1b / 255, green: 0x1b / 255, blue: 0x1b / 255, alpha: 1)
            case .freeride, .extreme: UIColor(red: 0xe8 / 255, green: 0x89 / 255, blue: 0x0c / 255, alpha: 1)
            case .unknown: UIColor(red: 0x7d / 255, green: 0x7d / 255, blue: 0x7d / 255, alpha: 1)
            }
        }

        /// Farbgruppe einer Piste (gleiche Farbe = gleiche Gruppe).
        private static func colorGroup(_ d: PisteDifficulty) -> String {
            switch d {
            case .novice, .easy: "blue"
            case .intermediate: "red"
            case .advanced, .expert: "black"
            case .freeride, .extreme: "freeride"
            case .unknown: "other"
            }
        }

        private func addResortLayers(to style: MLNStyle) {
            let resort = parent.resort
            // Pisten werden in Swift nach Farbe und Strichart auf eigene Quellen verteilt. Jede Ebene
            // hat dann nur konstante Werte, ohne Filter und ohne datengetriebenes line-dasharray
            // (das lässt MapLibre nicht zu und stürzt ab).
            enum Dash: String { case solid, connection, freeride }
            struct Bucket { var color: UIColor; var lines: [MLNPolylineFeature] = []; var areas: [MLNPolygonFeature] = [] }
            var buckets: [String: Bucket] = [:]
            var order: [String] = []
            for p in resort.pistes {
                var coords = p.line.map(\.clLocation)
                guard coords.count >= 2 else { continue }
                let attributes: [String: Any] = ["id": p.id, "ref": p.ref ?? ""]
                let dash: Dash = p.isArea ? .solid
                    : (p.difficulty == .freeride || p.difficulty == .extreme) ? .freeride
                    : p.isConnection ? .connection : .solid
                let key = Self.colorGroup(p.difficulty) + "-" + dash.rawValue
                if buckets[key] == nil {
                    buckets[key] = Bucket(color: Self.pisteColor(p.difficulty))
                    order.append(key)
                }
                if p.isArea {
                    guard coords.count >= 3 else { continue }
                    let f = MLNPolygonFeature(coordinates: &coords, count: UInt(coords.count))
                    f.attributes = attributes
                    buckets[key]!.areas.append(f)
                } else {
                    let f = MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))
                    f.attributes = attributes
                    buckets[key]!.lines.append(f)
                }
            }

            let liftFeatures: [MLNPolylineFeature] = resort.lifts.map { l in
                var coords = l.line.map(\.clLocation)
                let f = MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))
                f.attributes = ["id": l.id, "name": l.name ?? "", "ref": l.ref ?? "", "kind": l.kind.rawValue]
                return f
            }
            let lifts = MLNShapeSource(identifier: "lifts", shapes: liftFeatures)
            style.addSource(lifts)

            let runWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 1.2, 15, 3.5, 17, 6])
            var areaLayers: [MLNStyleLayer] = []
            var lineLayers: [MLNStyleLayer] = []
            var labelLayers: [MLNStyleLayer] = []
            for key in order {
                guard let bucket = buckets[key] else { continue }
                let colorValue = NSExpression(forConstantValue: bucket.color)
                if !bucket.areas.isEmpty {
                    let source = MLNShapeSource(identifier: "run-areas-\(key)", shapes: bucket.areas)
                    style.addSource(source)
                    let areas = MLNFillStyleLayer(identifier: "run-areas-\(key)", source: source)
                    areas.fillColor = colorValue
                    areas.fillOpacity = NSExpression(forConstantValue: 0.12)
                    areaLayers.append(areas)
                }
                guard !bucket.lines.isEmpty else { continue }
                let source = MLNShapeSource(identifier: "runs-\(key)", shapes: bucket.lines)
                style.addSource(source)
                let lines = MLNLineStyleLayer(identifier: "runs-line-\(key)", source: source)
                lines.lineColor = colorValue
                lines.lineWidth = runWidth
                if key.hasSuffix(Dash.freeride.rawValue) {
                    lines.lineDashPattern = NSExpression(forConstantValue: [2, 1.5])
                } else if key.hasSuffix(Dash.connection.rawValue) {
                    lines.lineDashPattern = NSExpression(forConstantValue: [1, 1])
                } else {
                    lines.lineCap = NSExpression(forConstantValue: "round")
                }
                lines.lineJoin = NSExpression(forConstantValue: "round")
                lineLayers.append(lines)

                let labels = MLNSymbolStyleLayer(identifier: "runs-label-\(key)", source: source)
                labels.minimumZoomLevel = 12.5
                labels.text = NSExpression(mglJSONObject: ["get", "ref"])
                labels.textFontNames = NSExpression(forConstantValue: ["NotoSansMedium"])
                labels.textFontSize = NSExpression(forConstantValue: 11)
                labels.symbolPlacement = NSExpression(forConstantValue: "line")
                labels.symbolSpacing = NSExpression(forConstantValue: 250)
                labels.textColor = NSExpression(forConstantValue: UIColor.white)
                labels.textHaloColor = colorValue
                labels.textHaloWidth = NSExpression(forConstantValue: 2.5)
                labelLayers.append(labels)
            }
            // Reihenfolge: Flächen, Pistenlinien, Lifte, Beschriftungen
            for layer in areaLayers + lineLayers { style.addLayer(layer) }

            let liftCasing = MLNLineStyleLayer(identifier: "lifts-casing", source: lifts)
            liftCasing.lineColor = NSExpression(forConstantValue: UIColor.white)
            liftCasing.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 3, 16, 6])
            style.addLayer(liftCasing)
            let liftLine = MLNLineStyleLayer(identifier: "lifts-line", source: lifts)
            liftLine.lineColor = NSExpression(forConstantValue: UIColor(white: 0.1, alpha: 1))
            liftLine.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 1.2, 16, 2.5])
            style.addLayer(liftLine)

            addClosedLayer(to: style)
            addHighlightLayers(to: style)
            for layer in labelLayers { style.addLayer(layer) }

            let liftLabels = MLNSymbolStyleLayer(identifier: "lifts-label", source: lifts)
            liftLabels.minimumZoomLevel = 12
            liftLabels.text = NSExpression(mglJSONObject: ["concat", ["get", "ref"], " ", ["get", "name"]])
            liftLabels.textFontNames = NSExpression(forConstantValue: ["NotoSansRegular"])
            liftLabels.textFontSize = NSExpression(forConstantValue: 11)
            liftLabels.symbolPlacement = NSExpression(forConstantValue: "line-center")
            liftLabels.textColor = NSExpression(forConstantValue: UIColor(white: 0.1, alpha: 1))
            liftLabels.textHaloColor = NSExpression(forConstantValue: UIColor.white)
            liftLabels.textHaloWidth = NSExpression(forConstantValue: 1.5)
            liftLabels.textOffset = NSExpression(forConstantValue: NSValue(cgVector: CGVector(dx: 0, dy: -0.8)))
            style.addLayer(liftLabels)
        }

        // MARK: Track

        private func addTrackLayers(to style: MLNStyle) {
            // Ohne Vereinfachung: Bei der Kurvenlage besteht die Bahn aus vielen Stücken von wenigen
            // Metern, die MapLibre sonst (Toleranz 0,375 px) als zu kurz verwirft.
            let source = MLNShapeSource(identifier: "track", shape: nil, options: [.simplificationTolerance: 0])
            style.addSource(source)
            trackSource = source
            let open = MLNShapeSource(identifier: "track-open", shape: nil, options: [.simplificationTolerance: 0])
            style.addSource(open)
            openTrackSource = open
            let sources = [(source, ""), (open, "-open")]
            for (source, suffix) in sources {
                let casing = MLNLineStyleLayer(identifier: "track-casing" + suffix, source: source)
                casing.predicate = NSPredicate(format: "kind == 'run' OR kind == 'heat'")
                // Die eigene Spur ist rot wie eine rote Piste, ihr nachtblauer Rand unterscheidet sie
                casing.lineColor = NSExpression(mglJSONObject: ["match", ["get", "kind"], "run", "#14284F", "#FFFFFF"])
                casing.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 4.5, 16, 10])
                casing.lineOpacity = NSExpression(mglJSONObject: ["case", ["get", "dim"], 0.3, 1])
                style.addLayer(casing)
            }
            let heat: [Any] = ["interpolate", ["linear"], ["get", "kmh"]] + SpeedScale.stops.flatMap { [$0.kmh as Any, $0.hex as Any] }
            let trackColor = NSExpression(mglJSONObject: ["match", ["get", "kind"], "heat", heat,
                                                          "run", "#D42A34", "lift", "#14284F", "#1C5247"])
            let trackWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 2, 16, 5])
            let trackOpacity = NSExpression(mglJSONObject: ["case", ["get", "dim"], 0.3, 1])
            // Liftfahrten gestrichelt: eigene Ebene, da line-dasharray nicht datengetrieben sein darf.
            for (id, isLift) in [("track-line", false), ("track-line-lift", true)] {
                for (source, suffix) in sources {
                    let line = MLNLineStyleLayer(identifier: id + suffix, source: source)
                    line.predicate = NSPredicate(format: isLift ? "kind == 'lift'" : "kind != 'lift'")
                    line.lineColor = trackColor
                    line.lineWidth = trackWidth
                    line.lineOpacity = trackOpacity
                    if isLift { line.lineDashPattern = NSExpression(forConstantValue: [1, 1.5]) }
                    line.lineCap = NSExpression(forConstantValue: isLift ? "butt" : "round")
                    line.lineJoin = NSExpression(forConstantValue: "round")
                    style.addLayer(line)
                }
            }

            // Schnellster Punkt und Markierung aus dem Höhenprofil
            let points = MLNShapeSource(identifier: "track-points", shape: nil)
            style.addSource(points)
            pointSource = points
            let dots = MLNCircleStyleLayer(identifier: "track-points-circle", source: points)
            dots.circleRadius = NSExpression(mglJSONObject: ["match", ["get", "role"], "cursor", 7, "jump", 8, 6])
            dots.circleColor = NSExpression(mglJSONObject: ["match", ["get", "role"], "cursor", "#D42A34", "jump", "#A9CBE0", "#14284F"])
            dots.circleStrokeColor = NSExpression(mglJSONObject: ["match", ["get", "role"], "jump", "#14284F", "#FFFFFF"])
            dots.circleStrokeWidth = NSExpression(forConstantValue: 2.5)
            style.addLayer(dots)
            // Sprünge: eigene Ebene ohne Überlappung, sonst sind viele Sprünge an einer Stelle unlesbar (der Punkt bleibt).
            for (id, isJump) in [("track-points-jump-label", true), ("track-points-label", false)] {
                let labels = MLNSymbolStyleLayer(identifier: id, source: points)
                labels.predicate = NSPredicate(format: isJump ? "role == 'jump'" : "role != 'jump'")
                labels.text = NSExpression(mglJSONObject: ["get", "label"])
                labels.textFontNames = NSExpression(forConstantValue: ["NotoSansMedium"])
                labels.textFontSize = NSExpression(forConstantValue: 12)
                labels.textOffset = NSExpression(forConstantValue: NSValue(cgVector: CGVector(dx: 0, dy: -1.4)))
                labels.textHaloColor = NSExpression(forConstantValue: UIColor.white)
                labels.textHaloWidth = NSExpression(forConstantValue: 2)
                labels.textAllowsOverlap = NSExpression(forConstantValue: !isJump)
                style.addLayer(labels)
            }
        }

        func updateMarker() {
            guard let source = pointSource, parent.marker != shownMarker || parent.markerLabel != shownMarkerLabel || source.shape == nil else { return }
            shownMarker = parent.marker
            shownMarkerLabel = parent.markerLabel
            var features: [MLNPointFeature] = []
            features += trackPointFeatures
            if let m = parent.marker {
                let f = MLNPointFeature()
                f.coordinate = m.clLocation
                f.attributes = ["role": "cursor", "label": parent.markerLabel ?? ""]
                features.append(f)
            }
            source.shape = features.isEmpty ? nil : MLNShapeCollectionFeature(shapes: features)
        }

        func updateTrack(on map: MLNMapView) {
            guard let source = trackSource, parent.track != shownTrack else { return }
            shownTrack = parent.track
            guard let track = parent.track, track.points.count >= 2 else {
                source.shape = nil
                openTrackSource?.shape = nil
                shownDone = nil
                trackPointFeatures = []
                return
            }
            let parts = track.parts(), (done, open) = track.split(parts), start = track.points.first?.timestamp
            if !track.isLive || shownDone?.start != start || shownDone?.parts != done {
                source.shape = MLNShapeCollectionFeature(shapes: Self.features(for: track, segments: done, heat: parts.heat))
                shownDone = track.isLive ? (start, done) : nil
            }
            openTrackSource?.shape = open.isEmpty ? nil : MLNShapeCollectionFeature(shapes: Self.features(for: track, segments: open))
            trackPointFeatures = parts.fastest.map { i in
                let f = MLNPointFeature()
                f.coordinate = track.points[i].coordinate.clLocation
                f.attributes = ["role": "fastest", "label": track.label(at: i)]
                return [f]
            } ?? []
            trackPointFeatures += parts.jumps.map { jump in
                let f = MLNPointFeature()
                f.coordinate = jump.coordinate.clLocation
                f.attributes = ["role": "jump", "label": Format.jump(jump.airtime)]
                return f
            }
            shownMarker = nil
            pointSource?.shape = nil
            updateMarker()
            if parent.fitToTrack, !didFit {
                didFit = true
                let range = track.highlight ?? 0...(track.points.count - 1)
                fit(track.points[range].map(\.coordinate), on: map)
            }
        }

        /// Ein Linienstück je Abschnitt (Abfahrt, Lift, Rest), damit die Farbe passt, plus die
        /// Heatmap-Stücke mit ihrer Geschwindigkeit.
        static func features(for track: MapTrack, segments: [MapTrack.Parts.Part], heat: [SpeedHeatmap.Piece] = []) -> [MLNPolylineFeature] {
            func line(_ r: ClosedRange<Int>) -> MLNPolylineFeature {
                var coords = track.points[r].map(\.coordinate.clLocation)
                return MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))
            }
            let segments = segments.map { p in
                let f = line(p.range)
                f.attributes = ["kind": p.kind == .run || p.kind == .lift ? p.kind.rawValue : "other", "dim": p.dim]
                return f
            }
            let heat = heat.map { p in
                let f = line(p.range)
                f.attributes = ["kind": "heat", "kmh": p.speed * 3.6, "dim": false]
                return f
            }
            return segments + heat   // Heatmap zuletzt, also obenauf
        }

        // MARK: Sonne

        private var sunSource: MLNShapeSource?
        private var shownSun: SunSnapshot?

        /// Breiter Marker-Strich unter den Pistenlinien, wo gerade die Sonne scheint.
        private func addSunLayer(to style: MLNStyle) {
            let source = MLNShapeSource(identifier: "sun", shape: nil, options: nil)
            style.addSource(source)
            sunSource = source
            shownSun = nil
            let line = MLNLineStyleLayer(identifier: "sun-line", source: source)
            line.lineColor = NSExpression(forConstantValue: UIColor(Theme.sunMark))
            line.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 5, 15, 14, 17, 22])
            line.lineCap = NSExpression(forConstantValue: "round")
            line.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(line)
        }

        private func updateSun() {
            guard let source = sunSource, parent.overlays.sun != shownSun else { return }
            shownSun = parent.overlays.sun
            let lines = (parent.overlays.sun?.lit ?? []).map { points -> MLNPolyline in
                var coords = points.map(\.clLocation)
                return MLNPolyline(coordinates: &coords, count: UInt(coords.count))
            }
            source.shape = lines.isEmpty ? nil : MLNMultiPolyline(polylines: lines)
        }

        // MARK: Geschlossene Anlagen

        private var closedSource: MLNShapeSource?
        private var shownClosed: [[GeoPoint]]?

        /// Heller Strich über den Linien: Geschlossenes tritt zurück, die Nummern bleiben lesbar.
        private func addClosedLayer(to style: MLNStyle) {
            let source = MLNShapeSource(identifier: "closed", shape: nil, options: nil)
            style.addSource(source)
            closedSource = source
            shownClosed = nil
            let line = MLNLineStyleLayer(identifier: "closed-line", source: source)
            line.lineColor = NSExpression(forConstantValue: UIColor.white)
            line.lineOpacity = NSExpression(forConstantValue: 0.78)
            line.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 3, 15, 5.5, 17, 9])
            line.lineCap = NSExpression(forConstantValue: "round")
            line.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(line)
        }

        private func updateClosed() {
            guard let source = closedSource, parent.overlays.faded != shownClosed else { return }
            shownClosed = parent.overlays.faded
            let lines = parent.overlays.faded.map { points -> MLNPolyline in
                var coords = points.map(\.clLocation)
                return MLNPolyline(coordinates: &coords, count: UInt(coords.count))
            }
            source.shape = lines.isEmpty ? nil : MLNMultiPolyline(polylines: lines)
        }

        // MARK: Angetippte Piste

        private var highlightSource: MLNShapeSource?
        private var highlightLine: MLNLineStyleLayer?
        private var shownHighlight: MapHighlight?

        /// Dick in ihrer Farbe mit weißem Saum und Tinte-Rand: hebt sich von jeder Pistenfarbe ab. Die Nummern liegen darüber.
        private func addHighlightLayers(to style: MLNStyle) {
            let source = MLNShapeSource(identifier: "highlight", shape: nil, options: nil)
            style.addSource(source)
            highlightSource = source
            shownHighlight = nil
            func layer(_ id: String, _ color: UIColor, _ widths: [Double]) -> MLNLineStyleLayer {
                let line = MLNLineStyleLayer(identifier: id, source: source)
                line.lineColor = NSExpression(forConstantValue: color)
                line.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, widths[0], 15, widths[1], 17, widths[2]])
                line.lineCap = NSExpression(forConstantValue: "round")
                line.lineJoin = NSExpression(forConstantValue: "round")
                style.addLayer(line)
                return line
            }
            _ = layer("highlight-outline", UIColor(Theme.ink), [9, 15, 20])
            _ = layer("highlight-casing", .white, [6.5, 12, 17])
            highlightLine = layer("highlight-line", UIColor(Theme.ink), [3.5, 7, 11])
        }

        func updateHighlight(on map: MLNMapView) {
            guard let source = highlightSource, parent.overlays.highlight != shownHighlight else { return }
            let isNew = parent.overlays.highlight?.id != shownHighlight?.id
            shownHighlight = parent.overlays.highlight
            guard let highlight = shownHighlight else { source.shape = nil; return }
            highlightLine?.lineColor = NSExpression(forConstantValue: highlight.difficulty.map(Self.pisteColor) ?? UIColor(Theme.ink))
            source.shape = highlight.lines.isEmpty ? nil : MLNMultiPolyline(polylines: highlight.lines.map { points in
                var coords = points.map(\.clLocation)
                return MLNPolyline(coordinates: &coords, count: UInt(coords.count))
            })
            // Erst nach dem Aktualisieren der Ansicht: Das Bewegen beendet das Folgen und ändert damit deren Zustand.
            if isNew { DispatchQueue.main.async { [weak self, weak map] in if let map { self?.reveal(highlight, on: map) } } }
        }

        /// Rückt die Piste über das Blatt, falls sie nicht schon ganz im freien Teil der Karte liegt.
        private func reveal(_ highlight: MapHighlight, on map: MLNMapView) {
            guard shownHighlight?.id == highlight.id, map.bounds.height > 0 else { return }
            let padding = UIEdgeInsets(top: parent.follow == nil ? 110 : 150, left: 32,
                                       bottom: map.bounds.height * MapHighlight.sheetFraction + 24, right: 32)
            if let point = highlight.point {
                // Nur verschieben, der Zoom bleibt.
                let shown = map.convert(point.clLocation, toPointTo: map), free = map.bounds.inset(by: padding)
                if free.contains(shown) { return }
                let center = CGPoint(x: map.bounds.midX + shown.x - free.midX, y: map.bounds.midY + shown.y - free.midY)
                map.setCenter(map.convert(center, toCoordinateFrom: map), animated: true)
                return
            }
            let points = highlight.lines.flatMap { $0 }
            let lats = points.map(\.latitude), lons = points.map(\.longitude)
            guard let south = lats.min(), let north = lats.max(), let west = lons.min(), let east = lons.max() else { return }
            let bounds = MLNCoordinateBounds(sw: CLLocationCoordinate2D(latitude: south, longitude: west),
                                             ne: CLLocationCoordinate2D(latitude: north, longitude: east))
            let shown = map.convert(bounds, toRectTo: map)
            if map.bounds.inset(by: padding).contains(shown), max(shown.width, shown.height) >= 60 { return }
            map.setVisibleCoordinateBounds(bounds, edgePadding: padding, animated: true, completionHandler: nil)
        }

        // MARK: Route und Freunde

        private var routeSource: MLNShapeSource?
        private var friendSource: MLNShapeSource?
        private var shownOverlays: MapOverlays?

        private func addOverlayLayers(to style: MLNStyle) {
            let route = MLNShapeSource(identifier: "route", shape: nil, options: nil)
            style.addSource(route)
            routeSource = route
            let casing = MLNLineStyleLayer(identifier: "route-casing", source: route)
            casing.lineColor = NSExpression(forConstantValue: UIColor(Theme.ink))
            casing.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 6, 16, 12])
            casing.lineCap = NSExpression(forConstantValue: "round")
            casing.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(casing)
            let line = MLNLineStyleLayer(identifier: "route-line", source: route)
            line.lineColor = NSExpression(forConstantValue: UIColor(Theme.marker))
            line.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 3.5, 16, 8])
            line.lineCap = NSExpression(forConstantValue: "round")
            line.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(line)

            addPlaceLayers(to: style)

            let friends = MLNShapeSource(identifier: "friends", shape: nil, options: nil)
            style.addSource(friends)
            friendSource = friends
            let halo = MLNCircleStyleLayer(identifier: "friends-circle", source: friends)
            halo.circleRadius = NSExpression(forConstantValue: 13)
            halo.circleColor = NSExpression(mglJSONObject: ["get", "color"])
            halo.circleStrokeColor = NSExpression(forConstantValue: UIColor.white)
            halo.circleStrokeWidth = NSExpression(forConstantValue: 3)
            style.addLayer(halo)
            let initial = MLNSymbolStyleLayer(identifier: "friends-initial", source: friends)
            initial.text = NSExpression(mglJSONObject: ["get", "initial"])
            initial.textFontNames = NSExpression(forConstantValue: ["NotoSansMedium"])
            initial.textFontSize = NSExpression(forConstantValue: 14)
            initial.textColor = NSExpression(forConstantValue: UIColor.white)
            initial.textAllowsOverlap = NSExpression(forConstantValue: true)
            initial.textIgnoresPlacement = NSExpression(forConstantValue: true)
            style.addLayer(initial)
            let label = MLNSymbolStyleLayer(identifier: "friends-label", source: friends)
            label.text = NSExpression(mglJSONObject: ["get", "label"])
            label.textFontNames = NSExpression(forConstantValue: ["NotoSansMedium"])
            label.textFontSize = NSExpression(forConstantValue: 12)
            label.textOffset = NSExpression(forConstantValue: NSValue(cgVector: CGVector(dx: 0, dy: 1.9)))
            label.textAnchor = NSExpression(forConstantValue: "top")
            label.textColor = NSExpression(forConstantValue: UIColor(Theme.ink))
            label.textHaloColor = NSExpression(forConstantValue: UIColor.white)
            label.textHaloWidth = NSExpression(forConstantValue: 2)
            label.textAllowsOverlap = NSExpression(forConstantValue: true)
            style.addLayer(label)
        }

        // MARK: Hütten und WCs

        private var placeSource: MLNShapeSource?
        /// Was gerade als Schildchen auf der Karte liegt, und welches davon hervorgehoben ist.
        private var shownPins = PlacePins([])
        private var shownPlace: String?

        private static func imageName(_ kind: ResortPlace.Kind, beside: Bool, selected: Bool) -> String {
            "place-\(kind.rawValue)" + (beside ? "-beside" : "") + (selected ? "-selected" : "")
        }

        /// Rundes Schildchen mit Symbol. Bei `beside` ist links so viel leer, dass es neben dem Ort steht.
        private static func image(_ kind: ResortPlace.Kind, beside: Bool, selected: Bool) -> UIImage {
            let side = PlacePins.diameter + 12, shift = beside ? PlacePins.sideOffset : 0
            let size = CGSize(width: side + 2 * shift, height: side)
            let symbol = UIImage(systemName: ResortPlace(id: "", kind: kind, lat: 0, lon: 0).systemImage,
                                 withConfiguration: UIImage.SymbolConfiguration(pointSize: PlacePins.diameter * 0.46, weight: .bold))?
                .withTintColor(.white, renderingMode: .alwaysOriginal)
            return UIGraphicsImageRenderer(size: size).image { ctx in
                let center = CGPoint(x: size.width / 2 + shift, y: side / 2)
                func circle(_ diameter: Double, _ color: UIColor) {
                    color.setFill()
                    ctx.cgContext.fillEllipse(in: CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter))
                }
                if selected { circle(PlacePins.diameter + 11, UIColor(Theme.ink)) }
                circle(PlacePins.diameter + (selected ? 5 : 3), .white)
                circle(PlacePins.diameter, UIColor(kind.color))
                if let symbol {
                    symbol.draw(at: CGPoint(x: center.x - symbol.size.width / 2, y: center.y - symbol.size.height / 2))
                }
            }
        }

        private func addPlaceLayers(to style: MLNStyle) {
            for kind in [ResortPlace.Kind.hut, .toilet, .rescue] {
                for beside in [false, true] {
                    for selected in [false, true] {
                        style.setImage(Self.image(kind, beside: beside, selected: selected), forName: Self.imageName(kind, beside: beside, selected: selected))
                    }
                }
            }
            let source = MLNShapeSource(identifier: "places", shape: nil, options: nil)
            style.addSource(source)
            placeSource = source
            shownPins = PlacePins([])
            shownPlace = nil
            let pins = MLNSymbolStyleLayer(identifier: "places-pin", source: source)
            pins.minimumZoomLevel = Float(PlacePins.minimumZoom)
            pins.iconImageName = NSExpression(mglJSONObject: ["get", "icon"])
            pins.iconScale = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], PlacePins.small.zoom, PlacePins.small.scale, PlacePins.fullZoom, 1])
            // Eingeschaltet heißt: alle sind da, auch wenn sie sich in der Übersicht berühren.
            pins.iconAllowsOverlap = NSExpression(forConstantValue: true)
            style.addLayer(pins)
            // Namen erst beim Hineinzoomen und nur, wo Platz ist.
            let names = MLNSymbolStyleLayer(identifier: "places-name", source: source)
            names.minimumZoomLevel = 12.5
            names.text = NSExpression(mglJSONObject: ["get", "name"])
            names.textFontNames = NSExpression(forConstantValue: ["NotoSansMedium"])
            names.textFontSize = NSExpression(forConstantValue: 12)
            names.textAnchor = NSExpression(forConstantValue: "top")
            names.textOffset = NSExpression(forConstantValue: NSValue(cgVector: CGVector(dx: 0, dy: 1.35)))
            names.textColor = NSExpression(forConstantValue: UIColor(ResortPlace.Kind.hut.color))
            names.textHaloColor = NSExpression(forConstantValue: UIColor.white)
            names.textHaloWidth = NSExpression(forConstantValue: 2)
            style.addLayer(names)
        }

        private func updatePlaces() {
            guard let source = placeSource else { return }
            let pins = PlacePins(parent.overlays.places), selected = parent.overlays.highlight?.point == nil ? nil : parent.overlays.highlight?.id
            guard pins != shownPins || selected != shownPlace else { return }
            shownPins = pins
            shownPlace = selected
            let features = pins.pins.map { pin -> MLNPointFeature in
                let f = MLNPointFeature()
                f.coordinate = pin.place.point.clLocation
                f.attributes = ["icon": Self.imageName(pin.place.kind, beside: pin.isBeside, selected: pin.place.id == selected),
                                "name": pin.place.name ?? ""]
                return f
            }
            source.shape = features.isEmpty ? nil : MLNShapeCollectionFeature(shapes: features)
        }

        func updateOverlays() {
            updateSun()
            updatePlaces()
            updateClosed()
            guard routeSource != nil, parent.overlays != shownOverlays else { return }
            shownOverlays = parent.overlays
            let o = parent.overlays
            if o.route.count >= 2 {
                var coords = o.route.map(\.clLocation)
                routeSource?.shape = MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))
            } else {
                routeSource?.shape = nil
            }
            let pins = o.friends.map { f -> MLNPointFeature in
                let p = MLNPointFeature()
                p.coordinate = f.point.clLocation
                p.attributes = ["initial": f.initial, "label": "\(f.name)\n\(f.detail)", "color": f.color]
                return p
            }
            friendSource?.shape = pins.isEmpty ? nil : MLNShapeCollectionFeature(shapes: pins)
        }

        // MARK: Antippen

        private lazy var picker = ElementPicker(resort: parent.resort)

        /// Eigener Tipp-Erkenner. Er läuft gleichzeitig mit den eingebauten Gesten von MLNMapView
        /// (deren Einfach-Tipp würde ihn sonst blockieren), wartet aber, bis Doppeltipp und
        /// Tippen-und-Ziehen (Zoom) sicher nicht kommen.
        func installTapRecognizer(on map: MLNMapView) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            tap.delegate = self
            for recognizer in map.gestureRecognizers ?? [] {
                if let t = recognizer as? UITapGestureRecognizer, t.numberOfTapsRequired >= 2 {
                    tap.require(toFail: t)
                } else if let l = recognizer as? UILongPressGestureRecognizer, l.numberOfTapsRequired >= 1 {
                    tap.require(toFail: l)
                }
            }
            map.addGestureRecognizer(tap)
        }

        nonisolated func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let map = gesture.view as? MLNMapView else { return }
            let point = gesture.location(in: map)
            let coordinate = map.convert(point, toCoordinateFrom: map)
            // DEVICE-VERIFY: 22 pt Fangradius fühlt sich am iPhone gut an (Finger, dünne Linien).
            let radius = 22 * map.metersPerPoint(atLatitude: coordinate.latitude)
            let geo = GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude)
            if let onTap = parent.onTap { onTap(geo); return }
            if map.zoomLevel >= PlacePins.minimumZoom,
               let place = shownPins.pick(at: point, scale: PlacePins.scale(atZoom: map.zoomLevel), toScreen: { map.convert($0.clLocation, toPointTo: map) }) {
                parent.onPlace(place)
                return
            }
            if let selection = picker.pick(at: geo, radius: radius) { parent.onSelect(selection) }
        }
    }
}

extension GeoPoint {
    var clLocation: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
