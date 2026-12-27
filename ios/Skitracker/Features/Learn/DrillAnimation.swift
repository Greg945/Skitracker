import SwiftUI

/// Stelle in der Animation in Sekunden. Nur wer `time` liest, zeichnet sich in jedem Bild neu.
@Observable
final class DrillClock {
    var time = 0.0
}

extension RiderState.Edge {
    var color: Color {
        switch self {
        case .heel: Theme.violet
        case .toe: Theme.cobalt
        case .flat: Theme.quiet
        }
    }
}

/// Maße und Farben der Zeichnungen.
enum DrillStyle {
    /// Ab so vielen Grad je Sekunde erscheint der Pfeil an Zehen oder Fersen.
    static let arrowFrom = 14.0
    /// Ab dieser Neigung in Grad zeigt ein Pfeil, wo das Tal ist.
    static let slopeFrom = 3.0
    /// Nose und belasteter Schuh: kräftiges Grün, auf weißem Board und Schnee sofort zu sehen und keine Kantenfarbe.
    static let noseGreen = Color(hex: 0x14A06B)
    /// Ab hier steht das Gewicht deutlich auf einem Fuß.
    static let loaded = 0.35
}

private extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, k: CGFloat) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
    var length: CGFloat { hypot(x, y) }
    var unit: CGPoint { self * (1 / max(length, 1)) }
}

/// Parallelprojektion der Hang-Koordinaten; oben auf dem Bildschirm ist immer wirklich oben.
private struct Camera {
    var view: Viewpoint
    var slope: Double
    /// Bei Goofy ist die Welt gespiegelt, also auch die Kamera, damit man denselben Hang sieht.
    var mirrored: Bool
    var target = Vec3(0, 0, 0)
    var scale: CGFloat = 1
    var origin = CGPoint.zero
    private let cs, ss, ca, sa, ce, se: Double

    init(_ view: Viewpoint, slope: Double, mirrored: Bool, target: Vec3 = Vec3(0, 0, 0), scale: CGFloat = 1, origin: CGPoint = .zero) {
        self.view = view
        self.slope = slope
        self.mirrored = mirrored
        self.target = target
        self.scale = scale
        self.origin = origin
        cs = cos(slope.radians); ss = sin(slope.radians)
        ca = cos(view.azimuth.radians); sa = sin(view.azimuth.radians)
        ce = cos(view.elevation.radians); se = sin(view.elevation.radians)
    }

    func point(_ p: Vec3) -> CGPoint {
        let d = p - target
        let h = d.y * cs + d.z * ss, up = d.z * cs - d.y * ss
        let right = d.x * ca - h * sa, away = d.x * sa + h * ca
        let x = right * scale
        return CGPoint(x: origin.x + (mirrored ? -x : x), y: origin.y - (up * ce - away * se) * scale)
    }

    /// Größer = näher an der Kamera.
    func depth(_ p: Vec3) -> Double {
        let h = p.y * cs + p.z * ss
        return (p.x * sa + h * ca) * ce + (p.z * cs - p.y * ss) * se
    }
}

/// Was sich je Übung und Ansicht nicht ändert, einmal gerechnet statt in jedem Bild.
final class DrillStage {
    let motion: RiderMotion
    let view: Viewpoint
    let goofy: Bool
    fileprivate let trail: Trail
    /// Auf welcher Bildschirmseite Nose und Zehen in der Szene gerade liegen (-1 links, 1 rechts), damit die kleinen Zeichnungen
    /// darunter gleich herum stehen. Gewechselt wird erst, wenn die andere Seite deutlich zu sehen ist.
    private let noses: [Double]
    private let toes: [Double]

    private static let step = 0.05
    private static let clear = 0.15

    init(motion: RiderMotion, view: Viewpoint, goofy: Bool) {
        self.motion = motion
        self.view = view
        self.goofy = goofy
        trail = Trail(motion)
        let camera = Camera(view, slope: motion.slope, mirrored: goofy)
        // Zeigt etwas die ganze Zeit genau zum oder vom Betrachter weg, gilt die Seite aus der schrägen Ansicht.
        let angled = Camera(.angled, slope: motion.slope, mirrored: goofy)
        let along = (0...Int(motion.duration / Self.step)).map { RiderPose(motion.state(Double($0) * Self.step)).along }
        noses = Self.settle(along.map { camera.point($0).x }, fallback: angled.point(along[0]).x)
        // Nur in der Ebene: Der Kantwinkel soll die Seite nicht ändern.
        let flat = along.map { Vec3(-$0.y, $0.x, 0) }
        toes = Self.settle(flat.map { camera.point($0).x }, fallback: angled.point(flat[0]).x)
    }

    func nose(_ time: Double) -> Double { noses[index(time)] }
    func toes(_ time: Double) -> Double { toes[index(time)] }

    private func index(_ time: Double) -> Int { min(max(Int(time / Self.step), 0), noses.count - 1) }

    private static func settle(_ across: [CGFloat], fallback: CGFloat) -> [Double] {
        var side: Double = (across.first { abs($0) > clear } ?? fallback) < 0 ? -1 : 1
        return across.map { if abs($0) > clear { side = $0 < 0 ? -1 : 1 }; return side }
    }
}

/// Enden der belasteten Kante über die ganze Übung.
private struct Trail {
    private let motion: RiderMotion
    private let points: [(Vec3, Vec3)?]
    private static let step = 0.05

    init(_ motion: RiderMotion) {
        self.motion = motion
        points = (0...Int(motion.duration / Self.step)).map { Self.ends(motion, Double($0) * Self.step) }
    }

    /// Die letzten sechs Sekunden bis `time`.
    func until(_ time: Double) -> [(Vec3, Vec3)?] {
        let last = min(Int(time / Self.step), points.count - 1)
        return points[max(0, last - Int(6 / Self.step))...last] + [Self.ends(motion, time)]
    }

    /// nil, solange das Board in der Luft ist.
    private static func ends(_ motion: RiderMotion, _ at: Double) -> (Vec3, Vec3)? {
        let s = motion.state(at)
        if s.support == .air { return nil }
        let p = RiderPose(s)
        // Beim Kantenwechsel wandert die Spur stufenlos über die Boardbreite.
        let side = (s.edge / 14).clamped(-1, 1) * RiderPose.boardWidth / 2
        return (p.onBoard(0.55, side).with(z: 0), p.onBoard(-0.55, side).with(z: 0))
    }
}

// MARK: - Szene

/// Zeichnet die Übung: Schnee, Spur, Board mit belasteter Kante, Fahrer.
struct DrillScene: View {
    let stage: DrillStage
    let clock: DrillClock

    var body: some View {
        let time = clock.time
        Canvas { ctx, size in
            DrillPainter(ctx: ctx, size: size, stage: stage, time: time).draw()
        }
        .accessibilityHidden(true)
    }
}

private struct DrillPainter {
    let ctx: GraphicsContext
    let size: CGSize
    let motion: RiderMotion
    let trail: Trail
    let goofy: Bool
    let time: Double
    let s: RiderState
    let p: RiderPose
    let camera: Camera
    let scale: CGFloat

    init(ctx: GraphicsContext, size: CGSize, stage: DrillStage, time: Double) {
        self.ctx = ctx
        self.size = size
        self.time = time
        motion = stage.motion
        trail = stage.trail
        goofy = stage.goofy
        s = motion.state(time)
        p = RiderPose(s)
        scale = min(size.width / motion.viewWidth, size.height / 2.35)
        // Am Boden liegt der Körper neben dem Board: Das Bild rückt mit, damit Kopf und Hände Platz haben.
        let aside = (p.hips - s.position).with(z: 0) * max(s.sit, s.kneel)
        let focus = s.position + aside + Vec3(0, 0, stage.view == .top ? 0.3 : 0.72)
        camera = Camera(stage.view, slope: motion.slope, mirrored: goofy, target: focus, scale: scale, origin: CGPoint(x: size.width / 2, y: size.height / 2))
    }

    func draw() {
        snow()
        track()
        if motion.slope >= DrillStyle.slopeFrom { downhill() }
        gaze()
        rider()
        edgeHint()
    }

    private func line(_ a: CGPoint, _ b: CGPoint, _ color: Color, _ width: CGFloat, cap: CGLineCap = .round, dash: [CGFloat] = []) {
        ctx.stroke(Path { $0.move(to: a); $0.addLine(to: b) }, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: cap, dash: dash))
    }

    private func snow() {
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: [Theme.haze, Theme.snow]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        let around = s.position, first = Int((around.y - 9).rounded(.down)), left = around.x.rounded(.down)
        var grooves = Path(), crumbs = Path()
        // Rillen quer zum Hang wie von der Pistenraupe: Sie machen die Bewegung und die Neigung sichtbar.
        for row in first...first + 18 {
            let y = Double(row)
            grooves.move(to: camera.point(Vec3(around.x - 9, y, 0)))
            grooves.addLine(to: camera.point(Vec3(around.x + 9, y, 0)))
            // Kleine Schneebrocken an festen Stellen, damit man auch seitliche Bewegung sieht.
            for k in -8...8 {
                let gx = left + Double(k)
                let hash = sin(gx * 12.9898 + y * 78.233) * 43758.5453
                let r = hash - hash.rounded(.down)
                if r > 0.45 { continue }
                let c = camera.point(Vec3(gx + r * 1.7, y + 0.5 - r, 0)), radius = 1.5 + 3 * r
                crumbs.addEllipse(in: CGRect(x: c.x - radius, y: c.y - radius, width: 2 * radius, height: 2 * radius))
            }
        }
        ctx.stroke(grooves, with: .color(Theme.snowShade), lineWidth: 1.5)
        ctx.fill(crumbs, with: .color(Theme.snowShade))
    }

    /// Fläche, die die belastete Kante im Schnee zurücklässt: schmal beim Fahren, breit beim Rutschen, keine im Sprung.
    private func track() {
        var from: (Vec3, Vec3)?, last = (CGPoint.zero, CGPoint.zero)
        var strip = Path()
        for to in trail.until(time) {
            guard let to else { from = nil; continue }
            guard let start = from else { from = to; last = (camera.point(to.0), camera.point(to.1)); continue }
            // Wer steht, zeichnet nichts.
            if (to.0 - start.0).length + (to.1 - start.1).length < 0.002 { continue }
            let now = (camera.point(to.0), camera.point(to.1))
            strip.addLines([last.0, now.0, now.1, last.1])
            strip.closeSubpath()
            last = now
            from = to
        }
        ctx.fill(strip, with: .color(Theme.snowShade))
        ctx.stroke(strip, with: .color(Theme.snowShade), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
    }

    /// Pfeil den Hang hinunter. Liegt über der Spur, damit sie ihn nicht verdeckt.
    private func downhill() {
        let around = s.position
        let shaft = (camera.point(Vec3(around.x, around.y + 1, 0)) - camera.point(around)).unit * 34
        let valley = ctx.resolve(Text("Tal").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.textTertiary))
        let label = valley.measure(in: size), gap: CGFloat = 14
        // Oben in der Ecke, aus der niemand kommt: Dort steht es keinem Schild und keinem Blick im Weg.
        let left = goofy ? gap : size.width - 2 * gap - label.width - abs(shaft.x)
        let from = CGPoint(x: left + max(0, -shaft.x), y: 12), tip = from + shaft
        ctx.arrow(from: from, tip: tip, color: Theme.quiet, width: 2.5)
        ctx.draw(valley, at: CGPoint(x: max(from.x, tip.x) + gap, y: (from.y + tip.y) / 2), anchor: .leading)
    }

    /// Gestrichelte Linie von der Brille dorthin, wo der Fahrer hinschaut.
    private func gaze() {
        if s.recline > 0.3 || s.kneel > 0.3 { return }
        let from = p.head + p.look * 0.25
        line(camera.point(from), camera.point(from + p.look * 0.75), Theme.accentText, 2, dash: [1, 6])
    }

    /// Schild und Pfeil an Zehen oder Fersen, solange sie sich heben oder senken.
    private func edgeHint() {
        let change = motion.edgeChange(time)
        if s.engaged == .flat || s.sit > 0 || s.kneel > 0 || s.tuck > 0 || abs(change) < DrillStyle.arrowFrom { return }
        // Angehoben ist die freie Seite: auf der Fersenkante die Zehen, auf der Zehenkante die Fersen.
        let heel = s.engaged == .heel
        let free = p.center + p.toe * (heel ? 0.46 : -0.46)
        let lifts = heel ? change < 0 : change > 0
        let low = camera.point(free.with(z: 0.02)), high = camera.point(free.with(z: 0.38))
        // Vom Board weg, damit das Schild weder Nose noch Kante verdeckt. Hinter dem Fahrer hätte es keinen Platz.
        let unit = (low - camera.point(p.center)).unit
        if unit.y < -0.3 { return }
        let text = heel ? (lifts ? "Zehen hoch" : "Zehen tief") : (lifts ? "Fersen hoch" : "Fersen tief")
        let label = ctx.resolve(Text(text).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.surface))
        let measured = label.measure(in: size), pad: CGFloat = 8
        let pill = CGSize(width: measured.width + 2 * pad, height: measured.height + pad)
        // Von oben gesehen wäre ein Pfeil nach oben nur ein Punkt: Dort sagt es das Schild allein, neben dem Board.
        let drawn = (high - low).length >= 14
        if drawn { ctx.arrow(from: lifts ? low : high, tip: lifts ? high : low, color: Theme.danger, width: 4, halo: true) }
        let gap: CGFloat = drawn ? 14 : 6
        let middle = low + unit * (gap + abs(unit.x) * pill.width / 2 + abs(unit.y) * pill.height / 2)
        let at = CGPoint(x: min(max(middle.x - pill.width / 2, pad), max(pad, size.width - pill.width - pad)),
                         y: min(max(middle.y - pill.height / 2, pad), max(pad, size.height - pill.height - pad)))
        ctx.fill(Path(roundedRect: CGRect(origin: at, size: pill), cornerRadius: pill.height / 2), with: .color(Theme.danger))
        ctx.draw(label, at: CGPoint(x: at.x + pill.width / 2, y: at.y + pill.height / 2))
    }

    // MARK: Fahrer

    private static let outline: CGFloat = 1.6

    private func limb(_ width: Double, _ color: Color, _ points: Vec3...) {
        let path = Path { $0.addLines(points.map(camera.point)) }
        ctx.stroke(path, with: .color(Theme.ink), style: StrokeStyle(lineWidth: width * scale + 2 * Self.outline, lineCap: .round, lineJoin: .round))
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width * scale, lineCap: .round, lineJoin: .round))
    }

    /// Schatten von Board und Körper: Er zeigt, was den Schnee berührt.
    private func shadow() {
        var path = Path()
        let aside = Vec3(-p.along.y, p.along.x, 0)
        // Oval um `a`, bis `b` in die Länge gezogen: ein einziger Umriss je Körperteil.
        func shade(_ a: Vec3, _ b: Vec3, _ along: Double, _ across: Double) {
            let d = (b - a).with(z: 0)
            path.addLines((0..<24).map { i in
                let angle = Double(i) / 24 * 2 * .pi, u = cos(angle), v = sin(angle)
                // Welche Punkte zum fernen Ende gehören, entscheidet die Außenrichtung des Ovals.
                let far = d.dot(p.along) * u / along + d.dot(aside) * v / across > 0
                return camera.point(((far ? b : a) + p.along * (u * along) + aside * (v * across)).with(z: 0))
            })
            path.closeSubpath()
        }
        shade(p.center, p.center, 0.85, 0.3)
        shade(p.hips, p.chest, 0.26, 0.20)
        shade(p.head, p.head, 0.17, 0.17)
        for (a, b) in [(p.frontHip, p.frontKnee), (p.frontKnee, p.frontAnkle), (p.backHip, p.backKnee), (p.backKnee, p.backAnkle),
                       (p.frontShoulder, p.frontElbow), (p.frontElbow, p.frontHand), (p.backShoulder, p.backElbow), (p.backElbow, p.backHand)] {
            shade(a, b, 0.08, 0.08)
        }
        if s.freeFoot != nil { shade(p.backAnkle, p.backAnkle, 0.16, 0.09) }
        ctx.fill(path, with: .color(Theme.ink.opacity(0.12)))
    }

    private func board() {
        let half = RiderPose.boardWidth / 2, straight = RiderPose.boardLength / 2 - half
        func outline(from: Double) -> Path {
            Path { path in
                // Runde Enden mit leicht hochgezogener Nose und Tail
                path.addLines((0...36).compactMap { i in
                    let a = Double(i) / 36 * 2 * .pi
                    let along = (cos(a) >= 0 ? straight : -straight) + cos(a) * half
                    if along < from { return nil }
                    return camera.point(p.onBoard(along, sin(a) * half) + p.boardUp * (max(0, abs(along) - 0.58) * 0.3))
                })
                path.closeSubpath()
            }
        }
        let whole = outline(from: -1)
        ctx.stroke(whole, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 0.03 * scale + 2 * Self.outline, lineJoin: .round))
        ctx.fill(whole, with: .color(Theme.surface))
        ctx.fill(outline(from: straight - 0.05), with: .color(DrillStyle.noseGreen))
        if s.engaged != .flat {
            let side = s.engaged == .toe ? half : -half
            line(camera.point(p.onBoard(straight, side)), camera.point(p.onBoard(-straight, side)), s.engaged.color, 4.5)
        }
    }

    private func leg(front: Bool, _ ankle: Vec3, _ knee: Vec3, _ hip: Vec3, _ color: Color) {
        // Der freie Fuß zeigt beim Abstoßen nach vorne und steht auf dem Board quer.
        let push = front ? 0 : ((s.freeFoot?.y ?? 0) / 0.40).clamped(0, 1)
        let foot = p.toe.mix(p.along, push).normalized
        // Der Schuh, auf dem das Gewicht steht, leuchtet.
        let boot = (front ? s.weight > DrillStyle.loaded : s.weight < -DrillStyle.loaded) ? DrillStyle.noseGreen : Theme.ink
        let sole = ankle - p.boardUp * 0.03
        limb(0.11, boot, sole - foot * 0.07, sole + foot * 0.14)
        limb(0.13, color, ankle + (knee - ankle) * 0.25, knee, hip)
        limb(0.12, boot, ankle, ankle + (knee - ankle) * 0.35)
    }

    private func arm(_ shoulder: Vec3, _ elbow: Vec3, _ hand: Vec3) {
        limb(0.10, Theme.violet, shoulder, elbow, hand)
        limb(0.09, Theme.ink, hand, hand + (hand - elbow) * 0.15)
    }

    /// Helm mit Brille auf der Seite, zu der der Fahrer schaut.
    private func head() {
        let c = camera.point(p.head), radius = 0.135 * scale, goggles = 0.075 * scale
        let visor = p.head + p.look * 0.115
        let behind = camera.depth(visor) < camera.depth(p.head) - 0.02
        func drawVisor() {
            let side = Vec3(-p.look.y, p.look.x, 0) * 0.075
            let a = camera.point(visor - side), b = camera.point(visor + side)
            line(a, b, Theme.ink, goggles + 2 * Self.outline)
            line(a, b, Theme.cobaltSoft, goggles)
        }
        if behind { drawVisor() }
        ctx.dot(c, radius + Self.outline, Theme.ink)
        ctx.dot(c, radius, Theme.marker)
        if !behind { drawVisor() }
    }

    private func rider() {
        shadow()
        board()
        // Von hinten nach vorne
        let parts: [(depth: Double, draw: () -> Void)] = [
            (camera.depth(p.frontKnee), { leg(front: true, p.frontAnkle, p.frontKnee, p.frontHip, Theme.rockLight) }),
            (camera.depth(p.backKnee), { leg(front: false, p.backAnkle, p.backKnee, p.backHip, Theme.rockDark) }),
            (camera.depth(p.hips.mix(p.chest, 0.5)), { limb(0.29, Theme.violet, p.hips + (p.chest - p.hips) * 0.15, p.chest) }),
            (camera.depth(p.frontElbow), { arm(p.frontShoulder, p.frontElbow, p.frontHand) }),
            (camera.depth(p.backElbow), { arm(p.backShoulder, p.backElbow, p.backHand) }),
            (camera.depth(p.head), { head() }),
        ]
        for part in parts.sorted(by: { $0.depth < $1.depth }) { part.draw() }
    }
}

private extension GraphicsContext {
    /// Pfeil mit offener Spitze in Bildschirm-Koordinaten.
    func arrow(from: CGPoint, tip: CGPoint, color: Color, width: CGFloat, halo: Bool = false) {
        let unit = (tip - from).unit, across = CGPoint(x: -unit.y, y: unit.x), wing = width * 3
        let path = Path { path in
            path.move(to: from)
            path.addLine(to: tip)
            for k in [-1.0, 1.0] {
                path.move(to: tip - unit * wing + across * (wing * 0.8 * k))
                path.addLine(to: tip)
            }
        }
        if halo { stroke(path, with: .color(Theme.surface), style: StrokeStyle(lineWidth: width * 2.2, lineCap: .round, lineJoin: .round)) }
        stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    func dot(_ c: CGPoint, _ radius: CGFloat, _ color: Color) {
        fill(Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: 2 * radius, height: 2 * radius)), with: .color(color))
    }

    func bar(_ a: CGPoint, _ b: CGPoint, _ width: CGFloat, _ color: Color) {
        stroke(Path { $0.move(to: a); $0.addLine(to: b) }, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    /// Kleine Schrift unten in einer Ecke.
    func corner(_ text: String, x: CGFloat, y: CGFloat, trailing: Bool) {
        draw(Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.textSecondary), at: CGPoint(x: x, y: y), anchor: trailing ? .bottomTrailing : .bottomLeading)
    }
}

// MARK: - Zeichnungen darunter

/// Nahaufnahme von der Schmalseite des Boards: wie stark es gekippt ist und welche Kante im Schnee steckt. Die Zehen
/// zeigen zur selben Seite wie in der Szene; der Hang fällt zu der Seite ab, auf der gerade das Tal liegt.
struct EdgeDiagram: View {
    let stage: DrillStage
    let clock: DrillClock

    var body: some View {
        let side = stage.toes(clock.time)
        Drawing(motion: stage.motion, time: clock.time, side: side).animation(.easeInOut(duration: 0.25), value: side)
    }

    /// `side` gleitet beim Seitenwechsel, damit sich die Zeichnung umdreht statt zu springen.
    private struct Drawing: View, Animatable {
        let motion: RiderMotion
        let time: Double
        var side: Double
        var animatableData: Double { get { side } set { side = newValue } }

        var body: some View {
            Canvas { ctx, size in
                let s = motion.state(time), board = size.height * 0.85, thick: CGFloat = 5
                let base = CGPoint(x: size.width / 2, y: size.height * 0.72)
                // Etwas übertrieben, sonst sieht man kleine Winkel nicht.
                let tilt = (s.edge * 1.2).clamped(-60, 60)
                var hill = ctx
                hill.translateBy(x: base.x, y: base.y)
                hill.scaleBy(x: side, y: 1)
                hill.rotate(by: .degrees(motion.slope * sin(s.yaw.radians)))
                hill.fill(Path(CGRect(x: -size.width * 1.5, y: 0, width: size.width * 3, height: size.height * 2)), with: .color(Theme.snowShade))
                let contact = tilt > 0 ? board / 2 : -board / 2
                var boot = hill
                if s.engaged != .flat {
                    boot.translateBy(x: contact, y: 0)
                    boot.rotate(by: .degrees(tilt))
                    boot.translateBy(x: -contact, y: 0)
                } else {
                    boot.rotate(by: .degrees(tilt))
                }
                let y = -thick / 2 - min(s.lift * 70, 22)
                // Boot: Sohle und nach vorne geneigter Schaft
                boot.bar(CGPoint(x: -board * 0.27, y: y - thick * 1.7), CGPoint(x: board * 0.3, y: y - thick * 1.7), thick * 1.9, Theme.ink)
                boot.bar(CGPoint(x: -board * 0.2, y: y - thick * 2), CGPoint(x: -board * 0.08, y: y - board * 0.55), thick * 2.9, Theme.ink)
                boot.bar(CGPoint(x: -board / 2, y: y), CGPoint(x: board / 2, y: y), thick, Theme.ink)
                if s.engaged != .flat { boot.dot(CGPoint(x: contact, y: y), thick * 1.1, s.engaged.color) }
                let change = motion.edgeChange(time)
                if s.engaged != .flat, s.support == .feet, abs(change) >= DrillStyle.arrowFrom {
                    let heel = s.engaged == .heel, x = (heel ? 1 : -1) * board * 0.72
                    let low = CGPoint(x: x, y: -8), high = CGPoint(x: x, y: -32), lifts = heel ? change < 0 : change > 0
                    hill.arrow(from: lifts ? low : high, tip: lifts ? high : low, color: Theme.danger, width: 3)
                }
                ctx.corner(side < 0 ? "Zehen" : "Ferse", x: 0, y: size.height, trailing: false)
                ctx.corner(side < 0 ? "Ferse" : "Zehen", x: size.width, y: size.height, trailing: true)
            }
            .accessibilityHidden(true)
        }
    }
}

/// Board von oben: farbige Kante, wo Druck ist, und ein Punkt für das Gewicht. Liegt waagrecht, die Nose zeigt zur
/// selben Seite wie in der Szene.
struct PressureDiagram: View {
    let stage: DrillStage
    let clock: DrillClock

    var body: some View {
        let side = stage.nose(clock.time)
        Drawing(motion: stage.motion, goofy: stage.goofy, time: clock.time, side: side).animation(.easeInOut(duration: 0.25), value: side)
    }

    private struct Drawing: View, Animatable {
        let motion: RiderMotion
        let goofy: Bool
        let time: Double
        var side: Double
        var animatableData: Double { get { side } set { side = newValue } }

        var body: some View {
            Canvas { ctx, size in
                let s = motion.state(time), labelHeight: CGFloat = 14
                let h = min(size.height * 0.62, size.width * 0.9 * 0.24)
                // Beim Umdrehen wird das Board kurz schmal, wie wenn es sich in der Szene dreht.
                let w = max(size.width * 0.9 * abs(side), h), nose: CGFloat = side < 0 ? -1 : 1
                let rect = CGRect(x: (size.width - w) / 2, y: (size.height - labelHeight - h) / 2, width: w, height: h)
                let shape = Path(roundedRect: rect, cornerRadius: h / 2)
                ctx.fill(shape, with: .color(Theme.surface))
                var tip = ctx
                tip.clip(to: Path(CGRect(x: nose < 0 ? rect.minX : rect.maxX - h / 2, y: rect.minY, width: h / 2, height: h)))
                tip.fill(shape, with: .color(DrillStyle.noseGreen))
                ctx.stroke(shape, with: .color(Theme.ink), lineWidth: 1.5)
                // Von oben gesehen liegen die Zehen bei Regular rechts von der Fahrtrichtung, bei Goofy links.
                let toes = goofy ? -nose : nose
                if s.engaged != .flat {
                    let y = rect.midY + (s.engaged == .toe ? toes : -toes) * h / 2
                    ctx.bar(CGPoint(x: rect.minX + h / 2, y: y), CGPoint(x: rect.maxX - h / 2, y: y), 5, s.engaged.color)
                }
                let stance = w * 0.2
                for k in [-1.0, 1.0] {
                    ctx.fill(Path(roundedRect: CGRect(x: rect.midX + k * stance - h * 0.15, y: rect.minY + h * 0.14, width: h * 0.3, height: h * 0.72), cornerRadius: h * 0.15),
                             with: .color(Theme.pause))
                }
                // Switch: Das Tail fährt voraus, also ist dort vorne.
                let frontIsLeft = (nose < 0) != motion.isSwitch(time), edge = size.width * 0.05
                ctx.corner(frontIsLeft ? "vorne" : "hinten", x: edge, y: size.height, trailing: false)
                ctx.corner(frontIsLeft ? "hinten" : "vorne", x: size.width - edge, y: size.height, trailing: true)
                // Wer sitzt, liegt, kniet oder springt, steht nicht auf dem Board.
                guard s.support == .feet else { return }
                let dot = CGPoint(x: rect.midX + nose * s.weight * stance, y: rect.midY + toes * (s.edge / 28).clamped(-1, 1) * h * 0.36)
                ctx.dot(dot, h * 0.22 + 1.5, Theme.ink)
                ctx.dot(dot, h * 0.22, Theme.danger)
            }
            .accessibilityHidden(true)
        }
    }
}
