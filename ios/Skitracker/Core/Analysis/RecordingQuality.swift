import Foundation

/// Wie gut ein Skitag aufgezeichnet wurde: GPS-Genauigkeit, Messrate, Lücken und woher die Höhe kam.
/// Rechnet nur aus den gespeicherten Trackpunkten, geht also auch für alte Tage.
nonisolated struct RecordingQuality: Hashable, Sendable {
    /// Zeitraum ohne GPS-Punkt.
    struct Gap: Hashable, Sendable, Identifiable {
        var start: Date
        var end: Date
        /// Luftlinie zwischen dem Punkt davor und danach, m.
        var distance: Double
        var kind: SegmentKind
        var id: Date { start }
        var duration: TimeInterval { end.timeIntervalSince(start) }
    }

    /// Verteilung einer Messgröße.
    struct Spread: Hashable, Sendable {
        var median: Double
        var p95: Double
        var worst: Double

        init?(_ values: [Double]) {
            guard !values.isEmpty else { return nil }
            let s = values.sorted()
            median = s[s.count / 2]
            p95 = s[min(s.count - 1, Int(Double(s.count) * 0.95))]
            worst = s[s.count - 1]
        }
    }

    /// Zeit je Tempo-Stufe von 10 km/h, nur Abfahrten.
    struct SpeedBin: Hashable, Sendable, Identifiable {
        var from: Int
        var seconds: TimeInterval
        var id: Int { from }
    }

    private(set) var fixes = 0
    /// Stand-Punkte der Engine ohne neue GPS-Messung.
    private(set) var heldPoints = 0
    private(set) var horizontal: Spread?
    private(set) var vertical: Spread?
    /// Anteil der Punkte mit Höhe aus dem GPS statt vom Barometer, 0…1 (nil bei alten Tagen ohne Angabe).
    private(set) var gpsAltitudeShare: Double?
    /// Üblicher Abstand zweier Punkte in Abfahrten, s.
    private(set) var runInterval: Spread?
    /// Anteil der Abfahrtszeit, für den höchstens `coveredInterval` s bis zum nächsten Punkt vergehen, 0…1.
    private(set) var runCoverage: Double?
    private(set) var gaps: [Gap] = []
    private(set) var speedBins: [SpeedBin] = []

    static let coveredInterval: TimeInterval = 3
    /// Ab dieser Dauer ist es eine Lücke: in Abfahrten strenger, im Lift und in Pausen ist das GPS absichtlich gedrosselt.
    static let gapInRun: TimeInterval = 10
    static let gapElsewhere: TimeInterval = 180

    init(points: [TrackPoint], segments: [Segment]) {
        let measured = points.filter { !Self.isHeld($0) }
        fixes = measured.count
        heldPoints = points.count - measured.count
        horizontal = Spread(measured.map(\.horizontalAccuracy))
        vertical = Spread(measured.compactMap(\.gpsVerticalAccuracy))
        let sources = points.compactMap(\.altitudeSource)
        if !sources.isEmpty { gpsAltitudeShare = Double(sources.count { $0 == .gps }) / Double(sources.count) }

        var intervals: [Double] = []
        var covered = 0.0, total = 0.0
        var bins: [Int: TimeInterval] = [:]
        for s in segments where s.startIndex <= s.endIndex && s.endIndex < points.count {
            let isRun = s.kind == .run
            // Der Schritt zum nächsten Abschnitt gehört noch zu diesem.
            for i in s.startIndex..<min(s.endIndex + 1, points.count - 1) {
                let a = points[i], b = points[i + 1]
                let dt = b.timestamp.timeIntervalSince(a.timestamp)
                guard dt > 0 else { continue }
                if isRun {
                    intervals.append(dt)
                    total += dt
                    if dt <= Self.coveredInterval { covered += dt }
                    if dt <= Self.gapInRun { bins[Int(a.speed * 3.6 / 10) * 10, default: 0] += dt }
                }
                if dt >= (isRun ? Self.gapInRun : Self.gapElsewhere) {
                    gaps.append(Gap(start: a.timestamp, end: b.timestamp, distance: GeoMath.distance(a.coordinate, b.coordinate), kind: s.kind))
                }
            }
        }
        runInterval = Spread(intervals)
        runCoverage = total > 0 ? covered / total : nil
        if let top = bins.keys.max() { speedBins = stride(from: 0, through: top, by: 10).map { SpeedBin(from: $0, seconds: bins[$0] ?? 0) } }
    }

    /// Stand-Punkte tragen eine Höhenquelle, aber keine eigene GPS-Höhe.
    static func isHeld(_ p: TrackPoint) -> Bool { p.speed == 0 && p.gpsAltitude == nil && p.altitudeSource != nil }

    enum Rating: String, Sendable { case good, fair, poor }

    /// Gesamturteil: gut heißt, Tempo und Pistenzuordnung sind verlässlich.
    var rating: Rating? {
        guard let h = horizontal else { return nil }
        let coverage = runCoverage ?? 1
        if h.median <= 8, coverage >= 0.95 { return .good }
        return h.median <= 15 && coverage >= 0.8 ? .fair : .poor
    }
}
