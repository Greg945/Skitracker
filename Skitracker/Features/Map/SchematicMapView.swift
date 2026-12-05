import SwiftUI

/// Vereinfachte Karte ohne Basiskarte: Pisten, Lifte und Track mit SwiftUI gezeichnet.
/// Wird nur genutzt, wenn Metal fehlt (Simulator in einer VM); auf dem iPhone zeigt
/// `ResortMapView` die volle MapLibre-Karte. Dient auch dazu, Track und Zuordnung im
/// Simulator sichtbar zu prüfen.
struct SchematicMapView: View {
    let resort: Resort
    var track: MapTrack?
    var fitToTrack = false
    var onSelect: (MapSelection) -> Void = { _ in }

    @State private var scale: Double = 1
    @State private var offset: CGSize = .zero
    @GestureState private var pinch: Double = 1
    @GestureState private var drag: CGSize = .zero

    private var projection: LocalProjection {
        LocalProjection(origin: GeoPoint(latitude: resort.manifest.center[1], longitude: resort.manifest.center[0]))
    }

    var body: some View {
        GeometryReader { geo in
            let base = baseScale(for: geo.size)
            let s = base * scale * pinch
            let o = CGSize(width: offset.width + drag.width, height: offset.height + drag.height)
            Canvas { ctx, size in
                let toScreen = screenTransform(size: size, scale: s, offset: o)
                for p in resort.pistes {
                    let path = polyline(p.line, toScreen, closed: p.isArea)
                    if p.isArea {
                        ctx.fill(path, with: .color(p.difficulty.mapColor.opacity(0.12)))
                    } else {
                        ctx.stroke(path, with: .color(p.difficulty.mapColor),
                                   style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round,
                                                      dash: p.isConnection || p.difficulty == .freeride ? [4, 3] : []))
                    }
                }
                for l in resort.lifts {
                    let path = polyline(l.line, toScreen)
                    ctx.stroke(path, with: .color(.white), lineWidth: 4)
                    ctx.stroke(path, with: .color(.black), lineWidth: 1.5)
                }
                if let track, track.points.count >= 2 {
                    for f in trackParts(track) {
                        let path = polyline(f.points, toScreen)
                        if f.kind == .run { ctx.stroke(path, with: .color(.white.opacity(f.dim ? 0.3 : 1)), lineWidth: 6) }
                        ctx.stroke(path, with: .color(f.color.opacity(f.dim ? 0.3 : 1)),
                                   style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round,
                                                      dash: f.kind == .lift ? [3, 4] : []))
                    }
                }
                // Liftnamen ab mittlerem Zoom
                if s > 0.25 {
                    for l in resort.lifts where l.ref != nil {
                        let mid = toScreen(l.line[l.line.count / 2])
                        ctx.draw(Text(l.ref!).font(.caption2.bold()).foregroundStyle(.black), at: mid)
                    }
                }
            }
            .background(Color(white: 0.96))
            .contentShape(Rectangle())
            .gesture(MagnifyGesture().updating($pinch) { v, st, _ in st = v.magnification }
                .onEnded { scale = min(max(scale * $0.magnification, 0.5), 40) })
            .simultaneousGesture(DragGesture().updating($drag) { v, st, _ in st = v.translation }
                .onEnded { offset.width += $0.translation.width; offset.height += $0.translation.height })
            .onTapGesture(count: 1, coordinateSpace: .local) { point in
                select(at: point, size: geo.size, scale: s, offset: o)
            }
            .onAppear { if fitToTrack { fit(size: geo.size) } }
            .overlay(alignment: .top) {
                Label("Vereinfachte Karte (ohne Grafikbeschleunigung)", systemImage: "info.circle")
                    .font(.caption2).padding(6)
                    .background(.regularMaterial, in: Capsule()).padding(.top, 8)
            }
        }
        .accessibilityIdentifier("map.view")
    }

    // MARK: Geometrie

    private func baseScale(for size: CGSize) -> Double {
        // Ganzes Skigebiet sichtbar: bbox-Breite in Metern auf die Ansicht
        let b = resort.manifest.bbox
        let w = projection.project(GeoPoint(latitude: b[1], longitude: b[2])).east
            - projection.project(GeoPoint(latitude: b[1], longitude: b[0])).east
        return Double(size.width) / max(w, 1)
    }

    private func screenTransform(size: CGSize, scale: Double, offset: CGSize) -> (GeoPoint) -> CGPoint {
        let proj = projection
        return { p in
            let m = proj.project(p)
            return CGPoint(x: size.width / 2 + m.east * scale + offset.width,
                           y: size.height / 2 - m.north * scale + offset.height)
        }
    }

    private func polyline(_ pts: [GeoPoint], _ t: (GeoPoint) -> CGPoint, closed: Bool = false) -> Path {
        var path = Path()
        guard let first = pts.first else { return path }
        path.move(to: t(first))
        for p in pts.dropFirst() { path.addLine(to: t(p)) }
        if closed { path.closeSubpath() }
        return path
    }

    private struct Part { var points: [GeoPoint]; var kind: SegmentKind; var dim: Bool
        var color: Color { kind == .run ? .purple : kind == .lift ? .gray : .green }
    }

    private func trackParts(_ track: MapTrack) -> [Part] {
        let segs = track.segments.isEmpty
            ? [Segment(kind: .other, start: .now, end: .now, startIndex: 0, endIndex: track.points.count - 1)]
            : track.segments
        return segs.compactMap { s in
            let hi = min(s.endIndex + 1, track.points.count - 1)
            guard hi > s.startIndex else { return nil }
            let dim = track.highlight.map { !$0.overlaps(s.startIndex...hi) } ?? false
            return Part(points: track.points[s.startIndex...hi].map(\.coordinate), kind: s.kind, dim: dim)
        }
    }

    private func fit(size: CGSize) {
        guard let track, track.points.count > 1 else { return }
        let range = track.highlight ?? 0...(track.points.count - 1)
        let ms = track.points[range].map { projection.project($0.coordinate) }
        let minE = ms.map(\.east).min()!, maxE = ms.map(\.east).max()!
        let minN = ms.map(\.north).min()!, maxN = ms.map(\.north).max()!
        let base = baseScale(for: size)
        let target = min(Double(size.width) * 0.85 / max(maxE - minE, 50), Double(size.height) * 0.75 / max(maxN - minN, 50))
        scale = target / base
        offset = CGSize(width: -(minE + maxE) / 2 * target, height: (minN + maxN) / 2 * target)
    }

    private func select(at point: CGPoint, size: CGSize, scale s: Double, offset o: CGSize) {
        let east = (Double(point.x) - size.width / 2 - o.width) / s
        let north = -(Double(point.y) - size.height / 2 - o.height) / s
        let geo = projection.unproject(east: east, north: north)
        let radius = 25 / s   // 25 pt
        let liftIndex = SpatialIndex(lines: resort.lifts.map(\.line), cellSize: 100)
        if let hit = liftIndex.query(geo, radius: radius).min(by: { $0.distance < $1.distance }) {
            onSelect(.lift(resort.lifts[hit.line])); return
        }
        let pistes = resort.pistes.filter { !$0.isArea }
        let pisteIndex = SpatialIndex(lines: pistes.map(\.line), cellSize: 100)
        if let hit = pisteIndex.query(geo, radius: radius).min(by: { $0.distance < $1.distance }) {
            onSelect(.piste(pistes[hit.line]))
        }
    }
}

extension PisteDifficulty {
    var mapColor: Color {
        switch self {
        case .novice, .easy: Color(red: 0.16, green: 0.44, blue: 0.86)
        case .intermediate: Color(red: 0.85, green: 0.16, blue: 0.16)
        case .advanced, .expert: Color(white: 0.1)
        case .freeride, .extreme: .orange
        case .unknown: .gray
        }
    }
}
