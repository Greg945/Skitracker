import Foundation

/// Einstellungen der Abschnitts-Erkennung. Werte sind mit den Replays in
/// `Resources/Replays` abgestimmt (SegmentGoldenTests).
nonisolated struct SegmentTuning: Codable, Hashable, Sendable {
    /// Halbe Fensterbreite für die Steig-/Sinkrate, s.
    var verticalWindow: TimeInterval = 10
    /// Darunter gilt man als stehend, m/s.
    var stationarySpeed: Double = 1.0
    /// Ab dieser Steigrate ist es (vermutlich) ein Lift, m/s.
    var liftClimbRate: Double = 0.3
    /// Ab dieser Sinkrate ist es (vermutlich) eine Abfahrt, m/s.
    var runSinkRate: Double = 0.3
    /// Ab diesem Tempo ist flaches Fahren (Ziehweg) Teil einer Abfahrt statt Gehen, m/s.
    var flatRunSpeed: Double = 3.0
    /// Kürzere Abschnitte gehen im Nachbarn auf, s.
    var minSegmentDuration: TimeInterval = 15
    /// Stopps, Gehen oder kurze Anstiege bis zu dieser Länge unterbrechen eine Abfahrt nicht, s.
    var maxRunInterruption: TimeInterval = 120
    /// Ein Lift muss mindestens so viel steigen und so lange dauern.
    var minLiftAscent: Double = 50
    var minLiftDuration: TimeInterval = 60
    /// Schneller (m/s, über 3 Punkte gehalten) fährt keine Bahn: Dann war es ein Auto oder der Skibus.
    var maxLiftSpeed: Double = 15
    /// Eine Abfahrt braucht mindestens so viel Gefälle und Tempo, sonst ist es nur ein Rutscher.
    var minRunDescent: Double = 30
    var minRunMaxSpeed: Double = 4
    /// Längere Pausen vor einem Lift sind keine Wartezeit mehr, sondern z. B. Mittagessen, s.
    var maxQueueDuration: TimeInterval = 20 * 60
    /// Eine Schlange rückt in Schritten vor: So weit weg vom Einstieg gehört Stehen und Aufrücken noch dazu, m,
    var queueRadius: Double = 120
    /// so lange steht sie dabei höchstens am Stück, s (länger ist es die Hütte daneben), und so weit rückt sie höchstens auf, m.
    var maxQueueStop: TimeInterval = 4 * 60
    var maxQueueStep: Double = 60
    /// Für Strecke und Höhenmeter je Abschnitt (wie in der Engine).
    var altitudeHysteresis: Double = 2
    var maxGapForDistance: TimeInterval = 120

    static let standard = SegmentTuning()
}

/// Teilt die Punkte eines Tages in Abfahrten, Liftfahrten, Pausen, Anstehen und Gehen.
///
/// Rein und deterministisch: gleiche Punkte ergeben immer gleiche Abschnitte. Deshalb werden
/// Abschnitte nur als Zwischenspeicher abgelegt und bei einer neuen `version` neu berechnet.
///
/// Ablauf:
/// 1. Jeder Punkt bekommt eine Rohart aus Tempo und Steig-/Sinkrate (Barometer-Höhe).
/// 2. Gleiche Rohwerte hintereinander werden zu Abschnitten.
/// 3. Nachbearbeitung: Kleinstabschnitte auflösen, kurze Unterbrechungen in Abfahrten
///    überbrücken, zu kleine Lifte und Phantom-Abfahrten umdeuten, Pause vor Lift = Anstehen.
nonisolated enum SegmentDetector {
    /// Bei Änderungen am Verfahren erhöhen: gespeicherte Abschnitte werden dann neu berechnet.
    /// 2: Steigrate auch bei dünnen Punkten (gedrosseltes GPS) aus den Nachbarpunkten.
    /// 3: Autofahrt bergauf ist keine Liftfahrt.
    /// 4: Eine Schlange, die in Schritten vorrückt, ist ein einziges Anstehen.
    static let version = 4

    static func detect(_ points: [TrackPoint], tuning: SegmentTuning = .standard) -> [Segment] {
        guard points.count >= 2 else { return [] }
        let labels = rawLabels(points, tuning: tuning)

        var segs: [Segment] = []
        var start = 0
        for i in 1...points.count where i == points.count || labels[i] != labels[start] {
            segs.append(makeSegment(labels[start], points, start, i - 1, tuning))
            start = i
        }

        segs = absorbTiny(segs, points, tuning)
        segs = relabelImplausible(segs, tuning)
        segs = merge(segs, points, tuning)
        segs = bridgeRunInterruptions(segs, points, tuning)
        segs = relabelImplausible(segs, tuning)
        segs = merge(segs, points, tuning)
        // Pause direkt vor einem Lift ist Anstehen (außer sie ist sehr lang).
        for i in segs.indices.dropLast() where segs[i].kind == .pause && segs[i + 1].kind == .lift
            && segs[i].duration <= tuning.maxQueueDuration {
            segs[i].kind = .queue
        }
        return joinMovingQueues(segs, points, tuning)
    }

    /// Stehen, ein Stück aufrücken, wieder stehen: Vor einem Lift ist das zusammen ein Anstehen. Beginnt immer mit Stehen, der Weg zur Schlange
    /// gehört nicht dazu.
    private static func joinMovingQueues(_ input: [Segment], _ p: [TrackPoint], _ tuning: SegmentTuning) -> [Segment] {
        var segs = input
        var i = segs.count - 1
        while i > 0 {
            defer { i -= 1 }
            guard segs[i].kind == .lift else { continue }
            let boarding = p[segs[i].startIndex].coordinate, end = p[segs[i].startIndex].timestamp
            var first: Int?
            var k = i - 1
            while k >= 0, end.timeIntervalSince(segs[k].start) <= tuning.maxQueueDuration {
                let s = segs[k]
                let fits = switch s.kind {
                case .queue: true
                case .pause: s.duration <= tuning.maxQueueStop
                case .walk: s.distance <= tuning.maxQueueStep
                default: false
                }
                guard fits, s.kind == .queue || p[s.startIndex...s.endIndex].allSatisfy({ GeoMath.distance($0.coordinate, boarding) <= tuning.queueRadius })
                else { break }
                if s.kind != .walk { first = k }
                k -= 1
            }
            guard let first, first < i - 1 else { continue }
            segs.replaceSubrange(first..<i, with: [makeSegment(.queue, p, segs[first].startIndex, segs[i - 1].endIndex, tuning)])
            i = first
        }
        return segs
    }

    // MARK: 1. Rohart je Punkt

    private static func rawLabels(_ p: [TrackPoint], tuning: SegmentTuning) -> [SegmentKind] {
        var labels = [SegmentKind](repeating: .other, count: p.count)
        var lo = 0, hi = 0
        for i in p.indices {
            let t = p[i].timestamp
            while p[lo].timestamp < t.addingTimeInterval(-tuning.verticalWindow) { lo += 1 }
            while hi + 1 < p.count, p[hi + 1].timestamp <= t.addingTimeInterval(tuning.verticalWindow) { hi += 1 }
            // Gedrosseltes GPS (Lift, Akku-Sparer): weniger als ein Punkt je Fenster. Dann mindestens
            // die Nachbarpunkte nehmen, sonst ist die Steigrate 0 und ein Lift wird nicht erkannt.
            let a = min(lo, max(i - 1, 0)), b = max(hi, min(i + 1, p.count - 1))
            let dt = p[b].timestamp.timeIntervalSince(p[a].timestamp)
            let vz = dt > 0 ? (p[b].altitude - p[a].altitude) / dt : 0
            let v = p[i].speed

            if vz > tuning.liftClimbRate && v >= tuning.stationarySpeed {
                labels[i] = .lift
            } else if v < tuning.stationarySpeed {
                labels[i] = .pause
            } else if vz < -tuning.runSinkRate || v >= tuning.flatRunSpeed {
                labels[i] = .run
            } else {
                labels[i] = .walk
            }
        }
        return labels
    }

    // MARK: 3. Nachbearbeitung

    /// Abschnitte unter `minSegmentDuration` gehen im längeren Nachbarn auf, die kürzesten zuerst.
    /// Bis zum Schluss nur mit Art und Grenzen: An einem langen Tag gibt es Hunderte davon, und die Statistik nach jedem neu
    /// zu rechnen, dauerte mit jeder Stunde länger.
    private static func absorbTiny(_ input: [Segment], _ p: [TrackPoint], _ tuning: SegmentTuning) -> [Segment] {
        struct Part { var kind: SegmentKind; var first: Int; var last: Int; var original: Int? }
        var parts = input.indices.map { Part(kind: input[$0].kind, first: input[$0].startIndex, last: input[$0].endIndex, original: $0) }
        let times = p.map(\.timestamp.timeIntervalSinceReferenceDate)
        func duration(_ s: Part) -> TimeInterval { times[s.last] - times[s.first] }
        // Dauer bis zum nächsten Abschnitt: bei gedrosseltem GPS liegen Punkte weit auseinander, die
        // Zeit vom ersten bis letzten Punkt eines Abschnitts unterschätzt ihn dann stark.
        func shortest() -> Int? {
            var best: Int?, length = tuning.minSegmentDuration
            for i in parts.indices {
                let span = i + 1 < parts.count ? times[parts[i + 1].first] - times[parts[i].first] : duration(parts[i])
                if span < length { best = i; length = span }
            }
            return best
        }
        while parts.count > 1, let i = shortest() {
            let prev = i > 0 ? parts[i - 1] : nil
            let next = i + 1 < parts.count ? parts[i + 1] : nil
            let kind: SegmentKind
            if let prev, let next {
                kind = prev.kind == next.kind || duration(prev) >= duration(next) ? prev.kind : next.kind
            } else {
                kind = (prev ?? next)!.kind
            }
            // Mit jedem Nachbarn gleicher Art verschmelzen
            var joined = Part(kind: kind, first: parts[i].first, last: parts[i].last, original: nil)
            var range = i...i
            if let next, next.kind == kind { joined.last = next.last; range = i...(i + 1) }
            if let prev, prev.kind == kind { joined.first = prev.first; range = (i - 1)...range.upperBound }
            parts.replaceSubrange(range, with: [joined])
        }
        return parts.map { part in part.original.map { input[$0] } ?? makeSegment(part.kind, p, part.first, part.last, tuning) }
    }

    /// Abfahrt – kurze Unterbrechung – Abfahrt wird eine Abfahrt (Stopp, Ziehweg, Gegenhang).
    private static func bridgeRunInterruptions(_ input: [Segment], _ p: [TrackPoint], _ tuning: SegmentTuning) -> [Segment] {
        var segs = input
        var i = 1
        while i + 1 < segs.count {
            // Eine Unterbrechung kann aus mehreren kurzen Abschnitten bestehen (Gehen + Stehen),
            // vor allem bei gedrosseltem GPS. Gemessen wird bis zum Beginn der nächsten Abfahrt.
            guard segs[i - 1].kind == .run, segs[i].kind != .run,
                  let next = segs[i...].firstIndex(where: { $0.kind == .run }),
                  segs[next].start.timeIntervalSince(segs[i].start) <= tuning.maxRunInterruption,
                  segs[i..<next].allSatisfy({ $0.kind != .lift || $0.ascent < tuning.minLiftAscent }) else {
                i += 1
                continue
            }
            for k in i..<next { segs[k].kind = .run }
            segs = merge(segs, p, tuning)
            i = max(1, i - 1)
        }
        return segs
    }

    /// Zu kleine Lifte und Phantom-Abfahrten bekommen eine passendere Art.
    private static func relabelImplausible(_ input: [Segment], _ tuning: SegmentTuning) -> [Segment] {
        input.map { s in
            var s = s
            switch s.kind {
            case .lift where s.maxSpeed > tuning.maxLiftSpeed:
                s.kind = .other
            case .lift where s.ascent < tuning.minLiftAscent || s.duration < tuning.minLiftDuration:
                s.kind = .walk
            case .run where s.descent < tuning.minRunDescent || s.maxSpeed < tuning.minRunMaxSpeed:
                s.kind = s.maxSpeed < tuning.stationarySpeed ? .pause : .walk
            default: break
            }
            return s
        }
    }

    /// Fasst gleiche Arten direkt hintereinander zusammen und berechnet die Statistik neu.
    private static func merge(_ segs: [Segment], _ p: [TrackPoint], _ tuning: SegmentTuning) -> [Segment] {
        var out: [Segment] = []
        for s in segs {
            if let last = out.last, last.kind == s.kind {
                out[out.count - 1] = makeSegment(s.kind, p, last.startIndex, s.endIndex, tuning)
            } else {
                out.append(s)
            }
        }
        return out
    }

    // MARK: Statistik

    static func makeSegment(_ kind: SegmentKind, _ p: [TrackPoint], _ a: Int, _ b: Int,
                            _ tuning: SegmentTuning) -> Segment {
        var s = Segment(kind: kind, start: p[a].timestamp, end: p[b].timestamp, startIndex: a, endIndex: b,
                        startAltitude: p[a].altitude, endAltitude: p[b].altitude)
        var elevation = ElevationCounter()
        var window: [Double] = []
        var check = DistanceCheck()
        for i in a...b {
            elevation.add(p[i].altitude, hysteresis: tuning.altitudeHysteresis)
            window.append(p[i].speed)
            if window.count > 3 { window.removeFirst() }
            if window.count == 3 { s.maxSpeed = max(s.maxSpeed, window.min()!) }
            var step = 0.0
            if i > a {
                let dt = p[i].timestamp.timeIntervalSince(p[i - 1].timestamp)
                let v0 = p[i - 1].speed, v1 = p[i].speed
                if dt > GapDistance.shortStep { check.reset() }
                if dt > 0, v1 >= tuning.stationarySpeed || v0 >= tuning.stationarySpeed {
                    if dt <= GapDistance.shortStep {
                        step = (v0 + v1) / 2 * dt
                    } else {
                        let straight = GeoMath.distance(p[i - 1].coordinate, p[i].coordinate)
                        step = dt <= tuning.maxGapForDistance
                            ? GapDistance.limited(driven: (v0 + v1) / 2 * dt, straight: straight, duration: dt)
                            : GapDistance.afterLongGap(straight: straight, duration: dt)
                    }
                }
            }
            s.distance += step + check.add(time: p[i].timestamp, coordinate: p[i].coordinate, accuracy: p[i].horizontalAccuracy, step: step)
        }
        if b - a + 1 < 3 { s.maxSpeed = p[a...b].map(\.speed).min() ?? 0 }
        s.ascent = elevation.ascent
        s.descent = elevation.descent
        return s
    }
}
