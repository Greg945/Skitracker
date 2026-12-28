import Foundation

/// Nachträgliche Prüfung des Barometers über den ganzen Tag (KORREKTUR2 1.3, letzter Punkt).
///
/// Live merkt der `VerticalEstimator` ein blockiertes Barometer erst nach einigen Minuten (8 m Höhenänderung,
/// 60 s Fenster, Bestätigung). Hier wird dieselbe Prüfung nicht-kausal (Fenster um jeden Punkt) wiederholt.
/// Wo das Barometer unplausibel war und wo die Höhe live schon aus dem GPS kam, wird sie aus der geglätteten
/// GPS-Höhe neu gerechnet (zentrierter Median über 15 Fixes, dann gleitendes Mittel), an den Rändern stetig an
/// die Barometer-Höhe angeschlossen. Nicht-kausal ist das ruhiger als der Live-Filter, und der weiche Übergang
/// nach dem Live-Wechsel verschwindet.
///
/// Braucht die rohen GPS-Höhen in den Punkten (Codec v4/v5); ältere Tage bleiben unverändert. Rein und
/// idempotent: Ersetzte Punkte tragen danach die Quelle GPS.
nonisolated enum VerticalReanalysis {
    /// Zeitraum, in dem die Höhe nicht vom Barometer kommt.
    struct Span: Codable, Hashable, Sendable {
        var start: Date
        var end: Date
        /// Steigung k Barometer/GPS in diesem Zeitraum (nil = unbekannt, z. B. live schon auf GPS gewechselt).
        var slope: Double?
        /// true: Es gab gar kein Barometer.
        var noBarometer = false
    }

    struct Result: Sendable {
        var points: [TrackPoint]
        /// Zeiträume mit Höhe aus dem GPS (live oder nachträglich), ab `minImplausibleDuration`
        var spans: [Span]
        /// Ob nachträglich Höhen geändert wurden
        var corrected: Bool
    }

    /// Restfehler-Grenze × diesen Faktor, wenn k passt (siehe `BaroCheck.isImplausible`).
    static let reanalysisResidualMargin = 1.5

    /// Halbe Breite des gleitenden Mittels über die Median-Referenz, s.
    static let smoothingHalfWidth: TimeInterval = 10

    /// Stütze der GPS-Höhe durch das Geländemodell: Auf Ski steht man auf dem Schnee, dort ist die Geländehöhe genauer als das GPS.
    struct TerrainTuning: Sendable {
        /// Höhe des iPhones über dem Gelände, m.
        var phoneHeight = 1.0
        /// Nur Fixes mit so genauer Lage (m): Am Hang wird aus einem Fehler in der Lage einer in der Höhe.
        var maxHorizontalAccuracy = 15.0
        /// Schnelleres Steigen (m/s) ist ein Lift, der über dem Boden hängt.
        var maxClimb = 0.3
        /// So weit darf der Unterschied zum GPS vom üblichen des Tages abweichen, m (Gondel ins Tal, Brücke, Tunnel).
        var maxDeviation = 20.0
        /// Größer ist der übliche Unterschied nie, sonst passt das Modell nicht zur Aufnahme, m.
        var maxOffset = 30.0
        /// Mindestens dieser Anteil der Fixes muss zum Gelände passen.
        var minAgreement = 0.6
        /// Halbe Breite des Mittels über den Unterschied, s. Kürzer kommt das Rauschen des Geländes in die Abfahrten.
        var halfWidth: TimeInterval = 60
        /// So viele Fixes braucht ein Mittelwert.
        var minFixes = 5

        // Schlechter Empfang (`groundedHeights`)
        /// Ab dieser gemeldeten Höhengenauigkeit (m) zählt das Gelände mit, ab der zweiten voll.
        var poorAccuracy = 35.0 ... 50.0
        /// Fehler der Geländehöhe: fester Teil (Lift über dem Boden), m, und je Meter Lagefehler (Hangneigung).
        var groundError = 6.0
        var groundErrorPerMeter = 0.3
        /// Der mittlere Unterschied Gelände–GPS (Median) darf höchstens so groß sein wie dieses Vielfache der gemeldeten Genauigkeit,
        /// sonst passt das Modell nicht zur Aufnahme.
        var maxPoorDeviation = 1.2
    }

    /// Bei sehr ungenauer GPS-Höhe die Geländehöhe unter dem Ort dazunehmen, gewichtet nach den Fehlern beider. Ein Lift hängt zwar
    /// darüber, aber viel weniger, als die GPS-Höhe dann wandert. Bei gutem Empfang ändert sich nichts.
    static func groundedHeights(_ heights: [Double], points: [TrackPoint], fixes: [Int], times: [Double],
                                terrain: any ElevationModel, tuning: TerrainTuning = TerrainTuning()) -> [Double] {
        var out = heights, deviations: [Double] = [], accuracies: [Double] = []
        let from = tuning.poorAccuracy.lowerBound, width = tuning.poorAccuracy.upperBound - from
        for k in fixes.indices {
            let p = points[fixes[k]]
            guard let accuracy = p.gpsVerticalAccuracy, accuracy > from, p.horizontalAccuracy >= 0,
                  let ground = terrain.elevation(latitude: p.coordinate.latitude, longitude: p.coordinate.longitude) else { continue }
            let error = tuning.groundError + tuning.groundErrorPerMeter * p.horizontalAccuracy
            let share = min((accuracy - from) / width, 1) * accuracy * accuracy / (accuracy * accuracy + error * error)
            out[k] += share * (ground + tuning.phoneHeight - heights[k])
            deviations.append(abs(ground + tuning.phoneHeight - heights[k]))
            accuracies.append(accuracy)
        }
        guard !deviations.isEmpty,
              VerticalEstimator.median(deviations) <= tuning.maxPoorDeviation * VerticalEstimator.median(accuracies) else { return heights }
        return movingAverage(out, times: times, half: smoothingHalfWidth)
    }

    /// Unterschied Gelände minus GPS je Fix, geglättet und über Liftfahrten linear verbunden; nil = Gelände passt nicht.
    static func terrainOffset(_ points: [TrackPoint], fixes: [Int], times: [Double], heights: [Double],
                              terrain: any ElevationModel, tuning: TerrainTuning = TerrainTuning()) -> [Double]? {
        var t: [Double] = [], d: [Double] = []
        var lo = 0, hi = 0
        for k in fixes.indices {
            while times[lo] < times[k] - 15 { lo += 1 }
            while hi + 1 < times.count, times[hi + 1] <= times[k] + 15 { hi += 1 }
            let p = points[fixes[k]]
            guard p.horizontalAccuracy >= 0, p.horizontalAccuracy <= tuning.maxHorizontalAccuracy,
                  hi > lo, (heights[hi] - heights[lo]) / (times[hi] - times[lo]) <= tuning.maxClimb,
                  let ground = terrain.elevation(latitude: p.coordinate.latitude, longitude: p.coordinate.longitude) else { continue }
            t.append(times[k])
            d.append(ground + tuning.phoneHeight - heights[k])
        }
        guard d.count >= 30 else { return nil }
        let usual = VerticalEstimator.median(d)
        let fits = d.indices.filter { abs(d[$0] - usual) <= tuning.maxDeviation }
        guard abs(usual) <= tuning.maxOffset, Double(fits.count) >= tuning.minAgreement * Double(d.count) else { return nil }
        t = fits.map { t[$0] }
        let mean = movingAverage(fits.map { d[$0] }, times: t, half: tuning.halfWidth)

        // Einzelne Fixes ohne Nachbarn (Halt mitten im Lift) sagen zu wenig
        var anchors: [(t: Double, d: Double)] = []
        lo = 0; hi = 0
        for k in t.indices {
            while t[lo] < t[k] - tuning.halfWidth { lo += 1 }
            while hi + 1 < t.count, t[hi + 1] <= t[k] + tuning.halfWidth { hi += 1 }
            if hi - lo + 1 >= tuning.minFixes { anchors.append((t[k], mean[k])) }
        }
        guard let first = anchors.first, let last = anchors.last else { return nil }
        var a = 0
        return times.map { time in
            if time <= first.t { return first.d }
            if time >= last.t { return last.d }
            while anchors[a + 1].t < time { a += 1 }
            let p = anchors[a], q = anchors[a + 1]
            return p.d + (q.d - p.d) * (time - p.t) / max(q.t - p.t, 1e-6)
        }
    }

    /// Längster Ausflug der GPS-Höhe, der noch als Messfehler herausgerechnet wird, s.
    static let maxJumpDuration = 300.0

    /// GPS-Höhe je Punkt ohne unmögliche Sprünge (`withoutJumps`), aus allen brauchbaren Fixes; andere Punkte fehlen.
    private static func plausibleHeights(_ points: [TrackPoint], tuning: VerticalTuning) -> [Int: Double] {
        let usable = points.indices.filter {
            points[$0].gpsAltitude != nil && tuning.usableAccuracy(verticalAccuracy: points[$0].gpsVerticalAccuracy) != nil
        }
        let heights = withoutJumps(usable.map { points[$0].gpsAltitude! },
                                   times: usable.map { points[$0].timestamp.timeIntervalSinceReferenceDate },
                                   accuracies: usable.map { points[$0].gpsVerticalAccuracy }, tuning: tuning)
        return Dictionary(uniqueKeysWithValues: zip(usable, heights))
    }

    /// Springt die GPS-Höhe unmöglich schnell weg und später ebenso wieder zurück, war sie dazwischen verschoben: Der Versatz wird
    /// abgezogen, der Verlauf bleibt. Ein Sprung ohne Rückweg bleibt stehen, dort weiß man nicht, welche Seite stimmt.
    static func withoutJumps(_ values: [Double], times: [Double], accuracies: [Double?], tuning: VerticalTuning) -> [Double] {
        guard values.count > 1 else { return values }
        var jumps: [(index: Int, height: Double, allowed: Double)] = []
        for k in 1..<values.count {
            let allowed = tuning.allowedChange(duration: times[k] - times[k - 1],
                                               accuracyBefore: accuracies[k - 1] ?? tuning.unknownVerticalAccuracy,
                                               accuracyAfter: accuracies[k] ?? tuning.unknownVerticalAccuracy)
            let height = values[k] - values[k - 1]
            if abs(height) > allowed { jumps.append((k, height, allowed)) }
        }
        guard jumps.count > 1 else { return values }
        var out = values
        var i = 0
        while i < jumps.count {
            let a = jumps[i]
            guard let j = jumps.indices.first(where: {
                $0 > i && times[jumps[$0].index] - times[a.index] <= maxJumpDuration
                    && abs(a.height + jumps[$0].height) <= max(a.allowed, jumps[$0].allowed)
            }) else { i += 1; continue }
            let b = jumps[j]
            let span = max(times[b.index] - times[a.index], 1e-6)
            for k in a.index..<b.index { out[k] -= a.height + (-b.height - a.height) * (times[k] - times[a.index]) / span }
            i = j + 1
        }
        return out
    }

    /// `terrain`: Geländemodell, stützt die GPS-Höhe (`terrainOffset`). `checksBarometer` false: nur Strecken glätten, die live schon aus dem GPS kamen (schnell, für die Live-Anzeige).
    static func analyze(_ input: [TrackPoint], tuning: VerticalTuning = .standard, checksBarometer: Bool = true,
                        terrain: (any ElevationModel)? = nil) -> Result {
        var points = input
        // Wo die Höhe live aus dem GPS kam, zählen wie dort auch ungenaue Fixes (Handy ohne Barometer)
        let fixes = points.indices.filter { i in
            let p = points[i]
            guard p.gpsAltitude != nil else { return false }
            return tuning.isReliable(verticalAccuracy: p.gpsVerticalAccuracy)
                || (p.altitudeSource == .gps && (tuning.usableAccuracy(verticalAccuracy: p.gpsVerticalAccuracy) != nil
                                                 // Noch ungenauer: geglättet immer noch viel besser als eine stehende Höhe
                                                 || (p.gpsVerticalAccuracy ?? 0) > 0))
        }
        guard fixes.count >= tuning.referenceFixes else {
            return Result(points: points, spans: spans(points, slopes: [:], tuning: tuning), corrected: false)
        }
        let times = fixes.map { points[$0].timestamp.timeIntervalSinceReferenceDate }
        let heights = plausibleHeights(points, tuning: tuning)
        let (reference, counts) = medianReference(fixes.map { heights[$0] ?? points[$0].gpsAltitude! }, times: times, tuning: tuning)
        var smooth = movingAverage(reference, times: times, half: smoothingHalfWidth)
        // Immer aus den rohen GPS-Höhen gerechnet, deshalb kommt beim zweiten Mal dasselbe heraus
        if let terrain, let offset = terrainOffset(points, fixes: fixes, times: times, heights: smooth, terrain: terrain) {
            for k in smooth.indices { smooth[k] += offset[k] }
        }
        if let terrain { smooth = groundedHeights(smooth, points: points, fixes: fixes, times: times, terrain: terrain) }

        func gps(at t: Double) -> Double {
            var a = 0, b = times.count
            while a < b { let m = (a + b) / 2; if times[m] < t { a = m + 1 } else { b = m } }
            guard a < times.count else { return smooth[smooth.count - 1] }
            guard a > 0 else { return smooth[0] }
            let f = (t - times[a - 1]) / max(times[a] - times[a - 1], 1e-6)
            return smooth[a - 1] + (smooth[a] - smooth[a - 1]) * f
        }

        let flag = checksBarometer
            ? implausibleBarometer(points, fixes: fixes, times: times, reference: reference, counts: counts, tuning: tuning)
            : [Bool](repeating: false, count: points.count)

        // Zu ersetzen: live GPS-Höhe und unplausible Barometer-Strecken, je ab Mindestdauer (der erste Punkt eines
        // Tages kommt oft aus dem GPS, weil das Barometer eine Sekunde später startet)
        var replace = [Bool](repeating: false, count: points.count)
        var i = 0
        while i < points.count {
            guard points[i].altitudeSource == .gps else { i += 1; continue }
            var j = i
            while j + 1 < points.count, points[j + 1].altitudeSource == .gps { j += 1 }
            if points[j].timestamp.timeIntervalSince(points[i].timestamp) >= tuning.minImplausibleDuration
                || (i == 0 && j == points.count - 1) {
                for m in i...j { replace[m] = true }
            }
            i = j + 1
        }
        var slopes: [Int: Double] = [:]
        i = 0
        while i < points.count {
            guard flag[i] else { i += 1; continue }
            var j = i
            while j + 1 < points.count, flag[j + 1] { j += 1 }
            if points[j].timestamp.timeIntervalSince(points[i].timestamp) >= tuning.minImplausibleDuration {
                for m in i...j { replace[m] = true }
                // k über die Strecke (ohne Mindest-Schwankung), für die Anzeige
                let inSpan = fixes.indices.filter { fixes[$0] >= i && fixes[$0] <= j }
                var loose = tuning
                loose.minReferenceSwing = 0
                loose.minCheckSpan = 0
                loose.minSignalToNoise = 0
                slopes[i] = BaroCheck.evaluate(times: inSpan.map { times[$0] }, reference: inSpan.map { reference[$0] },
                                               barometer: inSpan.map { points[fixes[$0]].altitude }, tuning: loose)?.slope
            }
            i = j + 1
        }

        // Zusammenhängende Strecken ersetzen, stetig an die Nachbarn angeschlossen
        var corrected = false
        i = 0
        while i < points.count {
            guard replace[i] else { i += 1; continue }
            var j = i
            while j + 1 < points.count, replace[j + 1] { j += 1 }
            let ta = points[i].timestamp.timeIntervalSinceReferenceDate
            let tb = points[j].timestamp.timeIntervalSinceReferenceDate
            let d0 = i > 0 ? points[i - 1].altitude - gps(at: points[i - 1].timestamp.timeIntervalSinceReferenceDate) : nil
            let d1 = j + 1 < points.count
                ? points[j + 1].altitude - gps(at: points[j + 1].timestamp.timeIntervalSinceReferenceDate) : nil
            let a = d0 ?? d1 ?? 0, b = d1 ?? d0 ?? 0
            for m in i...j {
                let t = points[m].timestamp.timeIntervalSinceReferenceDate
                let f = tb > ta ? (t - ta) / (tb - ta) : 0
                let h = gps(at: t) + a + (b - a) * f
                if abs(h - points[m].altitude) > 0.01 { corrected = true }
                points[m].altitude = h
                points[m].altitudeSource = .gps
            }
            i = j + 1
        }
        return Result(points: points, spans: spans(points, slopes: slopes, tuning: tuning), corrected: corrected)
    }

    // MARK: Teile

    /// Zentrierter Median über bis zu `referenceFixes` Werte innerhalb ±`maxReferenceSpan`/2 (am Rand und bei
    /// dünnem GPS weniger); dazu die Anzahl je Wert.
    static func medianReference(_ values: [Double], times: [Double], tuning: VerticalTuning) -> (values: [Double], counts: [Int]) {
        let half = tuning.referenceFixes / 2, span = tuning.maxReferenceSpan / 2
        var out: [Double] = [], counts: [Int] = []
        out.reserveCapacity(values.count); counts.reserveCapacity(values.count)
        for k in values.indices {
            var lo = max(0, k - half), hi = min(values.count - 1, k + half)
            while lo < k, times[k] - times[lo] > span { lo += 1 }
            while hi > k, times[hi] - times[k] > span { hi -= 1 }
            out.append(VerticalEstimator.median(Array(values[lo...hi])))
            counts.append(hi - lo + 1)
        }
        return (out, counts)
    }

    /// Gleitendes Mittel über ±`half` Sekunden.
    static func movingAverage(_ values: [Double], times: [Double], half: Double) -> [Double] {
        var out = [Double](repeating: 0, count: values.count)
        var lo = 0, hi = 0, sum = 0.0
        for k in values.indices {
            while hi < values.count, times[hi] <= times[k] + half { sum += values[hi]; hi += 1 }
            while times[lo] < times[k] - half { sum -= values[lo]; lo += 1 }
            out[k] = sum / Double(hi - lo)
        }
        return out
    }

    /// Je Punkt: Barometer-Höhe hier unplausibel (Prüfung im Fenster ±checkWindow/2 um jeden Fix in Bewegung,
    /// unbestimmte Fixes nach dem nächsten bestimmten, Punkte ohne Fix nach dem letzten Fix).
    private static func implausibleBarometer(_ points: [TrackPoint], fixes: [Int], times: [Double], reference: [Double],
                                             counts: [Int], tuning: VerticalTuning) -> [Bool] {
        var flag = [Bool](repeating: false, count: points.count)
        let baro = fixes.indices.filter { points[fixes[$0]].altitudeSource == .barometer
            && tuning.isMoving(speed: points[fixes[$0]].speed) && counts[$0] >= tuning.minReferenceFixes }
        let accuracy = fixes.map { points[$0].gpsVerticalAccuracy ?? tuning.maxVerticalAccuracy }
        var verdict = [Bool?](repeating: nil, count: fixes.count)
        let w = tuning.checkWindow / 2
        var lo = 0, hi = 0
        for k in baro {
            let t = times[k]
            while lo < baro.count, times[baro[lo]] < t - w { lo += 1 }
            while hi + 1 < baro.count, times[baro[hi + 1]] <= t + w { hi += 1 }
            let window = baro[lo...hi]
            let noise = tuning.referenceNoise(verticalAccuracies: window.map { accuracy[$0] },
                                              count: VerticalEstimator.median(window.map { Double(counts[$0]) }).rounded().asInt)
            guard let check = BaroCheck.evaluate(times: window.map { times[$0] }, reference: window.map { reference[$0] },
                                                 barometer: window.map { points[fixes[$0]].altitude }, tuning: tuning,
                                                 referenceNoise: noise) else { continue }
            verdict[k] = check.isImplausible(tuning, residualMargin: reanalysisResidualMargin)
        }
        let known = baro.filter { verdict[$0] != nil }
        guard !known.isEmpty else { return flag }
        var ki = 0
        for k in fixes.indices where points[fixes[k]].altitudeSource == .barometer {
            while ki + 1 < known.count, abs(times[known[ki + 1]] - times[k]) <= abs(times[known[ki]] - times[k]) { ki += 1 }
            flag[fixes[k]] = verdict[known[ki]] ?? false
        }
        // Punkte ohne brauchbaren Fix (Stand-Punkte) übernehmen den letzten Fix
        var last = false
        for i in points.indices where points[i].altitudeSource == .barometer {
            if points[i].gpsAltitude != nil, tuning.isReliable(verticalAccuracy: points[i].gpsVerticalAccuracy) {
                last = flag[i]
            } else {
                flag[i] = last
            }
        }
        return flag
    }

    /// Zusammenhängende Zeiträume mit Höhe aus dem GPS, ab `minImplausibleDuration` (der erste Punkt eines
    /// Tages kommt oft aus dem GPS, weil das Barometer eine Sekunde später startet).
    private static func spans(_ points: [TrackPoint], slopes: [Int: Double], tuning: VerticalTuning) -> [Span] {
        guard points.contains(where: { $0.altitudeSource != nil }) else { return [] }
        let anyBarometer = points.contains { $0.altitudeSource == .barometer } || !slopes.isEmpty
        var out: [Span] = []
        var i = 0
        while i < points.count {
            guard points[i].altitudeSource == .gps else { i += 1; continue }
            var j = i
            var slope = slopes[i]
            while j + 1 < points.count, points[j + 1].altitudeSource == .gps {
                j += 1
                if slope == nil { slope = slopes[j] }
            }
            if points[j].timestamp.timeIntervalSince(points[i].timestamp) >= tuning.minImplausibleDuration {
                out.append(Span(start: points[i].timestamp, end: points[j].timestamp, slope: slope, noBarometer: !anyBarometer))
            }
            i = j + 1
        }
        return out
    }
}

private extension Double {
    nonisolated var asInt: Int { Int(self) }
}
