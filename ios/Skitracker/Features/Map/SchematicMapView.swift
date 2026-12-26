import SwiftUI

/// Vereinfachte Karte ohne Basiskarte: Pisten, Lifte und Track mit SwiftUI gezeichnet.
/// Wird nur genutzt, wenn Metal fehlt (Simulator in einer VM); auf dem iPhone zeigt
/// `ResortMapView` die volle MapLibre-Karte. Dient auch dazu, Track und Zuordnung im
/// Simulator sichtbar zu prüfen.
struct SchematicMapView: View {
    let resort: Resort
    var track: MapTrack?
    var fitToTrack = false
    var marker: GeoPoint?
    var markerLabel: String?
    /// In einer Liste: nur Zoomen mit zwei Fingern (SwiftUI kennt kein Zwei-Finger-Ziehen),
    /// ein Finger scrollt die Liste. Sonst verschieben und zoomen.
    var embedded = false
    var overlays: MapOverlays = .none
    var onTap: ((GeoPoint) -> Void)?
    var onPlace: (ResortPlace) -> Void = { _ in }
    var onSelect: (MapSelection) -> Void = { _ in }

    @State private var scale: Double = 1
    @State private var offset: CGSize = .zero
    @GestureState private var pinch: Double = 1
    @GestureState private var drag: CGSize = .zero
    @State private var didFit = false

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
                for line in overlays.sun?.lit ?? [] {
                    ctx.stroke(polyline(line, toScreen), with: .color(Theme.sunMark),
                               style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                }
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
                for line in overlays.faded {
                    ctx.stroke(polyline(line, toScreen), with: .color(.white.opacity(0.78)),
                               style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }
                if let highlight = overlays.highlight {
                    for (color, width) in [(Theme.ink, 11.0), (.white, 8.5), (highlight.color, 5)] {
                        for line in highlight.lines {
                            ctx.stroke(polyline(line, toScreen), with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                        }
                    }
                }
                if let track, track.points.count >= 2 {
                    let parts = track.parts()
                    for f in parts.segments {
                        let path = polyline(track.points[f.range].map(\.coordinate), toScreen)
                        if f.kind == .run { ctx.stroke(path, with: .color(.white.opacity(f.dim ? 0.3 : 1)), lineWidth: 6) }
                        ctx.stroke(path, with: .color(Self.color(f.kind).opacity(f.dim ? 0.3 : 1)),
                                   style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round,
                                                      dash: f.kind == .lift ? [3, 4] : []))
                    }
                    if !parts.heat.isEmpty, let first = parts.heat.first, let last = parts.heat.last {
                        let all = polyline(track.points[first.range.lowerBound...last.range.upperBound].map(\.coordinate), toScreen)
                        ctx.stroke(all, with: .color(.white), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                        for piece in parts.heat {
                            ctx.stroke(polyline(track.points[piece.range].map(\.coordinate), toScreen),
                                       with: .color(Color(speed: piece.speed)),
                                       style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                        }
                    }
                    if let i = parts.fastest {
                        let c = toScreen(track.points[i].coordinate)
                        dot(ctx, c, .red)
                        ctx.draw(Text(track.label(at: i)).font(.caption.bold()).foregroundStyle(.black),
                                 at: CGPoint(x: c.x, y: c.y - 16))
                    }
                    for jump in parts.jumps {
                        let c = toScreen(jump.coordinate)
                        dot(ctx, c, Theme.marker)
                        ctx.draw(Text(Format.jump(jump.airtime)).font(.caption.bold()).foregroundStyle(.black),
                                 at: CGPoint(x: c.x, y: c.y - 16))
                    }
                }
                if overlays.route.count >= 2 {
                    let path = polyline(overlays.route, toScreen)
                    ctx.stroke(path, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                    ctx.stroke(path, with: .color(Theme.marker), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }
                for pin in PlacePins(overlays.places).pins {
                    let c = PlacePins.center(pin, at: toScreen(pin.place.point), scale: Self.pinScale), d = PlacePins.diameter * Self.pinScale
                    let r = CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)
                    if pin.place.id == overlays.highlight?.id { ctx.fill(Path(ellipseIn: r.insetBy(dx: -4, dy: -4)), with: .color(Theme.ink)) }
                    ctx.fill(Path(ellipseIn: r.insetBy(dx: -1.5, dy: -1.5)), with: .color(.white))
                    ctx.fill(Path(ellipseIn: r), with: .color(pin.place.kind.color))
                    ctx.draw(Text(Image(systemName: pin.place.systemImage)).font(.system(size: d * 0.5, weight: .bold)).foregroundStyle(.white), at: c)
                }
                for f in overlays.friends {
                    let c = toScreen(f.point)
                    let r = CGRect(x: c.x - 13, y: c.y - 13, width: 26, height: 26)
                    ctx.fill(Path(ellipseIn: r), with: .color(Color(hexString: f.color)))
                    ctx.stroke(Path(ellipseIn: r), with: .color(.white), lineWidth: 2.5)
                    ctx.draw(Text(f.initial).font(.caption.weight(.heavy)).foregroundStyle(.white), at: c)
                    ctx.draw(Text(f.name).font(.caption2.weight(.bold)).foregroundStyle(Theme.ink), at: CGPoint(x: c.x, y: c.y + 22))
                }
                if let marker {
                    let c = toScreen(marker)
                    dot(ctx, c, .blue)
                    if let markerLabel {
                        ctx.draw(Text(markerLabel).font(.caption.bold()).foregroundStyle(.black), at: CGPoint(x: c.x, y: c.y - 16))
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
                .onEnded { offset.width += $0.translation.width; offset.height += $0.translation.height },
                                 isEnabled: !embedded)
            .onTapGesture(count: 1, coordinateSpace: .local) { point in
                select(at: point, size: geo.size, scale: s, offset: o)
            }
            // In Listen ist die Größe beim ersten Erscheinen oft noch 0, daher erst bei echter Größe einpassen.
            .task(id: geo.size) {
                guard fitToTrack, !didFit, geo.size.width > 10, geo.size.height > 10, track != nil else { return }
                didFit = true
                fit(size: geo.size)
            }
            .overlay(alignment: .top) {
                Label("Vereinfachte Karte (ohne Grafikbeschleunigung)", systemImage: "info.circle")
                    .font(.caption2).padding(6)
                    .background(.regularMaterial, in: Capsule()).padding(.top, 8)
            }
        }
        .accessibilityIdentifier("map.view")
    }

    // MARK: Geometrie

    /// Schildchen der Hütten und WCs, hier immer gleich groß.
    private static let pinScale = 0.75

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

    private static func color(_ kind: SegmentKind) -> Color { kind == .run ? Theme.run : kind == .lift ? Theme.lift : Theme.walk }

    private func dot(_ ctx: GraphicsContext, _ c: CGPoint, _ color: Color) {
        let r = CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)
        ctx.fill(Path(ellipseIn: r), with: .color(.white))
        ctx.fill(Path(ellipseIn: r.insetBy(dx: 2.5, dy: 2.5)), with: .color(color))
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
        if let onTap { onTap(geo); return }
        if let place = PlacePins(overlays.places).pick(at: point, scale: Self.pinScale, toScreen: screenTransform(size: size, scale: s, offset: o)) {
            onPlace(place)
            return
        }
        if let selection = ElementPicker(resort: resort).pick(at: geo, radius: 25 / s) {   // 25 pt
            onSelect(selection)
        }
    }
}

extension PisteDifficulty {
    var mapColor: Color {
        switch self {
        case .novice, .easy: Theme.pisteBlue
        case .intermediate: Theme.pisteRed
        case .advanced, .expert: Theme.pisteBlack
        case .freeride, .extreme: Theme.pisteOrange
        case .unknown: Theme.pisteGrey
        }
    }
}
