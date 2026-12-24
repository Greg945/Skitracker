import Foundation

/// Liest Skitage aus GPX-Dateien anderer Apps. GPX kennt je Punkt nur Ort, Höhe und Zeit; Tempo steht, wenn überhaupt, in Erweiterungen
/// mit wechselnden Namen und Einheiten. Deshalb gilt es nur, wenn es zu den Orten passt.
nonisolated enum GPXImport {
    struct File: Sendable {
        /// Programm, das die Datei geschrieben hat.
        var creator: String?
        var readings: [LocationReading]
    }

    enum ImportError: Error, Equatable, LocalizedError {
        case unreadable, noTimes, noAltitudes

        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "Das ist keine lesbare GPX-Datei.")
            case .noTimes: String(localized: "In der Datei fehlen die Uhrzeiten. Exportiere eine Aufzeichnung, keine geplante Route.")
            case .noAltitudes: String(localized: "In der Datei fehlen die Höhen, ohne sie lassen sich keine Abfahrten erkennen.")
            }
        }
    }

    /// Längere Pause = neuer Skitag, s.
    static let dayGap: TimeInterval = 5 * 3600
    /// Angenommene Genauigkeit, wenn die Datei keine nennt, m bzw. m/s.
    static let accuracy = 10.0
    static let speedAccuracy = 0.5

    static func read(_ data: Data) throws -> File {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.shouldProcessNamespaces = true   // liefert die Namen ohne Präfix (gpxtpx:, ns3: …)
        guard parser.parse(), reader.isGPX else { throw ImportError.unreadable }
        var readings = reader.points.compactMap { p -> LocationReading? in
            guard let time = p.time, p.coordinate.isValid else { return nil }
            return LocationReading(timestamp: time, coordinate: p.coordinate, altitude: p.elevation, horizontalAccuracy: p.accuracy ?? accuracy,
                                   verticalAccuracy: nil, speed: p.speed, speedAccuracy: p.speed == nil ? nil : speedAccuracy, course: nil)
        }
        guard !readings.isEmpty else { throw ImportError.noTimes }
        guard readings.count(where: { $0.altitude != nil }) * 2 > readings.count else { throw ImportError.noAltitudes }
        // Einzelne Spuren (je Abfahrt eine) stehen nicht immer in der Reihenfolge der Zeit
        readings.sort { $0.timestamp < $1.timestamp }
        let factor = speedFactor(readings)
        for i in readings.indices {
            readings[i].speed = factor.flatMap { f in readings[i].speed.map { $0 * f } }
            if readings[i].speed == nil { readings[i].speedAccuracy = nil }
        }
        return File(creator: reader.creator, readings: readings)
    }

    /// Je Skitag eine Liste.
    static func days(_ readings: [LocationReading]) -> [[LocationReading]] {
        var out: [[LocationReading]] = []
        for r in readings {
            if let last = out.last?.last, r.timestamp.timeIntervalSince(last.timestamp) <= dayGap { out[out.count - 1].append(r) } else { out.append([r]) }
        }
        return out
    }

    /// Einheit des Tempos aus dem Vergleich mit den Orten: 1 = m/s, 1/3,6 = km/h; nil = passt nicht dazu, dann zählen nur die Orte.
    static func speedFactor(_ readings: [LocationReading]) -> Double? {
        var ratios: [Double] = []
        for i in readings.indices.dropFirst(5) {
            // Über mehrere Punkte, sonst überwiegt das Zittern der Orte
            let a = readings[i - 5], b = readings[i], dt = b.timestamp.timeIntervalSince(a.timestamp)
            guard dt > 0, dt <= 60 else { continue }
            let own = readings[(i - 5)...i].compactMap(\.speed)
            guard own.count == 6 else { continue }
            let moved = GeoMath.distance(a.coordinate, b.coordinate) / dt
            if moved > 3 { ratios.append(own.reduce(0, +) / 6 / moved) }
        }
        guard ratios.count >= 20 else { return nil }
        let ratio = VerticalEstimator.median(ratios)
        return (0.8...1.4).contains(ratio) ? 1 : (2.9...4.6).contains(ratio) ? 1 / 3.6 : nil
    }

    private final class Reader: NSObject, XMLParserDelegate {
        struct Point {
            var coordinate: GeoPoint
            var elevation: Double?
            var time: Date?
            var speed: Double?
            var accuracy: Double?
        }

        var isGPX = false
        var creator: String?
        var points: [Point] = []
        private var point: Point?
        private var text = ""
        private let plain = ISO8601DateFormatter()
        private let fractional: ISO8601DateFormatter = {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return f
        }()

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            text = ""
            switch name {
            case "gpx": isGPX = true; creator = attributes["creator"]
            case "trkpt":
                point = attributes["lat"].flatMap(Double.init).flatMap { lat in
                    attributes["lon"].flatMap(Double.init).map { Point(coordinate: GeoPoint(latitude: lat, longitude: $0)) }
                }
            default:
                // Manche schreiben die Messwerte als Attribute einer Erweiterung
                guard point != nil else { return }
                for (key, value) in attributes { set(key, value) }
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "trkpt" {
                if let point { points.append(point) }
                point = nil
            } else if point != nil {
                let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
                switch name {
                case "ele": point?.elevation = number(value)
                case "time": point?.time = plain.date(from: value) ?? fractional.date(from: value)
                default: set(name, value)
                }
            }
            text = ""
        }

        private func set(_ name: String, _ value: String) {
            guard let v = number(value), v >= 0 else { return }
            switch name.lowercased() {
            case "speed": point?.speed = v
            case "hacc": point?.accuracy = max(v, 1)
            case "hdop": if point?.accuracy == nil { point?.accuracy = max(v * 5, 3) }   // grob: 5 m je Einheit
            default: break
            }
        }

        private func number(_ s: String) -> Double? { Double(s).flatMap { $0.isFinite ? $0 : nil } }
    }
}
