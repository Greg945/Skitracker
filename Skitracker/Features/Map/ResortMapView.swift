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

    static func == (a: MapTrack, b: MapTrack) -> Bool {
        a.revision == b.revision && a.points.count == b.points.count && a.highlight == b.highlight
            && a.points.first?.timestamp == b.points.first?.timestamp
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
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.updateTrack(on: map)
    }

    @MainActor
    final class Coordinator: NSObject, MLNMapViewDelegate {
        var parent: ResortMapView
        private var trackSource: MLNShapeSource?
        private var shownTrack: MapTrack?
        private var didFit = false

        init(_ parent: ResortMapView) { self.parent = parent }

        nonisolated func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            MainActor.assumeIsolated {
                addResortLayers(to: style)
                addTrackLayers(to: style)
                updateTrack(on: mapView)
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

            let lines = MLNLineStyleLayer(identifier: "runs-line", source: runs)
            lines.predicate = NSPredicate(format: "area == NO")
            lines.lineColor = color
            lines.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 1.2, 15, 3.5, 17, 6])
            lines.lineDashPattern = NSExpression(mglJSONObject: ["case",
                                                                 ["in", ["get", "difficulty"], ["literal", ["freeride", "extreme"]]],
                                                                 ["literal", [2, 1.5]],
                                                                 ["get", "connection"], ["literal", [1, 1]],
                                                                 ["literal", [1, 0]]])
            lines.lineCap = NSExpression(forConstantValue: "round")
            lines.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(lines)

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
            casing.predicate = NSPredicate(format: "kind == 'run'")
            casing.lineColor = NSExpression(forConstantValue: UIColor.white)
            casing.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 3.5, 16, 8])
            casing.lineOpacity = NSExpression(mglJSONObject: ["case", ["get", "dim"], 0.3, 1])
            style.addLayer(casing)
            let line = MLNLineStyleLayer(identifier: "track-line", source: source)
            line.lineColor = NSExpression(mglJSONObject: ["match", ["get", "kind"], "run", "#8e2de2", "lift", "#555555", "#2f9e44"])
            line.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 2, 16, 5])
            line.lineOpacity = NSExpression(mglJSONObject: ["case", ["get", "dim"], 0.3, 1])
            line.lineDashPattern = NSExpression(mglJSONObject: ["match", ["get", "kind"], "lift", ["literal", [1, 1.5]], ["literal", [1, 0]]])
            line.lineCap = NSExpression(forConstantValue: "round")
            line.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(line)
        }

        func updateTrack(on map: MLNMapView) {
            guard let source = trackSource, parent.track != shownTrack else { return }
            shownTrack = parent.track
            guard let track = parent.track, track.points.count >= 2 else {
                source.shape = nil
                return
            }
            source.shape = MLNShapeCollectionFeature(shapes: Self.features(for: track))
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

        /// Ein Linienstück je Abschnitt (Abfahrt, Lift, Rest), damit die Farbe passt.
        static func features(for track: MapTrack) -> [MLNPolylineFeature] {
            let segments = track.segments.isEmpty
                ? [Segment(kind: .other, start: .distantPast, end: .distantPast, startIndex: 0, endIndex: track.points.count - 1)]
                : track.segments
            return segments.compactMap { s in
                let lo = s.startIndex, hi = min(s.endIndex + 1, track.points.count - 1)   // lückenlos anschließen
                guard hi > lo else { return nil }
                var coords = track.points[lo...hi].map(\.coordinate.clLocation)
                let f = MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))
                let dim = track.highlight.map { !$0.overlaps(lo...hi) } ?? false
                f.attributes = ["kind": s.kind == .run || s.kind == .lift ? s.kind.rawValue : "other", "dim": dim]
                return f
            }
        }

        // MARK: Antippen

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard let map = gesture.view as? MLNMapView else { return }
            let p = gesture.location(in: map)
            let rect = CGRect(x: p.x - 18, y: p.y - 18, width: 36, height: 36)
            let features = map.visibleFeatures(in: rect, styleLayerIdentifiers: ["lifts-line", "runs-line", "run-areas"])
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
