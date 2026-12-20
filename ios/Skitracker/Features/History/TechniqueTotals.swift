import Foundation

/// Technik über alle Skitage: je Tag Sprünge, Kurvenlage, G-Kraft und Tempo, dazu die Bestwerte
/// („Härtester Schwung“, „Tiefste Kurvenlage“, „Längster Sprung“) für Rekorde, Trends und Sprünge.
/// Braucht die Trackpunkte (mit Bewegungsdaten); ohne Bewegungssensoren bleiben die Technikwerte leer.
struct TechniqueTotals {
    struct Day: Identifiable {
        var id: UUID
        var date: Date
        var runs = 0
        var descent = 0.0
        /// m/s
        var topSpeed = 0.0
        var jumps: [MotionTechnique.Jump] = []
        var maxLean: Double?
        var maxG: Double?
        /// Mittlere stärkste Kurvenlage der Abfahrten (Grad).
        var averageLean: Double?
        var turns = 0
    }

    struct Best {
        var value: Double
        var dayID: UUID
        var date: Date
        /// Nummer der Abfahrt (ab 1).
        var run: Int
    }

    /// Chronologisch (ältester zuerst).
    var days: [Day] = []
    var hardestTurn: Best?
    var deepestLean: Best?
    var longestJump: Best?
    var highestJump: Best?
    var hardestLanding: Best?

    var totalJumps: Int { days.reduce(0) { $0 + $1.jumps.count } }
    var totalAirtime: Double { days.reduce(0) { $0 + $1.jumps.reduce(0) { $0 + $1.airtime } } }
    var hasTechnique: Bool { days.contains { $0.maxLean != nil || !$0.jumps.isEmpty } }

    @MainActor
    static func compute(days records: [SkiDayRecord], environment: AppEnvironment) -> TechniqueTotals {
        var t = TechniqueTotals()
        for record in records.reversed() where record.mode == .ski {
            let segments = environment.repository.segments(of: record)
            let runs = DaySummary(segments: segments).runs
            var day = Day(id: record.id, date: record.startDate, runs: runs.count, descent: record.descent,
                          topSpeed: record.maxSpeed ?? 0)
            let points = environment.repository.points(of: record)
            var leans: [Double] = []
            for (i, run) in runs.enumerated() where run.endIndex < points.count {
                guard let tech = MotionTechnique.analyze(points[run.startIndex...run.endIndex]) else { continue }
                day.jumps += tech.jumps
                day.turns += tech.turns
                if tech.maxLean > 0 {
                    leans.append(tech.maxLean)
                    day.maxLean = max(day.maxLean ?? 0, tech.maxLean)
                    t.deepestLean = better(t.deepestLean, tech.maxLean, record, i)
                }
                if tech.maxG > 0 {
                    day.maxG = max(day.maxG ?? 0, tech.maxG)
                    t.hardestTurn = better(t.hardestTurn, tech.maxG, record, i)
                }
                for jump in tech.jumps {
                    t.longestJump = better(t.longestJump, jump.airtime, record, i)
                    t.highestJump = better(t.highestJump, jump.height, record, i)
                    if let g = jump.landingG { t.hardestLanding = better(t.hardestLanding, g, record, i) }
                }
            }
            if !leans.isEmpty { day.averageLean = leans.reduce(0, +) / Double(leans.count) }
            t.days.append(day)
        }
        return t
    }

    private static func better(_ old: Best?, _ value: Double, _ day: SkiDayRecord, _ run: Int) -> Best? {
        guard value > (old?.value ?? -.infinity) else { return old }
        return Best(value: value, dayID: day.id, date: day.startDate, run: run + 1)
    }

    /// Gerade durch die Werte (kleinste Quadrate): Steigung je Tag und Wert am Anfang/Ende.
    static func trend(_ values: [Double]) -> (start: Double, end: Double)? {
        guard values.count >= 2 else { return nil }
        let n = Double(values.count)
        let xs = values.indices.map(Double.init)
        let mx = xs.reduce(0, +) / n, my = values.reduce(0, +) / n
        let sxx = xs.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }
        guard sxx > 0 else { return nil }
        let sxy = zip(xs, values).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) }
        let slope = sxy / sxx
        return (my - slope * mx, my + slope * (n - 1 - mx))
    }
}
