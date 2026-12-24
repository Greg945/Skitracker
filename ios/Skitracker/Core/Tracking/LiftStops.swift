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
            guard Self.canRide(segs[i].kind) || segs[i].kind == .run, let next = continuation(after: i, in: segs, points: points) else { i += 1; continue }
            segs.replaceSubrange(i...next, with: [SegmentDetector.makeSegment(.lift, points, segs[i].startIndex, segs[next].endIndex, segmentTuning)])
            // Ein Lift kann mehrmals stehen: denselben Abschnitt noch einmal prüfen.
        }
        return segs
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
