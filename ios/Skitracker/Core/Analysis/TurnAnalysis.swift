import Foundation

/// Technik-Analyse einer Abfahrt aus dem GPS-Track: Schwünge zählen, Länge und Rhythmus.
///
/// Der Track wird alle `spacing` Meter neu abgetastet. Die Falllinie ist die über `window` Meter
/// geglättete Fahrtrichtung; jeder Schwung ist ein Wechsel der Seite, auf der man von dieser Linie
/// abweicht (mit Hysterese gegen GPS-Rauschen). GPS liefert 1 Punkt pro Sekunde: Bei schnellen,
/// kurzen Schwüngen ist das zu grob, deshalb nur als Schätzung gedacht.
nonisolated struct TurnAnalysis: Hashable, Sendable {
    struct Tuning: Sendable {
        var spacing = 4.0
        /// Länge der Glättung für die Falllinie, m.
        var window = 80.0
        /// Mindestabweichung zur Seite, damit ein Schwung zählt, m.
        var minOffset = 2.0
        /// Kürzeste Abfahrt für eine Analyse, m.
        var minDistance = 150.0
    }

    /// Anzahl Schwünge (Richtungswechsel).
    var turns: Int
    /// Strecke der Abfahrt, m.
    var distance: Double
    /// Mittlere Strecke pro Schwung, m.
    var averageTurnLength: Double?
    /// Gleichmäßigkeit 0–100 % (100 = jeder Schwung gleich lang).
    var rhythm: Double?
    /// Mittlere Ausladung zur Seite, m (halbe Breite der Spur).
    var averageWidth: Double?
    /// Anteil gerade gefahren (lange Stücke ohne Schwung), 0–1.
    var straightShare: Double

    var turnsPer100m: Double { distance > 0 ? Double(turns) / distance * 100 : 0 }

    /// Grobe Einordnung des Fahrstils.
    enum Style: String, Sendable {
        case shortTurns, mediumTurns, longTurns, straight
        var title: String {
            switch self {
            case .shortTurns: "Kurzschwünge"
            case .mediumTurns: "Mittlere Schwünge"
            case .longTurns: "Weite Schwünge (Carving)"
            case .straight: "Meist gerade (Schuss)"
            }
        }
    }

    var style: Style {
        guard let len = averageTurnLength, straightShare < 0.6 else { return .straight }
        if len < 15 { return .shortTurns }
        if len < 35 { return .mediumTurns }
        return .longTurns
    }

    static func analyze(_ points: ArraySlice<TrackPoint>, tuning: Tuning = Tuning()) -> TurnAnalysis? {
        guard points.count >= 5, let mid = points.dropFirst(points.count / 2).first else { return nil }
        let proj = LocalProjection(origin: mid.coordinate)
        // 1. Gleichmäßig nach Strecke abtasten
        var xy: [(Double, Double)] = []
        var carry = 0.0
        var prev: (Double, Double)?
        var total = 0.0
        for p in points {
            let q = proj.project(p.coordinate)
            let cur = (q.east, q.north)
            guard let a = prev else { xy.append(cur); prev = cur; continue }
            var d = hypot(cur.0 - a.0, cur.1 - a.1)
            if d > 150 { prev = cur; continue }   // Funkloch: nicht interpolieren
            total += d
            var start = a
            while carry + d >= tuning.spacing {
                let t = (tuning.spacing - carry) / d
                start = (start.0 + (cur.0 - start.0) * t, start.1 + (cur.1 - start.1) * t)
                xy.append(start)
                d = hypot(cur.0 - start.0, cur.1 - start.1)
                carry = 0
            }
            carry += d
            prev = cur
        }
        guard total >= tuning.minDistance, xy.count >= 5 else { return nil }
        // 2. Falllinie = gleitender Mittelwert; Abweichung quer zur Laufrichtung
        let half = max(1, Int(tuning.window / tuning.spacing / 2))
        var prefix: [(Double, Double)] = [(0, 0)]
        for p in xy { prefix.append((prefix.last!.0 + p.0, prefix.last!.1 + p.1)) }
        func center(_ i: Int) -> (Double, Double) {
            let lo = max(0, i - half), hi = min(xy.count - 1, i + half)
            let n = Double(hi - lo + 1)
            return ((prefix[hi + 1].0 - prefix[lo].0) / n, (prefix[hi + 1].1 - prefix[lo].1) / n)
        }
        var offsets: [Double] = []
        for i in xy.indices {
            let c = center(i)
            let a = center(max(0, i - 1)), b = center(min(xy.count - 1, i + 1))
            var dx = b.0 - a.0, dy = b.1 - a.1
            let len = hypot(dx, dy)
            guard len > 1e-6 else { offsets.append(0); continue }
            dx /= len; dy /= len
            // Seitlicher Abstand (links positiv)
            offsets.append(-(xy[i].0 - c.0) * dy + (xy[i].1 - c.1) * dx)
        }
        // 3. Seitenwechsel mit Hysterese zählen
        var side = 0
        var turnStarts: [Int] = []
        var peaks: [Double] = []
        var peak = 0.0
        for (i, o) in offsets.enumerated() {
            if o > tuning.minOffset, side <= 0 {
                if side != 0 { peaks.append(peak) }
                side = 1; turnStarts.append(i); peak = 0
            } else if o < -tuning.minOffset, side >= 0 {
                if side != 0 { peaks.append(peak) }
                side = -1; turnStarts.append(i); peak = 0
            }
            peak = max(peak, abs(o))
        }
        let turns = max(0, turnStarts.count - 1)
        let lengths = zip(turnStarts, turnStarts.dropFirst()).map { Double($1 - $0) * tuning.spacing }
        let straightLimit = 80.0
        let straight = lengths.filter { $0 > straightLimit }.reduce(0, +)
            + Double((turnStarts.first ?? xy.count)) * tuning.spacing
            + Double(xy.count - 1 - (turnStarts.last ?? xy.count - 1)) * tuning.spacing
        let normal = lengths.filter { $0 <= straightLimit }
        var rhythm: Double?
        var avg: Double?
        if normal.count >= 3 {
            let m = normal.reduce(0, +) / Double(normal.count)
            let sd = (normal.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(normal.count)).squareRoot()
            rhythm = max(0, min(100, 100 * (1 - sd / m)))
            avg = m
        }
        let width = peaks.isEmpty ? nil : peaks.reduce(0, +) / Double(peaks.count)
        return TurnAnalysis(turns: turns, distance: total, averageTurnLength: avg, rhythm: rhythm,
                            averageWidth: width, straightShare: min(1, straight / max(total, 1)))
    }
}
