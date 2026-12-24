import Foundation

/// Technik einer Abfahrt aus den Bewegungssensoren (Gyroskop + Beschleunigung), ergänzt um das
/// GPS-Tempo.
///
/// Aufkantwinkel (genauer: Neigung des Körpers in der Kurve) aus der Physik der Kurvenfahrt:
/// Seitliche Beschleunigung a = v · ω (Tempo × Drehrate um die Senkrechte), Neigung φ = atan(a / g).
/// Die Drehrate kommt vom Gyroskop und ist unabhängig davon, wie das iPhone in der Tasche liegt.
/// Das ist eine Schätzung: Der Körper dreht in kurzen Schwüngen weniger als die Ski, der Winkel
/// ist dann eher zu klein. Sprünge: Gesamtbeschleunigung ≈ 0 g (freier Fall).
/// DEVICE-VERIFY: Winkel und Sprünge mit echten Abfahrten (Video zum Vergleich) prüfen.
nonisolated struct MotionTechnique: Hashable, Sendable {
    struct Jump: Hashable, Sendable {
        var index: Int
        var time: Date
        /// Flugzeit, s.
        var airtime: Double
        /// Geschätzte Höhe (m) aus der Flugzeit: h = g · t² / 8.
        var height: Double
        /// Geschätzte Weite (m): Tempo × Flugzeit.
        var distance: Double
        /// Höchste G-Kraft in der Sekunde der Landung.
        var landingG: Double? = nil
        /// Höhe aus der fusionierten Bahn statt aus der Flugzeit (FUSION_PLAN 6.2).
        var fromFusion = false
    }

    /// Sprunghöhen aus der fusionierten senkrechten Bahn übernehmen (wo sie sich bestimmen lassen).
    mutating func refineJumps(with run: FusedRun) {
        for i in jumps.indices {
            if let h = TurnSegmentation.jumpHeight(run, landing: jumps[i].time, airtime: jumps[i].airtime) {
                jumps[i].height = h
                jumps[i].fromFusion = true
            }
        }
    }

    /// Anteil der Punkte mit Bewegungsdaten (0…1).
    var coverage: Double
    /// Kurven laut Gyroskop.
    var turns: Int
    /// Höchster und mittlerer Aufkantwinkel (Mittel der Spitzen aller Kurven), Grad.
    var maxLean: Double
    var averageLean: Double
    /// Mittlere Spitze in Links- bzw. Rechtskurven, Grad (nil = keine solche Kurve).
    var leftLean: Double?
    var rightLean: Double?
    /// Anteil der Kurven mit starkem Aufkanten (≥ `MotionTuning.carvingLean`), 0…1.
    var carvingShare: Double
    /// Höchste Gesamtbelastung, g.
    var maxG: Double
    var jumps: [Jump]

    var longestJump: Jump? { jumps.max { $0.airtime < $1.airtime } }

    /// Links/Rechts-Unterschied der Spitzenwinkel, Grad (positiv = links stärker).
    var sideBalance: Double? {
        guard let l = leftLean, let r = rightLean else { return nil }
        return l - r
    }

    /// Aufkantwinkel eines Punktes in Grad, mit Vorzeichen (positiv = Linkskurve), oder nil.
    /// Neue Punkte (Codec v3) haben die zeitgleich gerechnete Kurvenlage; ältere nehmen Spitze × Tempo.
    static func lean(of p: TrackPoint, tuning: MotionTuning = .standard) -> Double? {
        guard let m = p.motion else { return nil }
        if m.lean != nil || m.meanYawRate != nil { return m.lean }
        guard p.speed >= tuning.minLeanSpeed else { return nil }
        let lateral = p.speed * m.yawRate   // m/s²
        let angle = atan(abs(lateral) / 9.81) * 180 / .pi
        return min(angle, 75) * (m.yawRate >= 0 ? 1 : -1)
    }

    /// Technik einer Abfahrt. Ein Punkt trägt die Werte seit dem vorigen, darum gehört der Punkt nach dem Ende noch dazu
    /// (Landung im letzten Augenblick). nil auch, wenn der Abschnitt nicht zu den Punkten passt.
    static func analyze(_ segment: Segment, in points: [TrackPoint], tuning: MotionTuning = .standard) -> MotionTechnique? {
        guard points.indices.contains(segment.startIndex), points.indices.contains(segment.endIndex),
              segment.startIndex <= segment.endIndex else { return nil }
        return analyze(points[segment.startIndex...min(segment.endIndex + 1, points.count - 1)], tuning: tuning)
    }

    /// nil, wenn (fast) keine Bewegungsdaten vorliegen.
    static func analyze(_ points: ArraySlice<TrackPoint>, tuning: MotionTuning = .standard) -> MotionTechnique? {
        let withMotion = points.filter { $0.motion != nil }
        guard !points.isEmpty, withMotion.count >= 5 else { return nil }
        let coverage = Double(withMotion.count) / Double(points.count)
        guard coverage >= 0.3 else { return nil }

        // Kurven: Folgen von Punkten mit gleicher Seite; Spitze je Kurve.
        var peaks: [Double] = []     // mit Vorzeichen
        var current: Double?
        for p in points {
            guard let lean = lean(of: p, tuning: tuning), abs(lean) >= tuning.minTurnLean else {
                if let c = current { peaks.append(c); current = nil }
                continue
            }
            if let c = current, (c >= 0) == (lean >= 0) {
                if abs(lean) > abs(c) { current = lean }
            } else {
                if let c = current { peaks.append(c) }
                current = lean
            }
        }
        if let c = current { peaks.append(c) }

        // Bei 1 Punkt pro Sekunde verschmelzen kurze Schwünge; das Gyroskop zählt die Wechsel genauer.
        let switches = withMotion.reduce(0) { $0 + ($1.motion?.turnSwitches ?? 0) }
        let turns = max(peaks.count, switches > 0 ? switches + 1 : 0)

        let magnitudes = peaks.map(abs)
        let left = peaks.filter { $0 > 0 }, right = peaks.filter { $0 < 0 }.map(abs)
        func mean(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }

        var jumps: [Jump] = []
        for i in points.indices {
            guard let air = points[i].motion?.airtime, air > 0 else { continue }
            jumps.append(Jump(index: i, time: points[i].timestamp, airtime: air,
                              height: 9.81 * air * air / 8, distance: points[i].speed * air,
                              landingG: points[i].motion?.maxG))
        }

        return MotionTechnique(
            coverage: coverage, turns: turns,
            maxLean: magnitudes.max() ?? 0, averageLean: mean(magnitudes) ?? 0,
            leftLean: mean(left), rightLean: mean(right),
            carvingShare: magnitudes.isEmpty ? 0
                : Double(magnitudes.count { $0 >= tuning.carvingLean }) / Double(magnitudes.count),
            maxG: withMotion.compactMap { $0.motion?.maxG }.max() ?? 1,
            jumps: jumps)
    }
}
