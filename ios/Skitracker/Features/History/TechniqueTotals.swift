import Foundation
import SwiftData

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

    /// Rechnet nur Tage, die noch nicht im `cache` stehen, und das neben dem Hauptthread: Ein voller Skitag hat über
    /// 20 000 Punkte. Tage ohne Bewegungssensoren kosten nur das Einlesen.
    @MainActor
    static func compute(days records: [SkiDayRecord], environment: AppEnvironment) async -> TechniqueTotals {
        var t = TechniqueTotals()
        let cache = environment.techniqueCache, repository = environment.repository
        for record in records.reversed() where record.mode == .ski && record.modelContext != nil {
            let segments = repository.segments(of: record)
            let runs = DaySummary(segments: segments).runs
            let key = Cache.Key(points: record.pointCount, runs: runs.map { [$0.startIndex, $0.endIndex] }, edits: record.editsData)
            let id = record.id
            var day = Day(id: id, date: record.startDate, runs: runs.count, descent: record.descent, topSpeed: record.maxSpeed)
            let techniques: [MotionTechnique?]
            if let known = cache.days[id], known.key == key {
                techniques = known.techniques
            } else {
                let blocks = repository.payloads(of: record), edits = record.edits
                techniques = await Task.detached(priority: .userInitiated) {
                    let points = edits.adjust(blocks.flatMap { TrackPointCodec.decode($0) })
                    return runs.map { MotionTechnique.analyze($0, in: points) }
                }.value
                guard !Task.isCancelled else { return t }
                cache.days[id] = (key, techniques)
            }
            t.add(techniques, to: &day)
            t.days.append(day)
        }
        return t
    }

    private mutating func add(_ techniques: [MotionTechnique?], to day: inout Day) {
        var leans: [Double] = []
        for (i, tech) in techniques.enumerated() {
            guard let tech else { continue }
            day.jumps += tech.jumps
            day.turns += tech.turns
            if tech.maxLean > 0 {
                leans.append(tech.maxLean)
                day.maxLean = max(day.maxLean ?? 0, tech.maxLean)
                deepestLean = Self.better(deepestLean, tech.maxLean, day, i)
            }
            if tech.maxG > 0 {
                day.maxG = max(day.maxG ?? 0, tech.maxG)
                hardestTurn = Self.better(hardestTurn, tech.maxG, day, i)
            }
            for jump in tech.jumps {
                longestJump = Self.better(longestJump, jump.airtime, day, i)
                highestJump = Self.better(highestJump, jump.height, day, i)
                if let g = jump.landingG { hardestLanding = Self.better(hardestLanding, g, day, i) }
            }
        }
        if !leans.isEmpty { day.averageLean = leans.reduce(0, +) / Double(leans.count) }
    }

    /// Fertig gerechnete Tage, solange die App läuft. Ändern sich Punkte, Fahrten oder Korrekturen, zählt der Eintrag nicht mehr.
    @MainActor
    final class Cache {
        struct Key: Hashable {
            var points: Int
            var runs: [[Int]]
            var edits: Data?
        }
        fileprivate(set) var days: [UUID: (key: Key, techniques: [MotionTechnique?])] = [:]
    }

    private static func better(_ old: Best?, _ value: Double, _ day: Day, _ run: Int) -> Best? {
        guard value > (old?.value ?? -.infinity) else { return old }
        return Best(value: value, dayID: day.id, date: day.date, run: run + 1)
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
