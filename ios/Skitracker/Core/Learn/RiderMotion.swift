import Foundation

/// Bewegung eines Snowboarders für die Lern-Animationen. Alles rechnet in Hang-Koordinaten (Meter): `x` quer zum Hang
/// (nach rechts, wenn man von unten hinaufschaut), `y` die Falllinie hinunter, `z` senkrecht vom Schnee weg.
/// Gerechnet wird für Regular (linker Fuß vorne); Goofy ist das Spiegelbild in `x`.
nonisolated struct Vec3: Hashable, Sendable {
    var x: Double, y: Double, z: Double

    init(_ x: Double, _ y: Double, _ z: Double) { self.x = x; self.y = y; self.z = z }

    static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x + b.x, a.y + b.y, a.z + b.z) }
    static func - (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x - b.x, a.y - b.y, a.z - b.z) }
    static func * (a: Vec3, k: Double) -> Vec3 { Vec3(a.x * k, a.y * k, a.z * k) }
    func dot(_ o: Vec3) -> Double { x * o.x + y * o.y + z * o.z }
    var length: Double { dot(self).squareRoot() }
    var normalized: Vec3 { self * (1 / max(length, 1e-9)) }
    func mix(_ o: Vec3, _ k: Double) -> Vec3 { self * (1 - k) + o * k }
    func with(z: Double) -> Vec3 { Vec3(x, y, z) }
}

nonisolated extension Double {
    func clamped(_ low: Double, _ high: Double) -> Double { Swift.min(Swift.max(self, low), high) }
}

/// Wert über der Zeit: Stützpunkte (Sekunde, Wert), dazwischen weich überblendet.
nonisolated struct Track: Sendable {
    private let keys: [(time: Double, value: Double)]

    init(keys: [(Double, Double)]) { self.keys = keys.map { (time: $0.0, value: $0.1) } }
    init(_ keys: (Double, Double)...) { self.init(keys: keys) }

    static func constant(_ value: Double) -> Track { Track((0, value)) }

    func at(_ t: Double) -> Double {
        if t <= keys[0].time { return keys[0].value }
        guard let next = keys.firstIndex(where: { $0.time > t }) else { return keys[keys.count - 1].value }
        let a = keys[next - 1], b = keys[next]
        let k = (t - a.time) / (b.time - a.time)
        return a.value + (b.value - a.value) * k * k * (3 - 2 * k)
    }

    func map(_ change: (Double) -> Double) -> Track { Track(keys: keys.map { ($0.time, change($0.value)) }) }
}

/// Zustand in einem Augenblick. Winkel in Grad; `yaw` und `heading`: 0 = Falllinie hinunter, 90 = quer nach rechts.
nonisolated struct RiderState: Sendable {
    /// Mitte des Boards im Hang.
    var position: Vec3
    /// Wohin die Nose zeigt.
    var yaw: Double
    /// Wohin sich das Board bewegt.
    var heading: Double
    /// m/s.
    var speed: Double
    /// Kantwinkel: über 0 Zehenkante, unter 0 Fersenkante, 0 flach.
    var edge: Double
    /// Beugung der Knie, 0 gestreckt bis 1 tief.
    var bend: Double
    /// Gewicht: -1 hinterer Fuß, 1 vorderer Fuß.
    var weight: Double
    /// Blickrichtung wie `yaw`.
    var look: Double
    var sit: Double
    /// Oberkörper: 1 liegt auf dem Rücken, unter 0 kippt er nach vorne.
    var recline: Double
    var tuck: Double
    /// Knie im Schnee: 0 stehend, 1 kniend.
    var kneel: Double
    /// Oberkörper nach vorne auf die Unterarme gestützt.
    var prop: Double
    /// So hoch ist der tiefste Punkt des Boards über dem Schnee, in Metern.
    var lift: Double
    /// Neigung des Boards der Länge nach in Grad, über 0 zeigt die Nose nach oben.
    var pitch: Double
    /// Freier hinterer Fuß: entlang des Boards, seitlich davon (über 0 Zehenseite) und Höhe; nil = in der Bindung.
    var freeFoot: Vec3?

    enum Edge: Sendable { case heel, flat, toe }

    /// Worauf der Körper ruht.
    enum Support: Sendable { case feet, seat, back, knees, air }

    /// Bis zu diesem Kantwinkel gilt das Board als flach.
    static let flatBelow = 3.0

    var support: Support {
        if lift > 0.03 { return .air }
        if kneel > 0.5 { return .knees }
        if sit > 0.5 { return recline > 0.5 ? .back : .seat }
        return .feet
    }

    var engaged: Edge { edge > Self.flatBelow ? .toe : edge < -Self.flatBelow ? .heel : .flat }
}

/// Von wo aus man zuschaut. Winkel in Grad: `azimuth` 0 = von unten, -90 = von der Seite.
nonisolated enum Viewpoint: Hashable, CaseIterable, Sendable {
    case angled, side, top

    var title: String {
        switch self {
        case .angled: String(localized: "Schräg")
        case .side: String(localized: "Seite")
        case .top: String(localized: "Oben")
        }
    }
    var azimuth: Double { switch self { case .angled: -28; case .side: -76; case .top: 0 } }
    var elevation: Double { switch self { case .angled: 28; case .side: 20; case .top: 72 } }
}

/// Körperpunkte eines Augenblicks, bereit zum Zeichnen. „front“ ist der Fuß an der Nose.
nonisolated struct RiderPose: Sendable {
    let center, along, toe, boardUp: Vec3
    let frontAnkle, backAnkle, frontKnee, backKnee: Vec3
    let frontHip, backHip, hips, chest, head, look: Vec3
    let frontShoulder, backShoulder, frontElbow, backElbow: Vec3
    let frontHand, backHand: Vec3

    static let boardLength = 1.5
    static let boardWidth = 0.27
    static let bone = 0.44
    /// Bis hier liegt das Board auf, dahinter biegen sich Nose und Tail nach oben.
    static let contact = 0.62
    private static let stance = 0.25
    private static let ankle = 0.10

    /// Punkt auf dem Board: `a` entlang (Nose über 0), `side` seitlich (Zehenseite über 0).
    func onBoard(_ a: Double, _ side: Double) -> Vec3 { center + along * a + toe * side }

    private static func direction(_ degrees: Double) -> Vec3 { Vec3(sin(degrees.radians), cos(degrees.radians), 0) }

    init(_ s: RiderState) {
        let n = Vec3(0, 0, 1)
        let f = Self.direction(s.yaw)
        // Regular: die Zehen zeigen von der Fahrtrichtung aus nach rechts.
        let t = Vec3(-f.y, f.x, 0)
        let e = s.edge.radians, pitch = s.pitch.radians
        let along = f * cos(pitch) + n * sin(pitch)
        let flat = n * cos(pitch) - f * sin(pitch)
        let toe = t * cos(e) - flat * sin(e)
        let up = flat * cos(e) + t * sin(e)
        let rise = Self.boardWidth / 2 * abs(sin(e)) + Self.contact * abs(sin(pitch)) + s.lift
        let center = s.position + n * rise
        let frontAnkle = center + along * Self.stance + up * Self.ankle
        let backAnkle = s.freeFoot.map { s.position + f * $0.x + t * $0.y + n * $0.z } ?? (center - along * Self.stance + up * Self.ankle)

        // Der Körper lehnt sich zur belasteten Kante, am Hang ist das bergwärts.
        let lean = (s.edge.clamped(-40, 40) * 0.7).radians
        let body = n * cos(lean) + t * sin(lean)
        let overEdge = s.edge < 0 ? -0.14 * s.bend : 0.05 * min(1, s.edge / 15)
        let standing = center + body * (0.90 - 0.34 * s.bend) + f * (0.13 * s.weight - 0.4 * sin(pitch)) + t * overEdge
        // Im Sitzen liegt der Po auf dem Schnee, gebeugt nah am Board. Im Knien stehen die Hüften über den Knien.
        let seated = s.position - t * (0.82 - 0.32 * s.bend) + n * 0.145
        let kneeling = s.position + t * (0.48 + 0.10 * s.prop) + n * 0.50
        let hips = standing.mix(seated, s.sit).mix(kneeling, s.kneel)
        // Auf den Zehen kommt die Neigung aus Knien und Hüfte, der Oberkörper richtet sich auf. Sonst klappt er nach vorne.
        let forward = 0.12 + 0.45 * s.bend
        let upright = (s.edge / 40).clamped(0, 1)
        var torsoUp = (body + t * (forward * (1 - upright) - 0.35 * upright)).normalized
        torsoUp = torsoUp.mix((n + t * 0.35).normalized, s.sit).mix((t * -1 + n * 0.05).normalized, s.recline)
        torsoUp = torsoUp.mix((n + t * 0.15).normalized, s.kneel).mix((t - n * 0.37).normalized, s.prop).normalized
        let chest = hips + torsoUp * 0.46
        let neck = torsoUp.mix((n + t * 0.6).normalized, s.recline * 0.6).mix((t + n * 0.5).normalized, s.prop * 0.7).normalized
        let look = Self.direction(s.look)
        // Die Schultern bleiben fast über dem Board und drehen nur etwas mit dem Blick mit.
        let shoulders = f.mix(look, 0.18).normalized

        func knee(_ ankle: Vec3, _ hip: Vec3, _ outward: Vec3) -> Vec3 {
            let d = hip - ankle
            let dist = min(d.length, 2 * Self.bone - 0.001)
            let axis = d.normalized
            // Beim Knien zeigen die Knie in den Schnee statt nach außen.
            let pole = (t + outward * 0.35 + n * 0.2).mix(t - n * 0.6, s.kneel)
            let side = (pole - axis * pole.dot(axis)).normalized
            return ankle + axis * (dist / 2) + side * (Self.bone * Self.bone - dist * dist / 4).squareRoot()
        }

        func hand(_ shoulder: Vec3, _ out: Vec3, _ sign: Double) -> Vec3 {
            let free = shoulder + out * 0.40 + t * 0.14 - torsoUp * 0.20
            let tucked = chest + t * 0.24 - shoulders * (0.10 * sign) + torsoUp * 0.02
            return free.mix(tucked, s.tuck).mix((shoulder + t * 0.20).with(z: 0.07), s.prop)
        }

        // Aufgestützt liegt der Unterarm im Schnee: Ellbogen unter der Schulter, Faust davor.
        func elbow(_ a: Vec3, _ b: Vec3) -> Vec3 { (a.mix(b, 0.5) - torsoUp * 0.09).mix((a - t * 0.06).with(z: 0.07), s.prop) }

        self.center = center
        self.along = along
        self.toe = toe
        boardUp = up
        self.frontAnkle = frontAnkle
        self.backAnkle = backAnkle
        frontHip = hips + f * 0.09
        backHip = hips - f * 0.09
        frontKnee = knee(frontAnkle, hips + f * 0.09, f)
        backKnee = knee(backAnkle, hips - f * 0.09, f * -1)
        self.hips = hips
        self.chest = chest
        head = chest + neck * 0.27
        self.look = look
        let front = chest + shoulders * 0.19, back = chest - shoulders * 0.19
        frontShoulder = front
        backShoulder = back
        let frontHand = hand(front, shoulders, 1), backHand = hand(back, shoulders * -1, -1)
        self.frontHand = frontHand
        self.backHand = backHand
        frontElbow = elbow(front, frontHand)
        backElbow = elbow(back, backHand)
    }
}

/// Freier Fuß beim Anschieben: je ein Verlauf für entlang, seitlich, Höhe.
nonisolated struct FootTrack: Sendable {
    let along, side, height: Track
}

/// Eine Animation in Schleife: Verläufe je Größe, daraus die gefahrene Spur, dazu Sätze zu den Zeitpunkten.
/// Unveränderlich; als Klasse, weil die Ansichten dieselbe Übung in jedem Bild weiterreichen.
nonisolated final class RiderMotion: Sendable {
    let duration: Double
    /// Hangneigung in Grad, zum besseren Sehen etwas steiler als beim Üben.
    let slope: Double
    /// Sichtbare Breite in Metern.
    let viewWidth: Double
    /// Was gerade passiert, ab dieser Sekunde.
    let captions: [(time: Double, text: String)]
    /// Ansicht, in der man diese Übung am besten versteht.
    let bestView: Viewpoint
    private let yaw, heading, speed, edge, bend, weight, look, sit, recline, tuck, kneel, prop, lift, pitch: Track
    private let foot: FootTrack?
    /// Ab dieser Sekunde fährt man mit dem Tail voraus (Switch): „vorne“ ist dann der andere Fuß.
    private let switchFrom: Double?
    /// Spur, vorab aufsummiert.
    private let path: [Vec3]

    static let step = 1.0 / 60

    init(duration: Double, slope: Double, viewWidth: Double, captions: [(Double, String)], bestView: Viewpoint = .angled,
         yaw: Track, heading: Track, speed: Track, edge: Track, bend: Track = .constant(0.35), weight: Track = .constant(0), look: Track? = nil,
         sit: Track = .constant(0), recline: Track = .constant(0), tuck: Track = .constant(0), kneel: Track = .constant(0), prop: Track = .constant(0),
         lift: Track = .constant(0), pitch: Track = .constant(0), foot: FootTrack? = nil, switchFrom: Double? = nil) {
        self.duration = duration
        self.slope = slope
        self.viewWidth = viewWidth
        self.captions = captions.map { (time: $0.0, text: $0.1) }
        self.bestView = bestView
        self.yaw = yaw
        self.heading = heading
        self.speed = speed
        self.edge = edge
        self.bend = bend
        self.weight = weight
        self.look = look ?? heading
        self.sit = sit
        self.recline = recline
        self.tuck = tuck
        self.kneel = kneel
        self.prop = prop
        self.lift = lift
        self.pitch = pitch
        self.foot = foot
        self.switchFrom = switchFrom
        var p = Vec3(0, 0, 0), path = [p]
        for i in 0...Int(duration / Self.step) {
            let t = (Double(i) + 0.5) * Self.step, h = heading.at(t).radians
            p = p + Vec3(sin(h), cos(h), 0) * (speed.at(t) * Self.step)
            path.append(p)
        }
        self.path = path
    }

    /// Dieselbe Übung zur anderen Seite und damit auf der anderen Kante.
    func mirrored(_ captions: [(Double, String)]) -> RiderMotion {
        changed(captions, yaw: yaw.map { -$0 }, heading: heading.map { -$0 }, look: look.map { -$0 }, weight: weight, switchFrom: switchFrom)
    }

    /// Dieselbe Spur mit dem Tail voraus.
    func switched(_ captions: [(Double, String)]) -> RiderMotion {
        changed(captions, yaw: yaw.map { $0 + 180 }, heading: heading, look: look, weight: weight.map { -$0 }, switchFrom: 0)
    }

    /// Beide Umkehrungen vertauschen Zehen und Fersen.
    private func changed(_ captions: [(Double, String)], yaw: Track, heading: Track, look: Track, weight: Track, switchFrom: Double?) -> RiderMotion {
        RiderMotion(duration: duration, slope: slope, viewWidth: viewWidth, captions: captions, bestView: bestView, yaw: yaw, heading: heading,
                    speed: speed, edge: edge.map { -$0 }, bend: bend, weight: weight, look: look, sit: sit, recline: recline, tuck: tuck,
                    kneel: kneel, prop: prop, lift: lift, pitch: pitch, foot: foot, switchFrom: switchFrom)
    }

    func isSwitch(_ time: Double) -> Bool { switchFrom.map { time >= $0 } ?? false }

    func state(_ time: Double) -> RiderState {
        let t = time.clamped(0, duration)
        let i = min(Int(t / Self.step), path.count - 2)
        return RiderState(position: path[i].mix(path[i + 1], t / Self.step - Double(i)), yaw: yaw.at(t), heading: heading.at(t), speed: speed.at(t),
                          edge: edge.at(t), bend: bend.at(t), weight: weight.at(t), look: look.at(t), sit: sit.at(t), recline: recline.at(t),
                          tuck: tuck.at(t), kneel: kneel.at(t), prop: prop.at(t), lift: lift.at(t), pitch: pitch.at(t),
                          freeFoot: foot.map { Vec3($0.along.at(t), $0.side.at(t), $0.height.at(t)) })
    }

    /// Wie schnell sich der Kantwinkel gerade ändert (Grad je Sekunde), für die Pfeile „Zehen hoch“ und „Fersen hoch“.
    func edgeChange(_ time: Double) -> Double {
        let from = time.clamped(0, duration - 0.1)
        return (edge.at(from + 0.1) - edge.at(from)) / 0.1
    }

    func caption(_ time: Double) -> String { (captions.last { $0.time <= time } ?? captions[0]).text }
}
