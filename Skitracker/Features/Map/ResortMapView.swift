import MapLibre
import SwiftUI

/// Was auf der Karte angetippt wurde.
enum MapSelection: Identifiable, Hashable {
    case piste(Piste)
    case lift(Lift)

    var id: String {
        switch self {
        case .piste(let p): "p" + p.id
        case .lift(let l): "l" + l.id
        }
    }
}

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

    static func == (a: MapTrack, b: MapTrack) -> Bool {
        a.revision == b.revision && a.points.count == b.points.count && a.highlight == b.highlight
            && a.heatmap == b.heatmap && a.points.first?.timestamp == b.points.first?.timestamp
    }

    /// Stücke, die als Abschnitt (Abfahrt/Lift/Rest) gezeichnet werden, und die Heatmap-Stücke.
    struct Parts {
        struct Part { var range: ClosedRange<Int>; var kind: SegmentKind; var dim: Bool }
        var segments: [Part] = []
        var heat: [SpeedHeatmap.Piece] = []
        var fastest: Int?
    }

    /// Gemeinsame Zerlegung für MapLibre und die vereinfachte Karte.
    func parts() -> Parts {
        var out = Parts()
        guard points.count >= 2 else { return out }
        let segs = segments.isEmpty
            ? [Segment(kind: .other, start: .distantPast, end: .distantPast, startIndex: 0, endIndex: points.count - 1)]
            : segments
        let heatRange = heatmap ? highlight : nil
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
    /// Markierung, z. B. die Stelle, die im Höhenprofil gewählt ist.
    var marker: GeoPoint?
    /// false = feste Vorschau (in Listen), damit Wischen die Liste scrollt.
    var interactive = true
    var onSelect: (MapSelection) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: .zero, styleURL: styleURL)
        map.delegate = context.coordinator
        map.logoView.isHidden = true
        map.compassViewPosition = .topRight
        map.showsScale = true
        map.minimumZoomLevel = 9
        map.maximumZoomLevel = 17.5
        map.setCenter(CLLocationCoordinate2D(latitude: resort.manifest.center[1], longitude: resort.manifest.center[0]),
                      zoomLevel: resort.manifest.zoom, animated: false)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        for recognizer in map.gestureRecognizers ?? [] {
            if let t = recognizer as? UITapGestureRecognizer, t.numberOfTapsRequired == 2 { tap.require(toFail: t) }
        }
        map.addGestureRecognizer(tap)
        map.accessibilityIdentifier = "map.view"
        if !interactive {
            map.isScrollEnabled = false
            map.isZoomEnabled = false
            map.isRotateEnabled = false
            map.isPitchEnabled = false
            map.compassView.isHidden = true
        }
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.updateTrack(on: map)
        context.coordinator.updateMarker()
    }

    @MainActor
    final class Coordinator: NSObject, MLNMapViewDelegate {
        var parent: ResortMapView
        private var trackSource: MLNShapeSource?
        private var pointSource: MLNShapeSource?
        private var fastestFeature: MLNPointFeature?
        private var shownMarker: GeoPoint?
        private var shownTrack: MapTrack?
        private var didFit = false

        init(_ parent: ResortMapView) { self.parent = parent }

        nonisolated func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            MainActor.assumeIsolated {
                addResortLayers(to: style)
                addTrackLayers(to: style)
                updateTrack(on: mapView)
                updateMarker()
            }
        }

        // MARK: Pisten und Lifte

        private func addResortLayers(to style: MLNStyle) {
            let resort = parent.resort
            let runFeatures: [MLNShape & MLNFeature] = resort.pistes.map { p in
                var coords = p.line.map(\.clLocation)
                let feature: MLNShape & MLNFeature = p.isArea
                    ? MLNPolygonFeature(coordinates: &coords, count: UInt(coords.count))
                    : MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))
                feature.attributes = ["id": p.id, "difficulty": p.difficulty.rawValue, "ref": p.ref ?? "",
                                      "area": p.isArea, "connection": p.isConnection]
                return feature
            }
            let liftFeatures: [MLNPolylineFeature] = resort.lifts.map { l in
                var coords = l.line.map(\.clLocation)
                let f = MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))
                f.attributes = ["id": l.id, "name": l.name ?? "", "ref": l.ref ?? "", "kind": l.kind.rawValue]
                return f
            }
            let runs = MLNShapeSource(identifier: "runs", shapes: runFeatures)
            let lifts = MLNShapeSource(identifier: "lifts", shapes: liftFeatures)
            style.addSource(runs)
            style.addSource(lifts)

            let color = NSExpression(mglJSONObject: ["match", ["get", "difficulty"],
                                                     ["novice", "easy"], "#2a6fdb",
                                                     "intermediate", "#d92a2a",
                                                     ["advanced", "expert"], "#1b1b1b",
                                                     ["freeride", "extreme"], "#e8890c",
                                                     "#7d7d7d"])

            let areas = MLNFillStyleLayer(identifier: "run-areas", source: runs)
            areas.predicate = NSPredicate(format: "area == YES")
            areas.fillColor = color
            areas.fillOpacity = NSExpression(forConstantValue: 0.12)
            style.addLayer(areas)

            // MapLibre erlaubt kein datengetriebenes line-dasharray (Absturz beim Laden des Stils),
            // daher eine Ebene je Strichmuster mit konstantem Muster.
            let runWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 1.2, 15, 3.5, 17, 6])
            let runLineKinds: [(id: String, predicate: String, dash: [Double]?)] = [
                ("runs-line", "area == NO AND NOT (difficulty IN {'freeride', 'extreme'}) AND connection == NO", nil),
                ("runs-line-connection", "area == NO AND NOT (difficulty IN {'freeride', 'extreme'}) AND connection == YES", [1, 1]),
                ("runs-line-freeride", "area == NO AND difficulty IN {'freeride', 'extreme'}", [2, 1.5]),
            ]
            for kind in runLineKinds {
                let lines = MLNLineStyleLayer(identifier: kind.id, source: runs)
                lines.predicate = NSPredicate(format: kind.predicate)
                lines.lineColor = color
                lines.lineWidth = runWidth
                if let dash = kind.dash {
                    lines.lineDashPattern = NSExpression(forConstantValue: dash)
                    lines.lineCap = NSExpression(forConstantValue: "butt")
                } else {
                    lines.lineCap = NSExpression(forConstantValue: "round")
                }
                lines.lineJoin = NSExpression(forConstantValue: "round")
                style.addLayer(lines)
            }

            let liftCasing = MLNLineStyleLayer(identifier: "lifts-casing", source: lifts)
            liftCasing.lineColor = NSExpression(forConstantValue: UIColor.white)
            liftCasing.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 3, 16, 6])
            style.addLayer(liftCasing)
            let liftLine = MLNLineStyleLayer(identifier: "lifts-line", source: lifts)
            liftLine.lineColor = NSExpression(forConstantValue: UIColor(white: 0.1, alpha: 1))
            liftLine.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 1.2, 16, 2.5])
            style.addLayer(liftLine)

            let runLabels = MLNSymbolStyleLayer(identifier: "runs-label", source: runs)
            runLabels.predicate = NSPredicate(format: "area == NO AND ref != ''")
            runLabels.minimumZoomLevel = 12.5
            runLabels.text = NSExpression(mglJSONObject: ["get", "ref"])
            runLabels.textFontNames = NSExpression(forConstantValue: ["NotoSansMedium"])
            runLabels.textFontSize = NSExpression(forConstantValue: 11)
            runLabels.symbolPlacement = NSExpression(forConstantValue: "line")
            runLabels.symbolSpacing = NSExpression(forConstantValue: 250)
            runLabels.textColor = NSExpression(forConstantValue: UIColor.white)
            runLabels.textHaloColor = color
            runLabels.textHaloWidth = NSExpression(forConstantValue: 2.5)
            style.addLayer(runLabels)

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
            let source = MLNShapeSource(identifier: "track", shape: nil)
            style.addSource(source)
            trackSource = source
            let casing = MLNLineStyleLayer(identifier: "track-casing", source: source)
            casing.predicate = NSPredicate(format: "kind == 'run' OR kind == 'heat'")
            casing.lineColor = NSExpression(forConstantValue: UIColor.white)
            casing.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 3.5, 16, 8])
            casing.lineOpacity = NSExpression(mglJSONObject: ["case", ["get", "dim"], 0.3, 1])
            style.addLayer(casing)
            let heat: [Any] = ["interpolate", ["linear"], ["get", "kmh"]] + SpeedScale.stops.flatMap { [$0.kmh as Any, $0.hex as Any] }
            let trackColor = NSExpression(mglJSONObject: ["match", ["get", "kind"], "heat", heat,
                                                          "run", "#8e2de2", "lift", "#555555", "#2f9e44"])
            let trackWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 2, 16, 5])
            let trackOpacity = NSExpression(mglJSONObject: ["case", ["get", "dim"], 0.3, 1])
            // Liftfahrten gestrichelt: eigene Ebene, da line-dasharray nicht datengetrieben sein darf.
            for (id, isLift) in [("track-line", false), ("track-line-lift", true)] {
                let line = MLNLineStyleLayer(identifier: id, source: source)
                line.predicate = NSPredicate(format: isLift ? "kind == 'lift'" : "kind != 'lift'")
                line.lineColor = trackColor
                line.lineWidth = trackWidth
                line.lineOpacity = trackOpacity
                if isLift { line.lineDashPattern = NSExpression(forConstantValue: [1, 1.5]) }
                line.lineCap = NSExpression(forConstantValue: isLift ? "butt" : "round")
                line.lineJoin = NSExpression(forConstantValue: "round")
                style.addLayer(line)
            }

            // Schnellster Punkt und Markierung aus dem Höhenprofil
            let points = MLNShapeSource(identifier: "track-points", shape: nil)
            style.addSource(points)
            pointSource = points
            let dots = MLNCircleStyleLayer(identifier: "track-points-circle", source: points)
            dots.circleRadius = NSExpression(mglJSONObject: ["match", ["get", "role"], "cursor", 7, 6])
            dots.circleColor = NSExpression(mglJSONObject: ["match", ["get", "role"], "cursor", "#1c7ed6", "#e03131"])
            dots.circleStrokeColor = NSExpression(forConstantValue: UIColor.white)
            dots.circleStrokeWidth = NSExpression(forConstantValue: 2.5)
            style.addLayer(dots)
            let labels = MLNSymbolStyleLayer(identifier: "track-points-label", source: points)
            labels.text = NSExpression(mglJSONObject: ["get", "label"])
            labels.textFontNames = NSExpression(forConstantValue: ["NotoSansMedium"])
            labels.textFontSize = NSExpression(forConstantValue: 12)
            labels.textOffset = NSExpression(forConstantValue: NSValue(cgVector: CGVector(dx: 0, dy: -1.4)))
            labels.textHaloColor = NSExpression(forConstantValue: UIColor.white)
            labels.textHaloWidth = NSExpression(forConstantValue: 2)
            labels.textAllowsOverlap = NSExpression(forConstantValue: true)
            style.addLayer(labels)
        }

        func updateMarker() {
            guard let source = pointSource, parent.marker != shownMarker || source.shape == nil else { return }
            shownMarker = parent.marker
            var features: [MLNPointFeature] = []
            if let f = fastestFeature { features.append(f) }
            if let m = parent.marker {
                let f = MLNPointFeature()
                f.coordinate = m.clLocation
                f.attributes = ["role": "cursor", "label": ""]
                features.append(f)
            }
            source.shape = features.isEmpty ? nil : MLNShapeCollectionFeature(shapes: features)
        }

        func updateTrack(on map: MLNMapView) {
            guard let source = trackSource, parent.track != shownTrack else { return }
            shownTrack = parent.track
            guard let track = parent.track, track.points.count >= 2 else {
                source.shape = nil
                fastestFeature = nil
                return
            }
            let parts = track.parts()
            source.shape = MLNShapeCollectionFeature(shapes: Self.features(for: track, parts: parts))
            fastestFeature = parts.fastest.map { i in
                let f = MLNPointFeature()
                f.coordinate = track.points[i].coordinate.clLocation
                f.attributes = ["role": "fastest", "label": Format.speed(track.points[i].speed)]
                return f
            }
            shownMarker = nil
            pointSource?.shape = nil
            updateMarker()
            if parent.fitToTrack, !didFit {
                didFit = true
                let range = track.highlight ?? 0...(track.points.count - 1)
                let coords = track.points[range].map(\.coordinate)
                let lats = coords.map(\.latitude), lons = coords.map(\.longitude)
                let bounds = MLNCoordinateBounds(sw: CLLocationCoordinate2D(latitude: lats.min()!, longitude: lons.min()!),
                                                 ne: CLLocationCoordinate2D(latitude: lats.max()!, longitude: lons.max()!))
                map.setVisibleCoordinateBounds(bounds, edgePadding: UIEdgeInsets(top: 60, left: 40, bottom: 60, right: 40),
                                               animated: false, completionHandler: nil)
            }
        }

        /// Ein Linienstück je Abschnitt (Abfahrt, Lift, Rest), damit die Farbe passt, plus die
        /// Heatmap-Stücke mit ihrer Geschwindigkeit.
        static func features(for track: MapTrack, parts: MapTrack.Parts) -> [MLNPolylineFeature] {
            func line(_ r: ClosedRange<Int>) -> MLNPolylineFeature {
                var coords = track.points[r].map(\.coordinate.clLocation)
                return MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))
            }
            let segments = parts.segments.map { p in
                let f = line(p.range)
                f.attributes = ["kind": p.kind == .run || p.kind == .lift ? p.kind.rawValue : "other", "dim": p.dim]
                return f
            }
            let heat = parts.heat.map { p in
                let f = line(p.range)
                f.attributes = ["kind": "heat", "kmh": p.speed * 3.6, "dim": false]
                return f
            }
            return segments + heat   // Heatmap zuletzt, also obenauf
        }

        // MARK: Antippen

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard let map = gesture.view as? MLNMapView else { return }
            let p = gesture.location(in: map)
            let rect = CGRect(x: p.x - 18, y: p.y - 18, width: 36, height: 36)
            let features = map.visibleFeatures(in: rect, styleLayerIdentifiers: ["lifts-line", "runs-line", "runs-line-connection", "runs-line-freeride", "run-areas"])
            let resort = parent.resort
            if let id = features.lazy.compactMap({ $0.attribute(forKey: "kind") != nil ? $0.attribute(forKey: "id") as? String : nil }).first,
               let lift = resort.lift(id: id) {
                parent.onSelect(.lift(lift))
            } else if let id = features.lazy.compactMap({ $0.attribute(forKey: "id") as? String }).first,
                      let piste = resort.piste(id: id) {
                parent.onSelect(.piste(piste))
            }
        }
    }
}

extension GeoPoint {
    var clLocation: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
