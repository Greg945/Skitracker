import Foundation

/// Trasse eines Lifts von der Tal- zur Bergstation, in Metern.
nonisolated struct LiftLine: Sendable {
    let key: String
    private let projection: LocalProjection
    private let line: [(east: Double, north: Double)]
    /// Strecke bis zu jedem Punkt der Linie, m.
    private let along: [Double]
    var length: Double { along.last ?? 0 }

    init?(_ lift: Lift, minLength: Double = 200) {
        guard let first = lift.line.first, lift.line.count >= 2 else { return nil }
        let projection = LocalProjection(origin: first)
        let line = lift.line.map { projection.project($0) }
        var along = [0.0]
        for (a, b) in zip(line, line.dropFirst()) { along.append(along.last! + hypot(b.east - a.east, b.north - a.north)) }
        guard along.last! > minLength else { return nil }
        key = lift.groupKey
        self.projection = projection
        self.line = line
        self.along = along
    }

    /// Gerade zwischen zwei Orten, für einen Lift, den die Karte nicht kennt.
    init?(from: GeoPoint, to: GeoPoint) {
        let projection = LocalProjection(origin: from)
        let line = [projection.project(from), projection.project(to)]
        let length = hypot(line[1].east - line[0].east, line[1].north - line[0].north)
        guard length > 0 else { return nil }
        key = ""
        self.projection = projection
        self.line = line.map { (east: $0.east, north: $0.north) }
        along = [0, length]
    }

    /// Abstand zur Trasse und Strecke ab der Talstation, m.
    func position(of c: GeoPoint) -> (offset: Double, along: Double)? {
        let q = projection.project(c)
        var best: (offset: Double, along: Double)?
        for i in 1..<line.count {
            let a = line[i - 1], b = line[i]
            let dx = b.east - a.east, dy = b.north - a.north
            let length2 = dx * dx + dy * dy
            guard length2 > 0 else { continue }
            let t = max(0, min(1, ((q.east - a.east) * dx + (q.north - a.north) * dy) / length2))
            let offset = hypot(a.east + t * dx - q.east, a.north + t * dy - q.north)
            if offset < (best?.offset ?? .infinity) { best = (offset, along[i - 1] + t * length2.squareRoot()) }
        }
        return best
    }
}

/// Fügt Liftfahrten zusammen, bei denen der Lift unterwegs stehen blieb oder die Höhe bei schlechtem Empfang kurz nicht stieg.
/// Aus Tempo und Höhe allein sieht das aus wie zwei Liftfahrten mit Anstehen oder Gehen dazwischen. Entscheidend ist der Ort:
/// Mitten auf der Trasse steigt niemand um.
nonisolated struct LiftStops: Sendable {
    struct Tuning: Sendable {
        /// So nah muss man an der Trasse sein, m.
        var maxOffset: Double = 40
        /// Näher an einer Station kann es ein echter Umstieg sein, m.
        var stationMargin: Double = 80
        /// So weit vor und nach dem Halt muss man derselben Trasse bergauf folgen, m.
        var minProgress: Double = 60
        /// Dasselbe, wenn der Lift dazwischen nicht stand, m.
        var minMovingProgress: Double = 30
        /// Langsamer als das ist es ohne Halt wirklich Gehen, m/s.
        var minMovingSpeed: Double = 1.8
        /// Bei ungenaueren Orten (m) darf man um den Unterschied weiter weg sein, höchstens um den zweiten Wert, m.
        var goodAccuracy: Double = 15
        var maxExtraOffset: Double = 30
        /// Gehen oder Sonstiges ist eine Liftfahrt, wenn es diesem Anteil einer Trasse bergauf folgt, im Mittel höchstens so schnell, m/s.
        var minRideShare = 0.5
        var maxMeanSpeed: Double = 13
        /// So viele Punkte einer vermeintlichen Abfahrt oder Liftfahrt müssen an der Trasse liegen.
        var minRunShare = 0.8
        /// So weit streut das GPS im Stand, m.
        var maxDrift: Double = 60
        /// Länger steht kein Lift, ohne dass geräumt wird, s.
        var maxStop: TimeInterval = 90 * 60
        /// So lange dürfen Tempo und Höhe bei schlechtem Empfang mitten in der Fahrt täuschen, s.
        var maxDisturbance: TimeInterval = 180
        /// Bei einem Lift, den die Karte nicht kennt, läuft die Fahrt dazwischen höchstens um diesen Faktor langsamer oder schneller weiter.
        var maxSpeedChange = 1.5

        static let standard = Tuning()
    }

    private let lines: [LiftLine]
    let tuning: Tuning

    init(lifts: [Lift], tuning: Tuning = .standard) {
        lines = lifts.compactMap { LiftLine($0) }
        self.tuning = tuning
    }

    func apply(to segments: [Segment], points: [TrackPoint], tuning segmentTuning: SegmentTuning) -> [Segment] {
        var segs = segments.map { s in
            isUnseenRide(s, points: points, segmentTuning) ? SegmentDetector.makeSegment(.lift, points, s.startIndex, s.endIndex, segmentTuning) : s
        }
        var i = 0
        while i < segs.count {
            let canContinue = Self.canRide(segs[i].kind) || segs[i].kind == .run
            guard let next = disturbance(after: i, in: segs, points: points) ?? (canContinue ? continuation(after: i, in: segs, points: points) : nil) else {
                i += 1
                continue
            }
            segs.replaceSubrange(i...next, with: [SegmentDetector.makeSegment(.lift, points, segs[i].startIndex, segs[next].endIndex, segmentTuning)])
            // Ein Lift kann mehrmals stehen: denselben Abschnitt noch einmal prüfen.
        }
        return segs
    }

    /// Liftfahrt, kurz etwas anderes, Liftfahrt: dieselbe Fahrt, wenn es mitten auf einer Trasse weiter bergauf geht. Kennt die Karte den Lift
    /// nicht, muss alles ohne Halt auf einer Geraden liegen: Wer umsteigt, steht dazwischen oder fährt in eine andere Richtung weiter.
    private func disturbance(after i: Int, in segs: [Segment], points: [TrackPoint]) -> Int? {
        guard segs[i].kind == .lift, let j = segs.indices.first(where: { $0 > i && segs[$0].kind == .lift }), segs[j].endIndex < points.count,
              segs[j].start.timeIntervalSince(segs[i].end) <= tuning.maxDisturbance else { return nil }
        let a = segs[i], b = segs[j]
        let known = lines.filter { share(a, points, $0) >= tuning.minRunShare || share(b, points, $0) >= tuning.minRunShare }
        // Neben einer langen Bahn kann eine kürzere enden (A1 neben A3): Dort kann man umgestiegen sein.
        if known.contains(where: { changes(at: $0, a, b, points) }) { return nil }
        if !known.isEmpty { return known.contains { stays(on: $0, a, b, points) } ? j : nil }
        let usual = (a.averageSpeed + b.averageSpeed) / 2
        let slowest = max(tuning.minMovingSpeed, usual / tuning.maxSpeedChange), fastest = usual * tuning.maxSpeedChange
        for s in segs[(i + 1)..<j] {
            if s.kind == .pause || s.kind == .queue || s.averageSpeed < slowest || s.averageSpeed > fastest { return nil }
        }
        return isStraight(a.startIndex...b.endIndex, points) ? j : nil
    }

    /// Die erste Fahrt endet an der Bergstation dieser Trasse, oder die zweite beginnt an ihrer Talstation.
    private func changes(at line: LiftLine, _ a: Segment, _ b: Segment, _ points: [TrackPoint]) -> Bool {
        if let end = position(points[a.endIndex], on: line), end > line.length - tuning.stationMargin,
           share(a, points, line) >= tuning.minRunShare { return true }
        if let start = position(points[b.startIndex], on: line), start < tuning.stationMargin,
           share(b, points, line) >= tuning.minRunShare { return true }
        return false
    }

    /// Beide Fahrten an derselben Trasse, und dazwischen hat man sie mitten auf der Strecke nicht verlassen.
    private func stays(on line: LiftLine, _ a: Segment, _ b: Segment, _ points: [TrackPoint]) -> Bool {
        guard share(a, points, line) >= tuning.minRunShare, share(b, points, line) >= tuning.minRunShare else { return false }
        let gap = points[a.endIndex...b.startIndex]
        let along = gap.compactMap { position($0, on: line) }
        guard Double(along.count) >= tuning.minRunShare * Double(gap.count), let first = along.first, let last = along.last,
              along.allSatisfy({ $0 >= tuning.stationMargin && $0 <= line.length - tuning.stationMargin }),
              let from = points[a.startIndex...a.endIndex].lazy.compactMap({ position($0, on: line) }).first,
              let to = points[b.startIndex...b.endIndex].reversed().lazy.compactMap({ position($0, on: line) }).first else { return false }
        return last >= first - tuning.minMovingProgress && first - from >= tuning.minMovingProgress && to - last >= tuning.minMovingProgress
    }

    /// Anteil der Punkte an der Trasse.
    private func share(_ s: Segment, _ points: [TrackPoint], _ line: LiftLine) -> Double {
        Double(points[s.startIndex...s.endIndex].count { position($0, on: line) != nil }) / Double(s.pointCount)
    }

    /// Fast alle Punkte liegen auf der Geraden vom ersten zum letzten, so genau wie sonst an einer Trasse.
    private func isStraight(_ range: ClosedRange<Int>, _ points: [TrackPoint]) -> Bool {
        guard let line = LiftLine(from: points[range.lowerBound].coordinate, to: points[range.upperBound].coordinate) else { return false }
        return Double(points[range].count { position($0, on: line) != nil }) >= tuning.minRunShare * Double(range.count)
    }

    /// Kurze Stücke vor oder nach dem Halt hält die Erkennung für Gehen, weil sie zu wenig steigen.
    private static func canRide(_ kind: SegmentKind) -> Bool { kind == .lift || kind == .walk }

    /// Abschnitt, in dem die Fahrt nach einem Halt weitergeht.
    private func continuation(after i: Int, in segs: [Segment], points: [TrackPoint]) -> Int? {
        var j = i + 1
        while j < segs.count, segs[j].kind == .pause || segs[j].kind == .queue { j += 1 }
        if j == i + 1 { return continuesMoving(segs, i, points: points) ? j : nil }
        guard j < segs.count, Self.canRide(segs[i].kind), Self.canRide(segs[j].kind), segs[i].kind == .lift || segs[j].kind == .lift,
              segs[j].endIndex < points.count,
              segs[j].start.timeIntervalSince(segs[i].end) <= tuning.maxStop else { return nil }
        let stop = segs[i + 1].startIndex...segs[j - 1].endIndex
        let at = points[stop.lowerBound]
        guard points[stop].allSatisfy({ GeoMath.distance($0.coordinate, at.coordinate) <= tuning.maxDrift }) else { return nil }
        let rides = lines.contains { line in
            guard let s = position(at, on: line), s >= tuning.stationMargin, s <= line.length - tuning.stationMargin else { return false }
            return follows(segs[i], points: points, line: line) { $0 <= s - tuning.minProgress }
                && follows(segs[j], points: points, line: line) { $0 >= s + tuning.minProgress }
        }
        return rides ? j : nil
    }

    /// Zwei Stücke direkt hintereinander, die derselben Trasse bergauf folgen, das zweite dort, wo das erste aufhört.
    private func continuesMoving(_ segs: [Segment], _ i: Int, points: [TrackPoint]) -> Bool {
        guard i + 1 < segs.count else { return false }
        let a = segs[i], b = segs[i + 1]
        // Auch eine „Abfahrt“ zählt: Die Trasse entlang nach oben fährt niemand Ski, da täuscht die Höhe (Gondel über einer Senke).
        guard Self.canRide(b.kind) || b.kind == .run, a.kind == .lift || b.kind == .lift, b.endIndex < points.count,
              [a, b].allSatisfy({ $0.kind == .lift || $0.averageSpeed >= tuning.minMovingSpeed }) else { return false }
        let at = points[b.startIndex]
        return lines.contains { line in
            guard let s = position(at, on: line), s >= tuning.stationMargin, s <= line.length - tuning.stationMargin else { return false }
            return follows(a, points: points, line: line) { $0 <= s - tuning.minMovingProgress }
                && follows(b, points: points, line: line) { $0 >= s + tuning.minMovingProgress }
        }
    }

    /// Ob der Abschnitt an der Trasse liegt und die verlangte Stelle erreicht. Gehen muss ganz an der Trasse liegen,
    /// sonst würde der Weg zum Lift mitgezählt.
    private func follows(_ s: Segment, points: [TrackPoint], line: LiftLine, reaches: (Double) -> Bool) -> Bool {
        let positions = points[s.startIndex...s.endIndex].map { position($0, on: line) }
        guard positions.contains(where: { $0.map(reaches) == true }) else { return false }
        if s.kind == .run {
            // Eine echte Abfahrt führt nur ein Stück an der Trasse entlang, und dann nach unten.
            let along = positions.compactMap { $0 }
            guard Double(along.count) >= tuning.minRunShare * Double(positions.count), let first = along.first, let last = along.last else { return false }
            return last - first >= tuning.minMovingProgress
        }
        return s.kind == .lift || positions.allSatisfy { $0 != nil }
    }

    /// Gehen oder Sonstiges, das einem Lift über einen großen Teil der Trasse bergauf folgt, zügig und ohne Ausreißer im Mittel.
    private func isUnseenRide(_ s: Segment, points: [TrackPoint], _ segmentTuning: SegmentTuning) -> Bool {
        guard s.kind == .walk || s.kind == .other, s.endIndex < points.count, s.duration >= segmentTuning.minLiftDuration,
              s.ascent >= segmentTuning.minLiftAscent, (tuning.minMovingSpeed...tuning.maxMeanSpeed).contains(s.averageSpeed) else { return false }
        return lines.contains { line in
            let positions = points[s.startIndex...s.endIndex].map { position($0, on: line) }
            let along = positions.compactMap { $0 }
            guard Double(along.count) >= tuning.minRunShare * Double(positions.count), let first = along.first, let last = along.last else { return false }
            return last - first >= tuning.minRideShare * line.length
        }
    }

    private func position(_ p: TrackPoint, on line: LiftLine) -> Double? {
        let limit = tuning.maxOffset + min(max(0, p.horizontalAccuracy - tuning.goodAccuracy), tuning.maxExtraOffset)
        return line.position(of: p.coordinate).flatMap { $0.offset <= limit ? $0.along : nil }
    }
}
