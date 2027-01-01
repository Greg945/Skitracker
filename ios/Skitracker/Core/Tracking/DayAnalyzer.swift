import Foundation

/// Wertet die Punkte eines Tages aus: Abschnitte erkennen, dann Pisten und Lifte zuordnen.
/// Rein und deterministisch; das Ergebnis wird am Tag zwischengespeichert.
nonisolated struct DayAnalyzer: Sendable {
    /// Bei Änderungen an Erkennung, Zuordnung oder Skigebietsdaten erhöhen: alle Tage werden neu
    /// ausgewertet (die Punkte bleiben unverändert).
    /// 5: Höhe nachträglich geprüft (`VerticalReanalysis`, KORREKTUR2 1.3).
    /// 6: Talfahrten mit einer Kabinenbahn sind Liftfahrten (`DownhillRides`), Autofahrten zum Skigebiet
    /// weder Lift noch Abfahrt.
    /// 7: Bleibt ein Lift unterwegs stehen, ist es eine Liftfahrt (`LiftStops`).
    /// 8: Höhe aus dem GPS vom Geländemodell gestützt, Höhenmeter des Tages aus der geprüften Höhe.
    /// 9: Strecke in GPS-Löchern durch die Luftlinie begrenzt (`GapDistance`).
    /// 16: Höchsttempo des Tages ist das der schnellsten Abfahrt.
    /// 17: Unmögliche Sprünge der GPS-Höhe herausgerechnet (`VerticalReanalysis.withoutJumps`).
    /// 18: Lift bei schlechtem Empfang auch nach kurzer Störung eine Fahrt (`LiftStops`), ungenaue GPS-Höhe beim Anstehen zählt nicht.
    static let version = 18

    var tuning: SegmentTuning = .standard
    /// Liefert das Skigebiet zu den Punkten (oder nil, dann ohne Zuordnung).
    var resortFor: @Sendable ([TrackPoint]) -> Resort? = { _ in nil }
    /// Geländemodell für die Höhe aus dem GPS (nil = ohne).
    var terrain: (any ElevationModel)?

    /// Höhe nachträglich geprüft. Überall diesen Weg nehmen: Ohne Gelände käme für denselben Tag eine andere Höhe heraus.
    func vertical(_ points: [TrackPoint]) -> VerticalReanalysis.Result { VerticalReanalysis.analyze(points, terrain: terrain) }

    struct Result: Sendable {
        var segments: [Segment]
        var resortID: String?
        /// Zeiträume mit Höhe aus dem GPS (Barometer unplausibel oder fehlend)
        var altitudeSpans: [VerticalReanalysis.Span] = []
        /// Höhenmeter des Tages neu, wenn nachträglich Höhen ersetzt wurden (sonst gelten die Live-Werte)
        var correctedElevation: (ascent: Double, descent: Double)?
    }

    /// Gemeldete Höhengenauigkeit, ab der die GPS-Höhe im Warten nicht zählt, m.
    static let poorWaitingAccuracy = 15.0

    /// Höhenmeter aus den Punkten, mit der Hysterese der jeweiligen Höhenquelle. Mit `segments` zählt eine GPS-Höhe schlechter als
    /// `poorWaitingAccuracy` beim Anstehen und in Pausen nicht: Der Ort wandert, und das Stehen sieht nach Bewegung aus.
    static func elevation(of points: [TrackPoint], tuning: SegmentTuning, vertical: VerticalTuning = .standard, segments: [Segment] = [])
        -> (ascent: Double, descent: Double) {
        var waiting = [Bool](repeating: false, count: points.count)
        for s in segments where s.kind == .queue || s.kind == .pause {
            for i in s.startIndex...s.endIndex { waiting[i] = true }
        }
        var counter = ElevationCounter()
        var accuracy: Double?   // Stand-Punkte haben keine eigene
        for (i, p) in points.enumerated() {
            accuracy = p.gpsVerticalAccuracy ?? accuracy
            // Wie live: Im Stand wandert die GPS-Höhe nur, eine Stunde Hütte brächte bis zu 300 m. Echte Änderungen zählen beim nächsten Punkt in Bewegung.
            if p.altitudeSource == .gps, !vertical.isMoving(speed: p.speed) { continue }
            if p.altitudeSource == .gps, waiting[i], (accuracy ?? vertical.unknownVerticalAccuracy) > poorWaitingAccuracy { continue }
            let h = p.altitudeSource == .gps
                ? max(vertical.gpsHysteresis(accuracy: accuracy), tuning.altitudeHysteresis) : tuning.altitudeHysteresis
            counter.add(p.altitude, hysteresis: h)
        }
        return (counter.ascent, counter.descent)
    }

    /// Abschnitte des laufenden Tages. Höhe aus dem GPS wird vorher geglättet wie am Tagesende, sonst teilt ihr
    /// Rauschen Lifte bei gedrosseltem GPS in mehrere.
    static func liveSegments(_ input: [TrackPoint], tuning: SegmentTuning = .standard, downhill: DownhillRides? = nil,
                             stops: LiftStops? = nil) -> [Segment] {
        let points = input.contains { $0.altitudeSource == .gps }
            ? VerticalReanalysis.analyze(input, checksBarometer: false).points : input
        let detected = SegmentDetector.detect(points, tuning: tuning)
        let segments = stops?.apply(to: detected, points: points, tuning: tuning) ?? detected
        return downhill?.apply(to: segments, points: points, tuning: tuning) ?? segments
    }

    /// `input`: gespeicherte Punkte, nicht schon geprüfte. Sonst fällt nicht auf, dass sich die Höhenmeter des Tages ändern.
    func analyze(_ input: [TrackPoint]) -> Result {
        let vertical = vertical(input)
        let points = vertical.points
        var segments = SegmentDetector.detect(points, tuning: tuning)
        func elevation(_ s: [Segment]) -> (ascent: Double, descent: Double)? {
            vertical.corrected ? Self.elevation(of: points, tuning: tuning, segments: s) : nil
        }
        guard let resort = resortFor(points) else {
            segments = LiftStops(lifts: []).apply(to: segments, points: points, tuning: tuning)
            return Result(segments: segments, altitudeSpans: vertical.spans, correctedElevation: elevation(segments))
        }
        segments = Self.excludeTravel(segments, points: points, resort: resort)
        segments = LiftStops(lifts: resort.lifts).apply(to: segments, points: points, tuning: tuning)
        segments = DownhillRides(lifts: resort.lifts).apply(to: segments, points: points, tuning: tuning)
        segments = Self.match(segments, points: points, resort: resort)
        return Result(segments: segments, resortID: resort.id, altitudeSpans: vertical.spans, correctedElevation: elevation(segments))
    }

    /// Was überwiegend außerhalb des Skigebiets liegt, war An- oder Heimreise: keine Abfahrt und kein Lift.
    static func excludeTravel(_ segments: [Segment], points: [TrackPoint], resort: Resort) -> [Segment] {
        segments.map { s in
            guard s.kind == .run || s.kind == .lift else { return s }
            let inside = points[s.startIndex...s.endIndex].count { resort.manifest.contains($0.coordinate) }
            guard inside * 2 < s.pointCount else { return s }
            var s = s
            s.kind = .other
            return s
        }
    }

    /// Ordnet Abfahrten Pisten und Liftfahrten Lifte zu.
    static func match(_ input: [Segment], points: [TrackPoint], resort: Resort) -> [Segment] {
        var segments = input
        let pistes = MapMatcher.pistes(of: resort)
        let lifts = MapMatcher.lifts(of: resort)
        for i in segments.indices {
            let range = segments[i].startIndex...segments[i].endIndex
            switch segments[i].kind {
            case .run: segments[i].matches = pistes.match(points, range: range)
            case .lift: segments[i].matches = lifts.match(points, range: range)
            default: segments[i].matches = nil
            }
            // Zeit und Tempo je Teil, für Bestwerte pro Piste
            segments[i].matches = segments[i].matches?.map { m in
                var m = m
                let lo = max(m.startIndex, 0), hi = min(m.endIndex, points.count - 1)
                guard hi >= lo else { return m }
                m.duration = points[hi].timestamp.timeIntervalSince(points[lo].timestamp)
                m.maxSpeed = hi - lo >= 2
                    ? (lo + 1...hi - 1).map { min(points[$0 - 1].speed, points[$0].speed, points[$0 + 1].speed) }.max()
                    : points[lo...hi].map(\.speed).max()
                return m
            }
        }
        return segments
    }

    /// Zuordnung einer fertigen Abfahrt während der Aufnahme. Gilt nur bis zu diesem Ende: Nach einem kurzen Halt
    /// kann dieselbe Abfahrt weitergehen.
    struct FinishedRun: Equatable, Sendable {
        var end: Date
        var matches: [ElementMatch]
    }

    /// Während der Aufnahme: nur fertige Abfahrten, die noch keine Zuordnung haben. Die laufende bleibt offen
    /// (`matches == nil`), sonst stünde sie nach den ersten Metern auf der falschen Piste.
    static func matchFinishedRuns(_ segments: [Segment], known: [Date: FinishedRun], points: [TrackPoint],
                                  resort: Resort) -> [Date: FinishedRun] {
        let new = segments.dropLast().filter { $0.kind == .run && known[$0.start]?.end != $0.end && $0.endIndex < points.count }
        guard !new.isEmpty else { return known }
        return match(new, points: points, resort: resort).reduce(into: known) { $0[$1.start] = FinishedRun(end: $1.end, matches: $1.matches ?? []) }
    }

    /// Nach einer Korrektur von Hand: nur geänderte Abschnitte neu zuordnen.
    static func rematch(_ edited: [Segment], original: [Segment], points: [TrackPoint], resort: Resort) -> [Segment] {
        guard let last = edited.last, last.endIndex < points.count else { return edited }
        let changed = zip(edited, original).filter { $0.0.kind != $0.1.kind }.map(\.0)
        let matched = match(changed, points: points, resort: resort)
        return edited.map { s in matched.first { $0.startIndex == s.startIndex } ?? s }
    }
}
