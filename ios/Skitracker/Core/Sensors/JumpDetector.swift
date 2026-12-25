import Foundation

/// Erkennt Sprünge an der Gesamtbeschleunigung (g): In der Luft spürt das iPhone fast nichts, bei der Landung einen Stoß.
///
/// Ganz schwerelos ist es in der Tasche nie: Der Körper dreht sich, Arme und Beine bewegen sich, das iPhone rutscht. In echten
/// Aufnahmen lag ein Hüpfer von 0,3 s im Mittel bei 0,3 g, mit Spitzen über 0,35 g; ein Schwellwert, der ohne Unterbrechung gelten
/// muss, findet ihn nicht. Darum zählt der gleitende Median (einzelne Ausreißer stören nicht, die Ränder bleiben scharf), im Mittel
/// deutlich unter 1 g, und danach muss eine Landung folgen. Laufschritte (0,15–0,24 s) bleiben unter der Mindestzeit.
/// DEVICE-VERIFY: Sprünge auf Ski mit Video vergleichen (weiche Landung im Steilhang).
nonisolated struct JumpDetector: Sendable {
    var tuning: MotionTuning

    private var recent: [(time: TimeInterval, g: Double)] = []
    private var flight: Flight?
    private var landing: (airtime: Double, peak: Double, deadline: TimeInterval)?

    private struct Flight {
        var start: TimeInterval
        var sum = 0.0, count = 0, lowest = Double.infinity
    }

    init(tuning: MotionTuning = .standard) { self.tuning = tuning }

    /// Nimmt eine Messung auf; gibt die Flugzeit (s) zurück, sobald die Landung einen Sprung bestätigt.
    mutating func add(time: TimeInterval, g: Double) -> Double? {
        // Lücke (Sensor war aus): Der alte Verlauf gehört nicht zum neuen.
        if let last = recent.last, time - last.time > tuning.jumpMaxSampleGap || time < last.time {
            recent.removeAll(keepingCapacity: true)
            flight = nil
            landing = nil
        }
        recent.append((time, g))
        while let first = recent.first, time - first.time > tuning.jumpMedianWindow { recent.removeFirst() }

        var confirmed: Double?
        if var l = landing {
            l.peak = max(l.peak, g)
            if l.peak >= tuning.landingG {
                confirmed = l.airtime
                landing = nil
            } else {
                landing = time > l.deadline ? nil : l
            }
        }

        // Fast immer steht man fest auf dem Schnee: dann ist nichts zu rechnen.
        guard flight != nil || g < tuning.lightG else { return confirmed }
        let middle = recent.count / 2
        let median = recent.map(\.g).sorted()[middle], at = recent[middle].time
        if median < tuning.lightG {
            var f = flight ?? Flight(start: at)
            f.sum += median
            f.count += 1
            f.lowest = min(f.lowest, median)
            flight = f
        } else if let f = flight {
            flight = nil
            let airtime = at - f.start
            if airtime >= tuning.minAirtime, airtime <= tuning.maxAirtime,
               f.sum / Double(f.count) < tuning.flightMeanG, f.lowest < tuning.flightLowestG {
                // Der Median hinkt etwas nach, der Stoß kann also schon da gewesen sein.
                let peak = recent.map(\.g).max() ?? g
                if peak >= tuning.landingG { return airtime }
                landing = (airtime, peak, time + tuning.landingWindow)
            }
        }
        return confirmed
    }
}
