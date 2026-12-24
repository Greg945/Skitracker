import Foundation

/// Wie weit es im Lift noch bis zur Station ist. Gerechnet aus dem eigenen Fortschritt auf der Trasse, nicht aus der
/// Fahrzeit laut Plan: So stimmt es auch, wenn der Lift langsamer läuft.
nonisolated struct LiftProgress: Sendable {
    struct Status: Equatable, Sendable {
        /// `Lift.groupKey`
        var key: String
        /// Anteil der Strecke bis zur Station, 0–1.
        var fraction: Double
        /// Strecke bis zur Station, m.
        var distance: Double
        /// Zeit bis zur Station beim Tempo der letzten Minute, s.
        var remaining: TimeInterval
        /// Die Bahn fährt danach weiter (Sektion I einer Bahn mit zwei Sektionen).
        var endsAtMiddleStation: Bool
    }

    struct Tuning: Sendable {
        var maxOffset: Double = 40
        /// Bei ungenaueren Orten (m) darf man um den Unterschied weiter weg sein, höchstens um den zweiten Wert, m.
        var goodAccuracy: Double = 15
        var maxExtraOffset: Double = 30
        /// Liegt die ganze Liftfahrt im Mittel weiter von einer Bahn weg, m, ist es die daneben.
        var maxRideOffset: Double = 60
        /// Tempo über diesen Zeitraum, s.
        var window: TimeInterval = 90
        var minWindow: TimeInterval = 20
        /// So weit streut der Ort beim Anstehen, m. Die Fahrt beginnt beim letzten Punkt darunter.
        var startMargin: Double = 20
        /// So weit muss man in der Zeit gekommen sein, m.
        var minProgress: Double = 40
        /// Langsamer steht der Lift, m/s. Dann lässt sich nichts vorhersagen.
        var minSpeed: Double = 0.8
        /// So schnell muss man mindestens sein, solange die Erkennung die Fahrt noch für Gehen hält, m/s.
        var minBoardingSpeed: Double = 1.8
        /// Weiter weg zählt beim Vergleich zweier Trassen nicht schlechter, m.
        var maxComparedOffset: Double = 100
        /// Sektionen einer Bahn schließen so nah aneinander an, m.
        var sectionGap: Double = 200

        static let standard = Tuning()
    }

    private let lines: [(line: LiftLine, endsAtMiddleStation: Bool)]
    let tuning: Tuning

    init(lifts: [Lift], tuning: Tuning = .standard) {
        self.tuning = tuning
        lines = lifts.compactMap { lift in
            guard let line = LiftLine(lift), let end = lift.line.last else { return nil }
            let continues = lifts.contains { other in
                guard other.id != lift.id, other.groupKey == lift.groupKey, let start = other.line.first, let top = other.line.last else { return false }
                return GeoMath.distance(start, end) <= tuning.sectionGap && GeoMath.distance(top, end) > tuning.sectionGap
            }
            return (line, continues)
        }
    }

    /// Stand während der Aufzeichnung. `segments`: Abschnitte dieser Punkte bis jetzt. Kurz nach dem Einsteigen gilt die Fahrt dort noch als Gehen.
    func status(_ points: [TrackPoint], segments: [Segment]) -> Status? {
        guard let current = segments.last, current.kind == .lift || current.kind == .walk, current.startIndex < points.count else { return nil }
        let recent = points.suffix(200)
        return status(recent, ride: points[current.startIndex...], minSpeed: current.kind == .walk ? tuning.minBoardingSpeed : tuning.minSpeed)
    }

    /// Stand beim letzten Punkt; nil, wenn man an keiner Trasse entlang nach oben fährt. `ride`: die ganze Fahrt bis jetzt. Laufen zwei Bahnen
    /// nebeneinander (A1 und A3 ab der Mittelstation), entscheidet sie, mit welcher man unten eingestiegen ist.
    func status(_ points: some BidirectionalCollection<TrackPoint>, ride: ArraySlice<TrackPoint> = [], minSpeed: Double? = nil) -> Status? {
        guard let last = points.last else { return nil }
        let recent = Array(points.reversed().prefix { last.timestamp.timeIntervalSince($0.timestamp) <= tuning.window }.reversed())
        guard let first = recent.first, last.timestamp.timeIntervalSince(first.timestamp) >= tuning.minWindow else { return nil }
        var found: [(offset: Double, status: Status)] = []
        for (line, middle) in lines {
            guard let now = line.position(of: last.coordinate), now.offset <= limit(last) else { continue }
            // Ab dem ersten Punkt an der Trasse, sonst zählt der Weg zum Lift mit
            let on = recent.compactMap { p in
                line.position(of: p.coordinate).flatMap { $0.offset <= limit(p) ? (time: p.timestamp, offset: $0.offset, along: $0.along) : nil }
            }
            // und erst ab dem Losfahren, sonst zählt das Anstehen mit
            guard let lowest = on.map(\.along).min(), let start = on.last(where: { $0.along <= lowest + tuning.startMargin }) else { continue }
            let time = last.timestamp.timeIntervalSince(start.time), progress = now.along - start.along
            guard time >= tuning.minWindow, progress >= tuning.minProgress, progress / time >= minSpeed ?? tuning.minSpeed else { continue }
            let offset = on.map(\.offset).reduce(0, +) / Double(on.count)
            let left = max(line.length - now.along, 0)
            found.append((offset, Status(key: line.key, fraction: min(now.along / line.length, 1), distance: left,
                                   remaining: left / (progress / time), endsAtMiddleStation: middle)))
        }
        guard !ride.isEmpty else { return found.min { $0.offset < $1.offset }?.status }
        let whole = Dictionary(uniqueKeysWithValues: Set(found.map(\.status.key)).map { ($0, meanOffset(of: ride, to: $0)) })
        return found.filter { whole[$0.status.key]! <= tuning.maxRideOffset }
            .min { (whole[$0.status.key]!, $0.offset) < (whole[$1.status.key]!, $1.offset) }?.status
    }

    private func limit(_ p: TrackPoint) -> Double {
        tuning.maxOffset + min(max(0, p.horizontalAccuracy - tuning.goodAccuracy), tuning.maxExtraOffset)
    }

    /// Mittlerer Abstand der Fahrt zu allen Sektionen dieser Bahn, m. Höchstens rund 60 Punkte genügen.
    private func meanOffset(of ride: ArraySlice<TrackPoint>, to key: String) -> Double {
        let own = lines.filter { $0.line.key == key }.map(\.line)
        let sample = stride(from: ride.startIndex, to: ride.endIndex, by: max(1, ride.count / 60)).map { ride[$0].coordinate }
        return sample.map { c in min(own.compactMap { $0.position(of: c)?.offset }.min() ?? .infinity, tuning.maxComparedOffset) }.reduce(0, +) / Double(sample.count)
    }
}
