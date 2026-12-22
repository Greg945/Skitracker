import Foundation

/// Einstellungen der Sonnen-Berechnung.
nonisolated struct SunTuning: Sendable {
    /// Länge eines Pistenstücks, das als Ganzes in der Sonne oder im Schatten liegt, m.
    var pieceLength = 60.0
    /// Eine Piste gilt als sonnig, wenn mindestens dieser Anteil ihrer Länge in der Sonne liegt.
    var sunnyShare = 0.5
    /// Zeitraster für die Sonnenzeiten, s.
    var step: TimeInterval = 300
    /// Kürzere Sonnenzeiten fallen weg, kürzere Lücken werden überbrückt, s.
    var minimumWindow: TimeInterval = 600
    /// Raster des feinen Geländes (Skigebiet) und des groben (Berge ringsum), m.
    var nearCell = 30.0, farCell = 150.0
    /// So weit reicht der Blick zum Berghorizont, m.
    var horizonDistance = 25_000.0
    /// Augenhöhe über dem Schnee, m.
    var eyeHeight = 2.0
}

/// Sonne auf einer Piste an einem Tag.
nonisolated struct SunDay: Equatable, Sendable {
    /// Zeiten, in denen die Piste überwiegend in der Sonne liegt.
    var windows: [DateInterval]
    /// Anteil der Länge in der Sonne (0…1) im Raster von `step` ab `start`, für den Tagesbalken.
    var shares: [Double]
    var start: Date
    var step: TimeInterval

    var end: Date { start.addingTimeInterval(Double(shares.count) * step) }
    /// Größter Anteil des Tages in der Sonne.
    var maxShare: Double { shares.max() ?? 0 }
    var total: TimeInterval { windows.reduce(0) { $0 + $1.duration } }

    func share(at date: Date) -> Double {
        let i = Int((date.timeIntervalSince(start) / step).rounded(.down))
        return shares.indices.contains(i) ? shares[i] : 0
    }

    func isSunny(at date: Date) -> Bool { windows.contains { $0.start <= date && date < $0.end } }
    /// Nächstes Sonnenfenster nach einem Zeitpunkt.
    func next(after date: Date) -> DateInterval? { windows.first { $0.start > date } }
}

/// Welche Pistenstücke zu einem Zeitpunkt in der Sonne liegen (für Karte und Pistenplan).
nonisolated struct SunSnapshot: Equatable, Sendable {
    var resortID: String
    var date: Date
    var sun: SolarPosition
    /// Zusammenhängende Linien in der Sonne.
    var lit: [[GeoPoint]]
    /// `groupKey` der Pisten, die überwiegend in der Sonne liegen.
    var sunnyGroups: Set<String>

    /// Ort und Zeit bestimmen den Inhalt; die Linien selbst zu vergleichen wäre teuer.
    static func == (a: SunSnapshot, b: SunSnapshot) -> Bool { a.resortID == b.resortID && a.date == b.date }
}

/// Sonne und Bergschatten auf allen Pisten eines Skigebiets. Beim Aufbau wird für jedes Pistenstück der
/// Berghorizont ringsum aus dem Geländemodell bestimmt (rechenintensiv, im Hintergrund aufrufen); danach
/// ist jede Abfrage nur noch ein Vergleich Sonnenhöhe gegen Horizont. Wolken kennt die Rechnung nicht.
nonisolated struct SunExposure: Sendable {
    let resortID: String
    let tuning: SunTuning
    private let center: GeoPoint
    private let pieces: [Piece]
    /// Horizonthöhe in Grad, `azimuths` Werte je Stück.
    private let horizons: [Float]
    private let groups: [String: Group]

    private struct Piece { var line: Int; var points: [GeoPoint]; var length: Double }
    private struct Group { var pieces: [Int]; var length: Double }

    /// Richtungen je Stück (alle 5°).
    private static let azimuths = 72

    init(resort: Resort, terrain: any ElevationModel, tuning: SunTuning = SunTuning()) {
        resortID = resort.id
        self.tuning = tuning
        center = GeoPoint(latitude: resort.manifest.center[1], longitude: resort.manifest.center[0])
        var pieces: [Piece] = []
        var groups: [String: Group] = [:]
        for (i, p) in resort.pistes.enumerated() where !p.isArea && p.line.count >= 2 {
            for points in Self.split(p.line, length: tuning.pieceLength) {
                let length = GeoMath.length(of: points)
                groups[p.groupKey, default: Group(pieces: [], length: 0)].pieces.append(pieces.count)
                groups[p.groupKey]!.length += length
                pieces.append(Piece(line: i, points: points, length: length))
            }
        }
        self.pieces = pieces
        self.groups = groups
        let field = HeightField(points: pieces.flatMap(\.points), center: center, terrain: terrain, tuning: tuning)
        var horizons: [Float] = []
        horizons.reserveCapacity(pieces.count * Self.azimuths)
        for piece in pieces {
            horizons += field.horizon(at: Self.middle(piece.points), count: Self.azimuths)
        }
        self.horizons = horizons
    }

    // MARK: Abfragen

    func snapshot(at date: Date) -> SunSnapshot {
        let sun = SolarPosition(date: date, at: center)
        var lit: [[GeoPoint]] = []
        var lastLine = -1, lastPiece = -2
        for i in pieces.indices where isLit(i, sun) {
            if pieces[i].line == lastLine, i == lastPiece + 1 {
                lit[lit.count - 1] += pieces[i].points.dropFirst()
            } else {
                lit.append(pieces[i].points)
            }
            lastLine = pieces[i].line
            lastPiece = i
        }
        let sunny = groups.filter { share($0.value, sun) >= tuning.sunnyShare }.map(\.key)
        return SunSnapshot(resortID: resortID, date: date, sun: sun, lit: lit, sunnyGroups: Set(sunny))
    }

    /// Sonnenzeiten einer Piste (alle Abschnitte mit diesem `groupKey`) am Kalendertag von `date`.
    func day(forGroup key: String, on date: Date, calendar: Calendar) -> SunDay? {
        guard let group = groups[key], group.length > 0,
              let today = calendar.dateInterval(of: .day, for: date) else { return nil }
        let count = Int(today.duration / tuning.step)
        // Mitte jedes Rasterschritts
        let suns = (0..<count).map {
            SolarPosition(date: today.start.addingTimeInterval((Double($0) + 0.5) * tuning.step), at: center)
        }
        guard let first = suns.firstIndex(where: { $0.elevation > 0 }),
              let last = suns.lastIndex(where: { $0.elevation > 0 }) else {
            return SunDay(windows: [], shares: [], start: today.start, step: tuning.step)
        }
        let shares = suns[first...last].map { share(group, $0) }
        let start = today.start.addingTimeInterval(Double(first) * tuning.step)
        return SunDay(windows: windows(shares, start: start), shares: shares, start: start, step: tuning.step)
    }

    private func windows(_ shares: [Double], start: Date) -> [DateInterval] {
        var out: [DateInterval] = []
        for (i, s) in shares.enumerated() where s >= tuning.sunnyShare {
            let from = start.addingTimeInterval(Double(i) * tuning.step), to = from.addingTimeInterval(tuning.step)
            if let last = out.last, from.timeIntervalSince(last.end) < tuning.minimumWindow {
                out[out.count - 1] = DateInterval(start: last.start, end: to)
            } else {
                out.append(DateInterval(start: from, end: to))
            }
        }
        return out.filter { $0.duration >= tuning.minimumWindow }
    }

    private func share(_ g: Group, _ sun: SolarPosition) -> Double {
        guard sun.elevation > 0, g.length > 0 else { return 0 }
        return g.pieces.reduce(0) { $0 + (isLit($1, sun) ? pieces[$1].length : 0) } / g.length
    }

    private func isLit(_ piece: Int, _ sun: SolarPosition) -> Bool {
        guard sun.elevation > 0 else { return false }
        let n = Self.azimuths
        let a = sun.azimuth / 360 * Double(n)
        let i = Int(a) % n, f = a - a.rounded(.down)
        let lo = Double(horizons[piece * n + i]), hi = Double(horizons[piece * n + (i + 1) % n])
        return sun.elevation > lo * (1 - f) + hi * f
    }

    // MARK: Geometrie

    /// Teilt eine Linie in gleich lange Stücke von höchstens `length` Metern; die Stützpunkte bleiben erhalten.
    static func split(_ line: [GeoPoint], length: Double) -> [[GeoPoint]] {
        let total = GeoMath.length(of: line)
        guard total > 0 else { return [] }
        let target = total / (total / length).rounded(.up)
        var out: [[GeoPoint]] = []
        var current = [line[0]]
        var room = target
        for (a, b) in zip(line, line.dropFirst()) {
            let d = GeoMath.distance(a, b)
            guard d > 0 else { continue }
            var done = 0.0
            while d - done > room + 0.01 {
                done += room
                let cut = interpolate(a, b, done / d)
                current.append(cut)
                out.append(current)
                current = [cut]
                room = target
            }
            current.append(b)
            room -= d - done
        }
        if current.count >= 2 { out.append(current) }
        return out
    }

    private static func middle(_ points: [GeoPoint]) -> GeoPoint {
        var rest = GeoMath.length(of: points) / 2
        for (a, b) in zip(points, points.dropFirst()) {
            let d = GeoMath.distance(a, b)
            if d >= rest, d > 0 { return interpolate(a, b, rest / d) }
            rest -= d
        }
        return points[points.count - 1]
    }

    private static func interpolate(_ a: GeoPoint, _ b: GeoPoint, _ f: Double) -> GeoPoint {
        GeoPoint(latitude: a.latitude + (b.latitude - a.latitude) * f,
                 longitude: a.longitude + (b.longitude - a.longitude) * f)
    }
}

/// Höhenraster in Metern um das Skigebiet: fein bei den Pisten, grob für die Berge ringsum.
/// Einmal aus dem Geländemodell gefüllt, damit die Horizontsuche nur noch Felder liest.
private nonisolated struct HeightField {
    private struct Grid {
        var west: Double, south: Double, cell: Double
        var columns: Int, rows: Int
        /// NaN = keine Daten
        var heights: [Float]

        init(west: Double, south: Double, east: Double, north: Double, cell: Double, height: (Double, Double) -> Double?) {
            self.west = west; self.south = south; self.cell = cell
            columns = max(2, Int((east - west) / cell) + 2)
            rows = max(2, Int((north - south) / cell) + 2)
            heights = [Float](repeating: .nan, count: columns * rows)
            for r in 0..<rows {
                for c in 0..<columns {
                    if let h = height(west + Double(c) * cell, south + Double(r) * cell) { heights[r * columns + c] = Float(h) }
                }
            }
        }

        /// Bilinear; NaN außerhalb oder neben Lücken.
        func height(_ east: Double, _ north: Double) -> Double {
            let x = (east - west) / cell, y = (north - south) / cell
            guard x >= 0, y >= 0, x < Double(columns - 1), y < Double(rows - 1) else { return .nan }
            let c = Int(x), r = Int(y)
            let fx = x - Double(c), fy = y - Double(r)
            let i = r * columns + c
            let bottom = Double(heights[i]) * (1 - fx) + Double(heights[i + 1]) * fx
            let top = Double(heights[i + columns]) * (1 - fx) + Double(heights[i + columns + 1]) * fx
            return bottom * (1 - fy) + top * fy
        }
    }

    private let projection: LocalProjection
    private let near: Grid
    private let far: Grid
    private let tuning: SunTuning

    init(points: [GeoPoint], center: GeoPoint, terrain: any ElevationModel, tuning: SunTuning) {
        self.tuning = tuning
        let projection = LocalProjection(origin: center)
        self.projection = projection
        let m = points.map(projection.project)
        let west = m.map(\.east).min() ?? 0, east = m.map(\.east).max() ?? 0
        let south = m.map(\.north).min() ?? 0, north = m.map(\.north).max() ?? 0
        let margin = 1500.0, reach = tuning.horizonDistance
        near = Grid(west: west - margin, south: south - margin, east: east + margin, north: north + margin, cell: tuning.nearCell) {
            let p = projection.unproject(east: $0, north: $1)
            return terrain.elevation(latitude: p.latitude, longitude: p.longitude)
        }
        far = Grid(west: west - reach, south: south - reach, east: east + reach, north: north + reach, cell: tuning.farCell) {
            let p = projection.unproject(east: $0, north: $1)
            return terrain.coarseElevation(latitude: p.latitude, longitude: p.longitude)
        }
    }

    /// Horizonthöhe (Grad) in `count` Richtungen, beginnend im Norden, im Uhrzeigersinn. Ohne Geländedaten 0.
    func horizon(at p: GeoPoint, count: Int) -> [Float] {
        let o = projection.project(p)
        var ground = near.height(o.east, o.north)
        if ground.isNaN { ground = far.height(o.east, o.north) }
        guard !ground.isNaN else { return [Float](repeating: 0, count: count) }
        let eye = ground + tuning.eyeHeight
        return (0..<count).map { i in
            let a = Double(i) / Double(count) * 2 * .pi
            let dx = sin(a), dy = cos(a)
            var best = 0.0   // Tangens
            var d = tuning.nearCell
            while d <= tuning.horizonDistance {
                let e = o.east + dx * d, n = o.north + dy * d
                var h = near.height(e, n)
                if h.isNaN { h = far.height(e, n) }
                if !h.isNaN {
                    // Erdkrümmung abzüglich Lichtbrechung
                    let drop = d * d / (2 * GeoMath.earthRadius) * 0.87
                    best = max(best, (h - drop - eye) / d)
                }
                d += max(tuning.nearCell, d * 0.04)
            }
            return Float(atan(best).degrees)
        }
    }
}
