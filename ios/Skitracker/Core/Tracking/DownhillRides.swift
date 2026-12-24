import Foundation

/// Erkennt Talfahrten mit einer Kabinenbahn (z. B. abends mit der Silvrettabahn ins Tal). Tempo und Sinkrate sehen
/// aus wie eine Abfahrt, deshalb entscheidet die Trasse: Wer ihr am Stück von oben nach unten folgt, sitzt in der Bahn.
///
/// Sessel- und Schlepplifte bleiben außen vor, mit ihnen fährt beim Skifahren praktisch niemand hinunter
/// (Ausnahmen lassen sich mit „Tag korrigieren“ ändern).
nonisolated struct DownhillRides: Sendable {
    struct Tuning: Sendable {
        /// So nah muss man an der Trasse sein, m (GPS ist in der Kabine ungenau).
        var maxOffset: Double = 40
        /// So viel einer Sektion muss man ihr am Stück folgen. In Ischgl liegt keine Piste auf mehr als 27 % einer
        /// Trasse am Stück näher als 35 m.
        var minCoverage: Double = 0.7
        /// So weit darf der Weg entlang der Trasse zurückspringen (GPS-Zittern), m.
        var maxBacktrack: Double = 60
        /// Schneller fährt keine Bahn im Mittel, m/s.
        var maxAverageSpeed: Double = 13
        var minPoints = 4
        /// Einzelne Ausreißer neben der Trasse: höchstens so lange am Stück (s) und insgesamt so wenige Punkte.
        var maxOutlierTime: TimeInterval = 15
        var maxOutlierShare: Double = 0.1
        /// Sektionen einer Bahn mit so kurzer Pause dazwischen (Umlauf in der Mittelstation) sind eine Fahrt, s.
        var maxSectionGap: TimeInterval = 180

        static let standard = Tuning()
    }

    private struct Section: Sendable {
        var key: String
        var projection: LocalProjection
        var line: [(east: Double, north: Double)]
        /// Strecke bis zu jedem Punkt der Linie, m.
        var along: [Double]
        var length: Double { along.last ?? 0 }
    }

    private let sections: [Section]
    let tuning: Tuning

    init(lifts: [Lift], tuning: Tuning = .standard) {
        self.tuning = tuning
        sections = lifts.compactMap { lift in
            guard [.cableCar, .gondola, .mixedLift].contains(lift.kind), let first = lift.line.first, lift.line.count >= 2 else { return nil }
            let projection = LocalProjection(origin: first)
            let line = lift.line.map { projection.project($0) }
            var along = [0.0]
            for (a, b) in zip(line, line.dropFirst()) { along.append(along.last! + hypot(b.east - a.east, b.north - a.north)) }
            guard along.last! > 200 else { return nil }
            return Section(key: lift.groupKey, projection: projection, line: line, along: along)
        }
    }

    /// Ersetzt in den Abfahrten jede Talfahrt durch eine Liftfahrt; der Rest der Abfahrt bleibt.
    func apply(to segments: [Segment], points: [TrackPoint], tuning segmentTuning: SegmentTuning) -> [Segment] {
        guard !sections.isEmpty else { return segments }
        var out: [Segment] = []
        for s in segments {
            guard s.kind == .run, s.endIndex < points.count else { out.append(s); continue }
            let rides = rides(in: points, range: s.startIndex...s.endIndex)
            guard !rides.isEmpty else { out.append(s); continue }
            var next = s.startIndex
            for r in rides {
                if r.lowerBound > next { out += rest(points, next, r.lowerBound - 1, segmentTuning) }
                out.append(SegmentDetector.makeSegment(.lift, points, r.lowerBound, r.upperBound, segmentTuning))
                next = r.upperBound + 1
            }
            if next <= s.endIndex { out += rest(points, next, s.endIndex, segmentTuning) }
        }
        return out.count == segments.count && zip(out, segments).allSatisfy({ $0.kind == $1.kind }) ? segments : joined(out, points, segmentTuning)
    }

    /// Zeiträume (Punkt-Indizes), in denen man mit einer Kabinenbahn hinunterfuhr.
    func rides(in points: [TrackPoint], range: ClosedRange<Int>) -> [ClosedRange<Int>] {
        var found: [(key: String, range: ClosedRange<Int>)] = []
        for section in sections {
            for r in rides(along: section, points: points, range: range) where !found.contains(where: { $0.range.overlaps(r) }) {
                found.append((section.key, r))
            }
        }
        found.sort { $0.range.lowerBound < $1.range.lowerBound }
        // Sektionen derselben Bahn verbinden
        var out: [(key: String, range: ClosedRange<Int>)] = []
        for f in found {
            if let last = out.last, last.key == f.key,
               points[f.range.lowerBound].timestamp.timeIntervalSince(points[last.range.upperBound].timestamp) <= tuning.maxSectionGap {
                out[out.count - 1].range = last.range.lowerBound...f.range.upperBound
            } else {
                out.append(f)
            }
        }
        return out.map(\.range)
    }

    private func rides(along section: Section, points: [TrackPoint], range: ClosedRange<Int>) -> [ClosedRange<Int>] {
        var out: [ClosedRange<Int>] = []
        var start: Int?
        var last = range.lowerBound   // letzter Punkt an der Trasse
        var outliers = 0
        var highest = 0.0, lowest = 0.0
        func begin(_ i: Int, _ along: Double) { start = i; last = i; outliers = 0; highest = along; lowest = along }
        func close() {
            defer { start = nil }
            guard let a = start, last - a + 1 >= tuning.minPoints, highest - lowest >= tuning.minCoverage * section.length,
                  Double(outliers) <= tuning.maxOutlierShare * Double(last - a + 1),
                  points[last].altitude < points[a].altitude else { return }
            let duration = points[last].timestamp.timeIntervalSince(points[a].timestamp)
            guard duration > 0, (highest - lowest) / duration <= tuning.maxAverageSpeed else { return }
            out.append(a...last)
        }
        for i in range {
            guard let p = position(of: points[i].coordinate, on: section), p.offset <= tuning.maxOffset else {
                guard start != nil else { continue }
                if points[i].timestamp.timeIntervalSince(points[last].timestamp) <= tuning.maxOutlierTime { outliers += 1 } else { close() }
                continue
            }
            if start == nil {
                begin(i, p.along)
            } else if p.along > lowest + tuning.maxBacktrack {
                close()   // es geht wieder bergauf: hier beginnt höchstens eine neue Fahrt
                begin(i, p.along)
            } else if highest - p.along < 15, points[i].speed < 1 {
                begin(i, p.along)   // Warten an der Bergstation gehört nicht zur Fahrt
            } else {
                last = i
                lowest = min(lowest, p.along)
                highest = max(highest, p.along)
            }
        }
        close()
        return out
    }

    /// Abstand zur Trasse und Strecke ab der Talstation, m.
    private func position(of c: GeoPoint, on s: Section) -> (offset: Double, along: Double)? {
        let q = s.projection.project(c)
        var best: (offset: Double, along: Double)?
        for i in 1..<s.line.count {
            let a = s.line[i - 1], b = s.line[i]
            let dx = b.east - a.east, dy = b.north - a.north
            let length2 = dx * dx + dy * dy
            guard length2 > 0 else { continue }
            let t = max(0, min(1, ((q.east - a.east) * dx + (q.north - a.north) * dy) / length2))
            let offset = hypot(a.east + t * dx - q.east, a.north + t * dy - q.north)
            if offset < (best?.offset ?? .infinity) { best = (offset, s.along[i - 1] + t * length2.squareRoot()) }
        }
        return best
    }

    /// Was von der Abfahrt übrig bleibt: der Weg zur Bahn oder von ihr weg, meist mit etwas Warten.
    private func rest(_ p: [TrackPoint], _ a: Int, _ b: Int, _ tuning: SegmentTuning) -> [Segment] {
        // Stehen am Ende (Warten auf die Kabine) abtrennen
        var end = b
        while end > a, p[end].speed < tuning.stationarySpeed { end -= 1 }
        if end < b, p[b].timestamp.timeIntervalSince(p[end].timestamp) >= tuning.minSegmentDuration {
            return [ski(p, a, end, tuning), SegmentDetector.makeSegment(.queue, p, end + 1, b, tuning)]
        }
        return [ski(p, a, b, tuning)]
    }

    private func ski(_ p: [TrackPoint], _ a: Int, _ b: Int, _ tuning: SegmentTuning) -> Segment {
        var s = SegmentDetector.makeSegment(.run, p, a, b, tuning)
        if s.descent < tuning.minRunDescent || s.maxSpeed < tuning.minRunMaxSpeed {
            s.kind = s.maxSpeed < tuning.stationarySpeed ? .pause : .walk
        }
        return s
    }

    /// Gleiche Arten hintereinander zusammenfassen. Zwei Liftfahrten bleiben zwei.
    private func joined(_ segments: [Segment], _ p: [TrackPoint], _ tuning: SegmentTuning) -> [Segment] {
        var out: [Segment] = []
        for s in segments {
            if let last = out.last, last.kind == s.kind, s.kind != .lift {
                out[out.count - 1] = SegmentDetector.makeSegment(s.kind, p, last.startIndex, s.endIndex, tuning)
            } else {
                out.append(s)
            }
        }
        return out
    }
}

extension Segment {
    /// Mit der Bahn ins Tal statt auf den Berg.
    nonisolated var isDownhillRide: Bool { kind == .lift && descent > ascent }
    /// „↑ 640 m“ bzw. bei Talfahrten „↓ 640 m“: die Höhenmeter, um die es bei der Fahrt ging.
    nonisolated var rideElevation: Double { isDownhillRide ? descent : ascent }
}
