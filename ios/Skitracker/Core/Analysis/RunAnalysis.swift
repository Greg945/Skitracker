import Foundation

/// Feste Farbskala für Geschwindigkeiten. Fest statt je Abfahrt skaliert, damit Farben zwischen
/// Abfahrten und Tagen vergleichbar sind. Farben als Hex, damit Karte (MapLibre) und SwiftUI
/// dieselben Werte nutzen.
nonisolated enum SpeedScale {
    /// (km/h, Farbe) aufsteigend; dazwischen wird linear gemischt.
    static let stops: [(kmh: Double, hex: String)] = [
        (0, "#3b5bdb"),    // blau: Stehen, Ziehweg
        (20, "#15aabf"),   // türkis
        (35, "#40c057"),   // grün
        (50, "#fab005"),   // gelb
        (65, "#fd7e14"),   // orange
        (80, "#e03131"),   // rot: sehr schnell
    ]

    static var maxKmh: Double { stops.last!.kmh }

    /// Farbe als RGB 0…1 für eine Geschwindigkeit in m/s.
    static func rgb(forSpeed speed: Double) -> (r: Double, g: Double, b: Double) {
        let kmh = min(max(speed * 3.6, 0), maxKmh)
        if kmh >= maxKmh { return rgb(hex: stops.last!.hex) }
        guard let hi = stops.firstIndex(where: { $0.kmh >= kmh }), hi > 0 else { return rgb(hex: stops[0].hex) }
        let a = stops[hi - 1], b = stops[hi]
        let f = (kmh - a.kmh) / (b.kmh - a.kmh)
        let ca = rgb(hex: a.hex), cb = rgb(hex: b.hex)
        return (ca.r + (cb.r - ca.r) * f, ca.g + (cb.g - ca.g) * f, ca.b + (cb.b - ca.b) * f)
    }

    static func rgb(hex: String) -> (r: Double, g: Double, b: Double) {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0
        return (Double((v >> 16) & 0xff) / 255, Double((v >> 8) & 0xff) / 255, Double(v & 0xff) / 255)
    }
}

/// Zerlegt eine Abfahrt in Stücke ähnlicher Geschwindigkeit, die auf der Karte eingefärbt werden.
nonisolated enum SpeedHeatmap {
    struct Piece: Hashable, Sendable {
        /// Punktindizes (inklusive); aufeinanderfolgende Stücke teilen sich einen Punkt, damit die Linie
        /// keine Lücken hat.
        var range: ClosedRange<Int>
        /// Mittlere Geschwindigkeit des Stücks, m/s.
        var speed: Double
    }

    /// - Parameters:
    ///   - binWidth: Breite einer Farbstufe in m/s (Standard 3 km/h).
    ///   - maxPoints: längstes Stück, damit lange gleichmäßige Stücke die Farbe nicht verwischen.
    static func pieces(_ points: [TrackPoint], range: ClosedRange<Int>, binWidth: Double = 3 / 3.6,
                       maxPoints: Int = 20) -> [Piece] {
        let r = range.clamped(to: 0...max(points.count - 1, 0))
        guard points.count >= 2, r.count >= 2 else { return [] }
        func bin(_ i: Int) -> Int { Int((points[i].speed / binWidth).rounded()) }
        var out: [Piece] = []
        var start = r.lowerBound
        var sum = 0.0, n = 0
        for i in r {
            if n > 0, bin(i) != bin(start) || i - start >= maxPoints {
                out.append(Piece(range: start...i, speed: sum / Double(n)))
                start = i; sum = 0; n = 0
            }
            sum += points[i].speed; n += 1
        }
        if r.upperBound > start {
            out.append(Piece(range: start...r.upperBound, speed: sum / Double(n)))
        } else if let last = out.popLast() {
            out.append(Piece(range: last.range.lowerBound...r.upperBound, speed: last.speed))
        }
        return out
    }

    /// Index des schnellsten Punkts. Wie bei der Höchstgeschwindigkeit zählt nur, was drei Punkte in
    /// Folge gehalten wurde, damit ein einzelner Ausreißer nicht markiert wird.
    static func fastestIndex(_ points: [TrackPoint], range: ClosedRange<Int>) -> Int? {
        let r = range.clamped(to: 0...max(points.count - 1, 0))
        guard !points.isEmpty, !r.isEmpty else { return nil }
        guard r.count >= 3 else { return r.max { points[$0].speed < points[$1].speed } }
        return (r.lowerBound + 1...r.upperBound - 1).max { a, b in
            held(points, a) < held(points, b)
        }
    }

    /// Stelle, an der die Höchstgeschwindigkeit des Tages gefahren wurde. Schnellere Punkte zählen nicht: Die hat die
    /// Aufzeichnung als Messfehler verworfen, sonst stünde die Spitze an der falschen Stelle.
    static func index(ofTopSpeed top: Double, in points: [TrackPoint]) -> Int? {
        let valid = points.indices.dropFirst().dropLast().filter { held(points, $0) <= top + 0.05 }
        return valid.max { held(points, $0) < held(points, $1) }
    }

    /// Tempo, das um diesen Punkt drei Messungen lang gehalten wurde. Am schnellsten Punkt ist das genau die
    /// Höchstgeschwindigkeit der Abfahrt (`Segment.maxSpeed`), damit beide Anzeigen dieselbe Zahl nennen.
    static func held(_ p: [TrackPoint], _ i: Int) -> Double {
        guard p.indices.contains(i - 1), p.indices.contains(i + 1) else { return p[i].speed }
        return min(p[i - 1].speed, p[i].speed, p[i + 1].speed)
    }
}

/// Höhenprofil: Höhe und Tempo über der Strecke, für Swift Charts ausgedünnt.
nonisolated enum ElevationProfile {
    struct Sample: Hashable, Sendable, Identifiable {
        var index: Int
        /// Strecke ab Beginn, m.
        var distance: Double
        var altitude: Double
        var speed: Double
        var id: Int { index }
    }

    static func samples(_ points: [TrackPoint], range: ClosedRange<Int>, maxSamples: Int = 300) -> [Sample] {
        let r = range.clamped(to: 0...max(points.count - 1, 0))
        guard !points.isEmpty, !r.isEmpty else { return [] }
        var all: [Sample] = []
        all.reserveCapacity(r.count)
        var d = 0.0
        for i in r {
            if i > r.lowerBound { d += GeoMath.distance(points[i - 1].coordinate, points[i].coordinate) }
            all.append(Sample(index: i, distance: d, altitude: points[i].altitude, speed: points[i].speed))
        }
        guard all.count > maxSamples else { return all }
        // Gleichmäßig nach Strecke ausdünnen, erster und letzter Punkt bleiben.
        let step = d / Double(maxSamples - 1)
        var out: [Sample] = [all[0]]
        var next = step
        for s in all.dropFirst() where s.distance >= next {
            out.append(s)
            next = s.distance + step
        }
        if out.last?.index != all.last!.index { out.append(all.last!) }
        return out
    }

    /// Der Punkt des Profils, der einer Strecke am nächsten liegt (Auswahl im Diagramm).
    static func nearest(_ samples: [Sample], toDistance d: Double) -> Sample? {
        samples.min { abs($0.distance - d) < abs($1.distance - d) }
    }

    /// Der Punkt des Profils, der einem Trackpunkt am nächsten liegt (Sprung im ausgedünnten Profil).
    static func nearest(_ samples: [Sample], toIndex i: Int) -> Sample? {
        samples.min { abs($0.index - i) < abs($1.index - i) }
    }
}
