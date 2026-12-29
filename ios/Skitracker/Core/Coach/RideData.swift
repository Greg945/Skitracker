import Foundation

/// Ein Schwung im Video. Zeiten in Sekunden ab Beginn des Videos.
nonisolated struct RideTurn: Codable, Hashable, Sendable {
    var number: Int
    var start: Double
    var end: Double
    var left: Bool
    var speedIn: Double
    var speedOut: Double
    /// Kurvenlage, Grad.
    var lean: Double
    var radius: Double
    var uncertain = false
}

/// Messpunkt für Datenleiste und Kurve: Zeit im Video, Tempo km/h, Kurvenlage Grad (positiv = links).
nonisolated struct RidePoint: Codable, Hashable, Sendable {
    var t: Double
    var speed: Double
    var lean: Double?
}

/// Was der Tracker zu einem Clip weiß, in Videozeit. Beindaten (Huawei Band) gibt es nur auf Android.
nonisolated struct RideData: Codable, Hashable, Sendable {
    var turns: [RideTurn] = []
    var points: [RidePoint] = []
    /// Wo die Kamera steht, aus Sicht des Fahrers, z. B. „Bei 0 s: Kamera etwa 60 m entfernt, vor dem Fahrer“.
    var camera: [String] = []
    /// Schwünge gemessen (Profil Technik oder Maximal); sonst nur Tempo aus dem GPS.
    var hasTurns = false

    func turn(at t: Double) -> RideTurn? { turns.first { t >= $0.start && t < $0.end } }

    func point(at t: Double) -> RidePoint? {
        points.min { abs($0.t - t) < abs($1.t - t) }.flatMap { abs($0.t - t) <= 1.5 ? $0 : nil }
    }

    /// Text der Datenleiste im Video.
    func bar(at t: Double) -> String {
        var parts = [Self.one(t).replacingOccurrences(of: ".", with: ",") + " s"]
        if let turn = turn(at: t) { parts.append("Schwung \(turn.number) \(turn.left ? "links" : "rechts")") }
        if let p = point(at: t) {
            parts.append("\(Self.whole(p.speed)) km/h")
            if let lean = p.lean { parts.append("Lage \(Self.whole(abs(lean)))°") }
        }
        return parts.joined(separator: "  |  ")
    }

    /// Tabelle für das KI-Modell, eine Zeile je Schwung. `toeRight`: Rechtskurve = Zehenkante (Regular); nil = Ski.
    func table(toeRight: Bool?) -> String {
        var rows = ["Schwung,Start_s,Ende_s,Seite" + (toeRight != nil ? ",Kante" : "") + ",Tempo_rein_kmh,Tempo_raus_kmh,Kurvenlage_max_Grad,Radius_m,Messung"]
        for t in turns {
            var row = "\(t.number),\(Self.one(t.start)),\(Self.one(t.end)),\(t.left ? "links" : "rechts")"
            if let toeRight { row += t.left != toeRight ? ",Zehen" : ",Fersen" }
            row += ",\(Self.whole(t.speedIn)),\(Self.whole(t.speedOut)),\(Self.whole(t.lean)),\(Self.whole(t.radius)),\(t.uncertain ? "unsicher" : "gut")"
            rows.append(row)
        }
        return rows.joined(separator: "\n")
    }

    static func one(_ v: Double) -> String { String(format: "%.1f", v) }
    static func whole(_ v: Double) -> Int { v.isFinite ? Int(v.rounded()) : 0 }

    // MARK: Aus den Aufzeichnungen

    /// Aus der fusionierten Abfahrt. `clipStart` = Beginn des Videos auf der Uhr des Fahrer-Handys, Sekunden seit 1970.
    init(run: FusedRun, report: TurnReport, clipStart: Double, duration: Double, camera: GeoPoint?) {
        let shift = run.startDate.timeIntervalSince1970 - clipStart
        turns = report.turns.filter { min($0.end + shift, duration) - max($0.start + shift, 0) >= 0.3 }.enumerated().map { i, t in
            RideTurn(number: i + 1, start: t.start + shift, end: t.end + shift, left: t.direction == .left,
                     speedIn: t.speedIn * 3.6, speedOut: t.speedOut * 3.6, lean: t.peakLean, radius: t.radius, uncertain: t.uncertain)
        }
        var last = -Double.infinity
        var path: [Place] = []
        for (i, s) in run.samples.enumerated() {
            let t = s.t + shift
            if t >= -2, t <= duration + 2 {
                let c = run.coordinate(of: s)
                path.append(Place(t: t, point: GeoPoint(latitude: c.latitude, longitude: c.longitude), heading: atan2(s.vEast, s.vNorth) * 180 / .pi))
            }
            guard t >= -1, t <= duration + 1, t - last >= 0.09 else { continue }
            last = t
            points.append(RidePoint(t: t, speed: s.horizontalSpeed * 3.6, lean: report.leanTrack.indices.contains(i) ? report.leanTrack[i] : nil))
        }
        self.camera = Self.cameraNotes(path, duration: duration, camera: camera)
        hasTurns = true
    }

    /// Ohne Bewegungssensoren: nur das Tempo der Trackpunkte.
    init(track: [TrackPoint], clipStart: Double, duration: Double, camera: GeoPoint?) {
        let near = track.filter { (-3...(duration + 3)).contains($0.timestamp.timeIntervalSince1970 - clipStart) }
        points = near.map { RidePoint(t: $0.timestamp.timeIntervalSince1970 - clipStart, speed: $0.speed * 3.6) }
        let path = zip(near, near.dropFirst()).map { a, b in
            Place(t: a.timestamp.timeIntervalSince1970 - clipStart, point: a.coordinate, heading: GeoMath.bearing(from: a.coordinate, to: b.coordinate))
        }
        self.camera = Self.cameraNotes(path, duration: duration, camera: camera)
    }

    init(turns: [RideTurn] = [], points: [RidePoint] = [], camera: [String] = [], hasTurns: Bool = false) {
        self.turns = turns
        self.points = points
        self.camera = camera
        self.hasTurns = hasTurns
    }

    private struct Place { var t: Double, point: GeoPoint, heading: Double }

    private static func cameraNotes(_ path: [Place], duration: Double, camera: GeoPoint?) -> [String] {
        guard let camera else { return [] }
        return [0, duration / 2, duration].compactMap { at in
            guard let p = path.min(by: { abs($0.t - at) < abs($1.t - at) }), abs(p.t - at) <= 2 else { return nil }
            let meters = GeoMath.distance(p.point, camera)
            // Näher ist die Richtung wegen der GPS-Genauigkeit Zufall
            if meters < 12 { return "Bei \(whole(at)) s: Kamera ganz nah am Fahrer" }
            let turned = (GeoMath.bearing(from: p.point, to: camera) - p.heading).truncatingRemainder(dividingBy: 360) + 540
            let angle = turned.truncatingRemainder(dividingBy: 360) - 180
            let side = abs(angle) <= 45 ? "vor dem Fahrer" : abs(angle) >= 135 ? "hinter dem Fahrer" : angle > 0 ? "rechts vom Fahrer" : "links vom Fahrer"
            return "Bei \(whole(at)) s: Kamera etwa \(whole(meters / 5) * 5) m entfernt, \(side)"
        }
    }
}

/// Zu welcher Abfahrt ein Clip gehört.
nonisolated enum ClipMatching {
    /// Index der Fahrt, die sich am längsten mit dem Clip überschneidet (mindestens 2 s oder der halbe Clip). Zeiten in Sekunden seit 1970.
    static func best(runs: [(start: Double, end: Double)], clipStart: Double, duration: Double) -> Int? {
        func overlap(_ i: Int) -> Double { min(runs[i].end, clipStart + duration) - max(runs[i].start, clipStart) }
        guard let i = runs.indices.max(by: { overlap($0) < overlap($1) }), overlap(i) >= min(2, duration / 2) else { return nil }
        return i
    }
}
