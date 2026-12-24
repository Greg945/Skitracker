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
        /// Tempo über diesen Zeitraum, s.
        var window: TimeInterval = 90
        var minWindow: TimeInterval = 20
        /// So weit streut der Ort beim Anstehen, m. Die Fahrt beginnt beim letzten Punkt darunter.
        var startMargin: Double = 20
        /// So weit muss man in der Zeit gekommen sein, m.
        var minProgress: Double = 40
        /// Langsamer steht der Lift, m/s. Dann lässt sich nichts vorhersagen.
        var minSpeed: Double = 0.8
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

    /// Stand beim letzten Punkt; nil, wenn man an keiner Trasse entlang nach oben fährt.
    func status(_ points: some BidirectionalCollection<TrackPoint>) -> Status? {
        guard let last = points.last else { return nil }
        let recent = Array(points.reversed().prefix { last.timestamp.timeIntervalSince($0.timestamp) <= tuning.window }.reversed())
        guard let first = recent.first, last.timestamp.timeIntervalSince(first.timestamp) >= tuning.minWindow else { return nil }
        var best: (offset: Double, status: Status)?
        for (line, middle) in lines {
            guard let now = line.position(of: last.coordinate), now.offset <= tuning.maxOffset else { continue }
            // Ab dem ersten Punkt an der Trasse, sonst zählt der Weg zum Lift mit
            let on = recent.compactMap { p in line.position(of: p.coordinate).map { (time: p.timestamp, offset: $0.offset, along: $0.along) } }
                .filter { $0.offset <= tuning.maxOffset }
            // und erst ab dem Losfahren, sonst zählt das Anstehen mit
            guard let lowest = on.map(\.along).min(), let start = on.last(where: { $0.along <= lowest + tuning.startMargin }) else { continue }
            let time = last.timestamp.timeIntervalSince(start.time), progress = now.along - start.along
            guard time >= tuning.minWindow, progress >= tuning.minProgress, progress / time >= tuning.minSpeed else { continue }
            let offset = on.map(\.offset).reduce(0, +) / Double(on.count)
            guard offset < (best?.offset ?? .infinity) else { continue }
            let left = max(line.length - now.along, 0)
            best = (offset, Status(key: line.key, fraction: min(now.along / line.length, 1), distance: left,
                                   remaining: left / (progress / time), endsAtMiddleStation: middle))
        }
        return best?.status
    }
}
