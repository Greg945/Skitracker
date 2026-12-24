import Foundation

/// Korrekturen an einem gespeicherten Skitag. Die Trackpunkte bleiben unverändert gespeichert, die
/// Korrekturen liegen daneben und lassen sich jederzeit zurücknehmen.
nonisolated struct DayEdits: Codable, Hashable, Sendable {
    /// Alles davor bzw. danach zählt nicht zum Tag (z. B. die Heimfahrt im Auto).
    var trimStart: Date?
    var trimEnd: Date?
    /// Von Hand geänderte Abschnitte.
    var kinds: [KindChange] = []
    /// Höhe nur aus dem GPS, als hätte es kein Barometer gegeben (nil = nein; fehlt in Backups vor iOS 4.5).
    var gpsAltitudeOnly: Bool?
    /// Werte des Tages vor der ersten Korrektur, zum Zurücknehmen.
    var original: Totals?

    struct KindChange: Codable, Hashable, Sendable {
        var start: Date
        var end: Date
        var kind: SegmentKind
    }

    /// Kennzahlen eines Tages, wie sie am `SkiDayRecord` stehen.
    struct Totals: Codable, Hashable, Sendable {
        var startDate: Date
        var endDate: Date?
        var distance: Double
        var movingTime: Double
        var maxSpeed: Double
        var ascent: Double
        var descent: Double
        var maxAltitude: Double?
        var minAltitude: Double?
    }

    var isEmpty: Bool { trimStart == nil && trimEnd == nil && kinds.isEmpty && !usesGPSAltitudeOnly }
    var isTrimmed: Bool { trimStart != nil || trimEnd != nil }

    var usesGPSAltitudeOnly: Bool { gpsAltitudeOnly ?? false }

    /// Punkte so, wie sie nach den Korrekturen zählen. Danach `VerticalReanalysis` anwenden.
    func adjust(_ points: [TrackPoint]) -> [TrackPoint] { trim(applyAltitudeSource(points)) }

    /// Ohne Barometer: Alle Punkte gelten als GPS-Höhe, die `VerticalReanalysis` rechnet sie dann aus den gespeicherten
    /// GPS-Höhen neu. Hat der Tag zu wenige davon (ältere Aufzeichnungen), bleibt er, wie er ist.
    func applyAltitudeSource(_ points: [TrackPoint]) -> [TrackPoint] {
        guard usesGPSAltitudeOnly, Self.hasGPSAltitude(points) else { return points }
        return points.map { var p = $0; p.altitudeSource = .gps; return p }
    }

    static func hasGPSAltitude(_ points: [TrackPoint], tuning: VerticalTuning = .standard) -> Bool {
        points.count { $0.gpsAltitude != nil && tuning.usableAccuracy(verticalAccuracy: $0.gpsVerticalAccuracy) != nil } >= tuning.referenceFixes
    }

    func trim(_ points: [TrackPoint]) -> [TrackPoint] {
        guard isTrimmed else { return points }
        return points.filter { p in
            (trimStart.map { p.timestamp >= $0 } ?? true) && (trimEnd.map { p.timestamp <= $0 } ?? true)
        }
    }

    /// Art eines Abschnitts ändern; eine frühere Änderung am selben Stück wird ersetzt.
    mutating func setKind(_ kind: SegmentKind, from start: Date, to end: Date) {
        kinds.removeAll { $0.start < end && $0.end > start }
        kinds.append(KindChange(start: start, end: end, kind: kind))
        kinds.sort { $0.start < $1.start }
    }

    /// Von Hand gewählte Arten auf die erkannten Abschnitte legen (mehr als die Hälfte muss überlappen).
    func apply(to segments: [Segment]) -> [Segment] {
        guard !kinds.isEmpty else { return segments }
        return segments.map { s in
            guard let change = kinds.first(where: { c in
                let overlap = min(c.end, s.end).timeIntervalSince(max(c.start, s.start))
                return overlap > 0.5 * max(s.duration, 1)
            }) else { return s }
            var s = s
            s.kind = change.kind
            return s
        }
    }

    /// Tageswerte neu aus den übrigen Punkten.
    static func totals(of points: [TrackPoint], tuning: SegmentTuning, end: Date?) -> Totals? {
        guard let first = points.first, let last = points.last, points.count >= 2 else { return nil }
        let all = SegmentDetector.makeSegment(.other, points, 0, points.count - 1, tuning)
        var moving = 0.0, inGaps = 0.0, gapTime = 0.0
        for (a, b) in zip(points, points.dropFirst()) {
            let dt = b.timestamp.timeIntervalSince(a.timestamp)
            if dt > 0, dt <= tuning.maxGapForDistance, b.speed >= tuning.stationarySpeed { moving += dt }
            if dt > tuning.maxGapForDistance, max(a.speed, b.speed) >= tuning.stationarySpeed {
                let way = GapDistance.afterLongGap(straight: GeoMath.distance(a.coordinate, b.coordinate), duration: dt)
                if way > 0 { inGaps += way; gapTime += dt }
            }
        }
        if inGaps > 0 {
            moving += GapDistance.movingTime(for: inGaps, duration: gapTime, average: moving > 0 ? (all.distance - inGaps) / moving : 0)
        }
        let elevation = DayAnalyzer.elevation(of: points, tuning: tuning)
        let altitudes = points.map(\.altitude)
        return Totals(startDate: first.timestamp, endDate: end ?? last.timestamp, distance: all.distance, movingTime: moving,
                      maxSpeed: all.maxSpeed, ascent: elevation.ascent, descent: elevation.descent,
                      maxAltitude: altitudes.max(), minAltitude: altitudes.min())
    }

    /// Vorschlag für das Ende: Fährt man nach dem letzten Lift bzw. der letzten Abfahrt noch schnell weiter
    /// und verlässt dabei das Skigebiet, war das wohl das Auto oder der Bus.
    static func suggestedEnd(points: [TrackPoint], segments: [Segment], isInside: (GeoPoint) -> Bool) -> Date? {
        guard let left = points.lastIndex(where: { isInside($0.coordinate) }), left < points.count - 1 else { return nil }
        let after = points[(left + 1)...]
        guard let first = after.first, let last = after.last,
              last.timestamp.timeIntervalSince(first.timestamp) > 120, after.contains(where: { $0.speed > 8 }) else { return nil }
        // Zurück bis zum Ende der letzten Fahrt im Gebiet
        let ride = segments.last { ($0.kind == .run || $0.kind == .lift) && $0.endIndex <= left }
        return ride?.end ?? points[left].timestamp
    }
}
