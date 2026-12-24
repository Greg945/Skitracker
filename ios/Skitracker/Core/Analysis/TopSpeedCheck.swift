import Foundation

/// Gegenprobe für die Spitze einer Abfahrt: Das Tempo misst der GPS-Empfänger über die Frequenzverschiebung (Doppler), die Orte über
/// die Laufzeit der Signale. Passen in den Sekunden um die Spitze beide zusammen, war sie sehr wahrscheinlich echt. Rechnet nur aus
/// gespeicherten Punkten. Grenze: In den Replays fallen Ausreißer von 30 km/h über 3 s immer auf, von 20 km/h meist, darunter kaum.
nonisolated struct TopSpeedCheck: Hashable, Sendable, Identifiable {
    struct Tuning: Sendable {
        /// Halbe Breite des Fensters, s. Kürzer überwiegt das Rauschen der Orte, länger verschwindet ein Ausreißer im Mittel.
        var halfWindow: TimeInterval = 3
        /// So viele Punkte braucht das Fenster.
        var minPoints = 5
        /// Größter Abstand zweier Punkte darin, s.
        var maxStep: TimeInterval = 2.5
        /// Abweichung, die immer erlaubt ist, m/s (in den Replays höchstens 1,3).
        var tolerance = 2.2
        /// Bei ungenauem GPS mehr: Genauigkeit (m) geteilt durch diese Zeit (s).
        var accuracyTime = 4.0
    }

    enum Verdict: String, Sendable {
        /// Beide Messungen passen zusammen.
        case confirmed
        /// Das Tempo liegt deutlich über dem, was die Orte hergeben.
        case tooFast
        /// Die Orte springen: Das Tempo ist eher richtig als die Strecke.
        case tooSlow
        /// Zu wenige Punkte um die Spitze.
        case unknown
    }

    /// Nummer der Abfahrt am Tag, ab 1.
    var number: Int
    var topSpeed: Double
    var time: Date?
    /// Mittleres Tempo im Fenster nach Doppler und nach den Orten, m/s.
    var doppler: Double?
    var positions: Double?
    var verdict: Verdict
    var id: Int { number }

    static func all(points: [TrackPoint], segments: [Segment], tuning: Tuning = Tuning()) -> [TopSpeedCheck] {
        segments.filter { $0.kind == .run }.enumerated().map { i, run in check(run, number: i + 1, points: points, tuning: tuning) }
    }

    static func check(_ run: Segment, number: Int, points: [TrackPoint], tuning: Tuning = Tuning()) -> TopSpeedCheck {
        var out = TopSpeedCheck(number: number, topSpeed: run.maxSpeed, verdict: .unknown)
        guard run.startIndex >= 0, run.startIndex <= run.endIndex, run.endIndex < points.count,
              let top = SpeedHeatmap.index(ofTopSpeed: run.maxSpeed, in: Array(points[run.startIndex...run.endIndex])) else { return out }
        let center = run.startIndex + top, time = points[center].timestamp
        out.time = time
        var a = center, b = center
        while a > 0, time.timeIntervalSince(points[a - 1].timestamp) <= tuning.halfWindow { a -= 1 }
        while b < points.count - 1, points[b + 1].timestamp.timeIntervalSince(time) <= tuning.halfWindow { b += 1 }
        guard b - a + 1 >= tuning.minPoints else { return out }
        var way = 0.0, driven = 0.0
        for i in a..<b {
            let dt = points[i + 1].timestamp.timeIntervalSince(points[i].timestamp)
            guard dt <= tuning.maxStep else { return out }
            way += GeoMath.distance(points[i].coordinate, points[i + 1].coordinate)
            driven += (points[i].speed + points[i + 1].speed) / 2 * dt
        }
        let duration = points[b].timestamp.timeIntervalSince(points[a].timestamp)
        guard duration > 0 else { return out }
        let doppler = driven / duration, positions = way / duration
        let accuracy = points[a...b].map(\.horizontalAccuracy).sorted()[(b - a + 1) / 2]
        let allowed = max(tuning.tolerance, accuracy / tuning.accuracyTime)
        out.doppler = doppler
        out.positions = positions
        out.verdict = doppler - positions > allowed ? .tooFast : positions - doppler > allowed ? .tooSlow : .confirmed
        return out
    }
}
