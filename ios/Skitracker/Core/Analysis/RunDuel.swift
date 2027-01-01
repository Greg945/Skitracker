import Foundation

/// Zwei Fahrten auf derselben Piste, Meter für Meter: wo Zeit verloren ging oder gewonnen wurde.
///
/// Beide Spuren werden auf eine gemeinsame Mittellinie gelegt (die geglättete Spur der ersten Fahrt). Die gefahrene Strecke taugt
/// dafür nicht: Wer weite Schwünge fährt, legt auf demselben Hang mehr Meter zurück.
nonisolated struct RunDuel: Sendable {
    struct Sample: Hashable, Sendable, Identifiable {
        /// Strecke auf der Mittellinie ab dem gemeinsamen Anfang, m.
        var distance: Double
        /// Vorsprung (negativ) bzw. Rückstand (positiv) dieser Fahrt, s.
        var gap: TimeInterval
        /// Tempo beider Fahrten, m/s.
        var speed: Double
        var otherSpeed: Double
        var id: Double { distance }
    }

    /// Teilstück mit der größten Veränderung des Abstands.
    struct Stretch: Hashable, Sendable {
        var from: Double
        var to: Double
        /// Verloren (positiv) bzw. gewonnen (negativ), s.
        var change: TimeInterval
    }

    private(set) var samples: [Sample]
    /// Wo diese Fahrt am meisten verloren und gewonnen hat (nil = nirgends nennenswert).
    private(set) var worst: Stretch?
    private(set) var best: Stretch?
    /// Stehzeit auf dem gemeinsamen Stück, s.
    private(set) var stopped: TimeInterval
    private(set) var otherStopped: TimeInterval

    var gap: TimeInterval { samples.last?.gap ?? 0 }
    var length: Double { samples.last?.distance ?? 0 }

    static let step = 25.0
    static let stretchLength = 200.0
    /// So weit darf eine Fahrt neben der Mittellinie liegen, m (breite Pisten, weite Schwünge, GPS).
    static let maxOffset = 70.0
    static let minLength = 300.0
    /// Kleinere Unterschiede auf einem Teilstück liegen im Messfehler, s.
    static let minChange: TimeInterval = 1.5

    /// nil, wenn sich beide nicht auf mindestens 300 m vergleichen lassen.
    init?(_ run: ArraySlice<TrackPoint>, against other: ArraySlice<TrackPoint>) {
        guard run.count > 10, other.count > 10, let line = CenterLine(run) else { return nil }
        let a = line.progress(of: run), b = line.progress(of: other)
        guard let a0 = a.first, let a1 = a.last, let b0 = b.first, let b1 = b.last else { return nil }
        let from = max(a0.along, b0.along), to = min(a1.along, b1.along)
        guard to - from >= Self.minLength else { return nil }

        var ia = 0, ib = 0
        guard let startA = Self.value(a, at: from, from: &ia), let startB = Self.value(b, at: from, from: &ib) else { return nil }
        var out: [Sample] = []
        for d in stride(from: 0.0, through: to - from, by: Self.step) {
            guard let x = Self.value(a, at: from + d, from: &ia), let y = Self.value(b, at: from + d, from: &ib) else { break }
            out.append(Sample(distance: d, gap: (x.time - startA.time) - (y.time - startB.time), speed: x.speed, otherSpeed: y.speed))
        }
        guard out.count > 2 else { return nil }
        samples = out
        stopped = Self.stopped(run, a, from, to)
        otherStopped = Self.stopped(other, b, from, to)

        let window = Int(Self.stretchLength / Self.step)
        guard out.count > window else { return }
        let stretches = (0..<out.count - window).map {
            Stretch(from: out[$0].distance, to: out[$0 + window].distance, change: out[$0 + window].gap - out[$0].gap)
        }
        worst = stretches.max { $0.change < $1.change }.flatMap { $0.change >= Self.minChange ? $0 : nil }
        best = stretches.min { $0.change < $1.change }.flatMap { $0.change <= -Self.minChange ? $0 : nil }
    }

    // MARK: Fortschritt auf der Mittellinie

    /// Wann eine Stelle zum ersten Mal erreicht war, `along` steigt streng.
    struct Progress: Sendable {
        var along: Double
        var time: TimeInterval
        var speed: Double
    }

    private static func value(_ p: [Progress], at along: Double, from i: inout Int) -> Progress? {
        while i + 1 < p.count, p[i + 1].along < along { i += 1 }
        guard i + 1 < p.count else { return p.last.flatMap { $0.along >= along - 1 ? $0 : nil } }
        let a = p[i], b = p[i + 1]
        let f = min(max((along - a.along) / (b.along - a.along), 0), 1)
        return Progress(along: along, time: a.time + (b.time - a.time) * f, speed: a.speed + (b.speed - a.speed) * f)
    }

    private static func stopped(_ points: ArraySlice<TrackPoint>, _ p: [Progress], _ from: Double, _ to: Double) -> TimeInterval {
        guard let t0 = p.last(where: { $0.along <= from })?.time ?? p.first?.time,
              let t1 = p.first(where: { $0.along >= to })?.time ?? p.last?.time else { return 0 }
        return zip(points, points.dropFirst()).reduce(0) { sum, pair in
            let t = pair.0.timestamp.timeIntervalSinceReferenceDate
            guard t >= t0, t < t1, pair.0.speed < SegmentTuning.standard.stationarySpeed else { return sum }
            return sum + pair.1.timestamp.timeIntervalSince(pair.0.timestamp)
        }
    }

    /// Geglättete Spur ohne Schwünge, alle 10 m ein Punkt.
    struct CenterLine: Sendable {
        private let projection: LocalProjection
        private var line: [(east: Double, north: Double)] = []
        private var along: [Double] = []
        /// Halbe Breite der Glättung in gefahrener Strecke, m: länger als ein weiter Schwung.
        static let smoothing = 60.0

        var length: Double { along[along.count - 1] }

        /// Eine fertige Linie ohne Glättung, z. B. die einer Piste; nil ohne brauchbare Linie.
        init?(along points: [GeoPoint]) {
            guard let first = points.first else { return nil }
            projection = LocalProjection(origin: first)
            for p in points {
                let q = projection.project(p)
                if let last = line.last {
                    let d = hypot(q.east - last.east, q.north - last.north)
                    guard d >= 1 else { continue }
                    along.append(along[along.count - 1] + d)
                } else {
                    along.append(0)
                }
                line.append((east: q.east, north: q.north))
            }
            guard line.count > 5 else { return nil }
        }

        init?(_ points: ArraySlice<TrackPoint>) {
            guard let first = points.first else { return nil }
            projection = LocalProjection(origin: first.coordinate)
            let xy = points.map { projection.project($0.coordinate) }
            var s = [0.0]
            for (a, b) in zip(xy, xy.dropFirst()) { s.append(s.last! + hypot(b.east - a.east, b.north - a.north)) }
            var lo = 0, hi = 0, east = 0.0, north = 0.0
            for i in xy.indices {
                // Am Rand schmaler, damit Anfang und Ende stehen bleiben.
                let w = min(Self.smoothing, s[i], s.last! - s[i])
                while hi < xy.count, s[hi] <= s[i] + w { east += xy[hi].east; north += xy[hi].north; hi += 1 }
                while lo > 0, s[lo - 1] >= s[i] - w { lo -= 1; east += xy[lo].east; north += xy[lo].north }
                while s[lo] < s[i] - w { east -= xy[lo].east; north -= xy[lo].north; lo += 1 }
                while hi - 1 > i, s[hi - 1] > s[i] + w { hi -= 1; east -= xy[hi].east; north -= xy[hi].north }
                let n = Double(hi - lo)
                let p = (east: east / n, north: north / n)
                if let last = line.last {
                    let d = hypot(p.east - last.east, p.north - last.north)
                    guard d >= 10 else { continue }
                    along.append(along.last! + d)
                } else {
                    along.append(0)
                }
                line.append(p)
            }
            guard line.count > 5 else { return nil }
        }

        /// Fortschritt einer Fahrt. Sucht nur in der Nähe der letzten Stelle, damit Kehren und Kreuzungen nicht springen.
        func progress(of points: ArraySlice<TrackPoint>) -> [Progress] {
            var out: [Progress] = []
            var at: Int?
            for p in points {
                let q = projection.project(p.coordinate)
                let range = at.map { max(0, $0 - 5)..<min(line.count - 1, $0 + 30) } ?? 0..<line.count - 1
                var best: (offset: Double, along: Double, i: Int)?
                for i in range {
                    let a = line[i], b = line[i + 1]
                    let dx = b.east - a.east, dy = b.north - a.north, length = along[i + 1] - along[i]
                    let t = max(0, min(1, ((q.east - a.east) * dx + (q.north - a.north) * dy) / (length * length)))
                    let offset = hypot(a.east + t * dx - q.east, a.north + t * dy - q.north)
                    if offset < (best?.offset ?? RunDuel.maxOffset) { best = (offset, along[i] + t * length, i) }
                }
                guard let best else { continue }
                at = best.i
                if out.last.map({ best.along > $0.along + 0.5 }) ?? true {
                    out.append(Progress(along: best.along, time: p.timestamp.timeIntervalSinceReferenceDate, speed: p.speed))
                }
            }
            return out
        }
    }
}

nonisolated extension Segment {
    /// Punkte vom ersten bis zum letzten Teil auf diesem Element (`groupKey`).
    func points(on key: String, of points: [TrackPoint]) -> ArraySlice<TrackPoint>? {
        let parts = (matches ?? []).filter { $0.key == key }
        guard let a = parts.map(\.startIndex).min(), let b = parts.map(\.endIndex).max(), a >= 0, a < b, b < points.count else { return nil }
        return points[a...b]
    }
}
