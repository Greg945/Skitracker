import Foundation

/// Ein Skitag als FIT-Datei (Format von Garmin), z. B. zum Hochladen bei Strava. FIT statt GPX, weil nur dort die Sportart
/// eindeutig in der Datei steht: Strava liest sie aus `session.sport`.
///
/// Aufbau: Kopf (14 Byte), dann Nachrichten (je Art eine Definition, danach die Werte, Little Endian), am Ende eine Prüfsumme.
nonisolated struct FITActivity: Sendable {
    enum Sport: String, CaseIterable, Identifiable, Sendable {
        case ski, snowboard

        var id: String { rawValue }
        /// Wert von `sport` im FIT-Profil.
        var fitValue: UInt8 {
            switch self {
            case .ski: 13
            case .snowboard: 14
            }
        }
    }

    var points: [TrackPoint]
    var sport: Sport
    /// Kennzahlen des Tages wie in der App, damit überall dieselben Zahlen stehen. Meter und m/s.
    var distance: Double
    var ascent: Double
    var descent: Double
    var maxSpeed: Double

    static func fileName(for date: Date, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        // Mit Uhrzeit: Strava erkennt Dateien auch am Namen, und ein Tag kann zwei Aufzeichnungen haben.
        f.dateFormat = "yyyy-MM-dd_HHmm"
        return "Skitag_\(f.string(from: date)).fit"
    }

    /// nil bei weniger als zwei brauchbaren Punkten.
    func data(timeZone: TimeZone = .current) -> Data? {
        let records = self.records()
        guard let first = records.first, let last = records.last, last.time > first.time else { return nil }
        let duration = UInt32(last.time - first.time) * 1000
        let average = UInt16(clamping: Int((last.distance / Double(last.time - first.time) * 1000).rounded()))
        let top = UInt16(clamping: Int((maxSpeed * 1000).rounded()))
        let up = UInt16(clamping: Int(ascent.rounded())), down = UInt16(clamping: Int(descent.rounded()))
        let meters = Self.centimeters(last.distance)

        var w = Writer()
        // file_id: Aktivität, Hersteller „development“
        w.define(0, message: 0, [(0, .enumeration), (1, .uint16), (2, .uint16), (3, .uint32z), (4, .uint32)])
        w.write(0, [4, 255, 1, Int64(first.time), Int64(first.time)])
        // event: Uhr läuft
        w.define(1, message: 21, [(253, .uint32), (0, .enumeration), (1, .enumeration)])
        w.write(1, [Int64(first.time), 0, 0])
        // record: Zeit, Ort, Höhe, Strecke, Tempo
        w.define(2, message: 20, [(253, .uint32), (0, .sint32), (1, .sint32), (2, .uint16), (5, .uint32), (6, .uint16)])
        for r in records {
            w.write(2, [Int64(r.time), Int64(r.latitude), Int64(r.longitude), Int64(r.altitude), Int64(Self.centimeters(r.distance)), Int64(r.speed)])
        }
        w.write(1, [Int64(last.time), 0, 4])
        // lap
        w.define(3, message: 19, [(254, .uint16), (253, .uint32), (0, .enumeration), (1, .enumeration), (2, .uint32), (3, .sint32), (4, .sint32),
                                  (7, .uint32), (8, .uint32), (9, .uint32), (13, .uint16), (14, .uint16), (21, .uint16), (22, .uint16), (25, .enumeration)])
        w.write(3, [0, Int64(last.time), 9, 1, Int64(first.time), Int64(first.latitude), Int64(first.longitude),
                    Int64(duration), Int64(duration), Int64(meters), Int64(average), Int64(top), Int64(up), Int64(down), Int64(sport.fitValue)])
        // session
        w.define(4, message: 18, [(254, .uint16), (253, .uint32), (0, .enumeration), (1, .enumeration), (2, .uint32), (3, .sint32), (4, .sint32),
                                  (5, .enumeration), (6, .enumeration), (7, .uint32), (8, .uint32), (9, .uint32), (14, .uint16), (15, .uint16),
                                  (22, .uint16), (23, .uint16), (25, .uint16), (26, .uint16), (28, .enumeration)])
        w.write(4, [0, Int64(last.time), 8, 1, Int64(first.time), Int64(first.latitude), Int64(first.longitude),
                    Int64(sport.fitValue), 0, Int64(duration), Int64(duration), Int64(meters), Int64(average), Int64(top),
                    Int64(up), Int64(down), 0, 1, 0])
        // activity, mit der Ortszeit
        let offset = timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(last.time) + Self.epoch))
        w.define(5, message: 34, [(253, .uint32), (0, .uint32), (1, .uint16), (2, .enumeration), (3, .enumeration), (4, .enumeration), (5, .uint32)])
        w.write(5, [Int64(last.time), Int64(duration), 1, 0, 26, 1, Int64(last.time) + Int64(offset)])
        return w.file()
    }

    // MARK: Werte

    /// FIT zählt Sekunden ab dem 31.12.1989, 0 Uhr UTC.
    static let epoch: TimeInterval = 631_065_600

    private struct Record {
        var time: UInt32
        var latitude: Int32
        var longitude: Int32
        var altitude: UInt16
        var distance: Double
        var speed: UInt16
    }

    /// Höchstens ein Punkt je Sekunde (feiner kennt FIT die Zeit nicht), Strecke fortlaufend bis zur Strecke des Tages.
    private func records() -> [Record] {
        let usable = points.filter {
            $0.coordinate.latitude.isFinite && $0.coordinate.longitude.isFinite && $0.altitude.isFinite && $0.speed.isFinite
                && $0.timestamp.timeIntervalSince1970 >= Self.epoch
        }
        var steps: [Double] = []
        steps.reserveCapacity(usable.count)
        for (i, p) in usable.enumerated() {
            guard i > 0 else { steps.append(0); continue }
            let q = usable[i - 1], dt = p.timestamp.timeIntervalSince(q.timestamp)
            // Aus dem Tempo, denn die Orte zittern im Stand. Über eine Lücke zählt die Luftlinie.
            steps.append(dt <= 0 ? 0 : dt <= GapDistance.shortStep ? (q.speed + p.speed) / 2 * dt : GeoMath.distance(q.coordinate, p.coordinate))
        }
        let raw = steps.reduce(0, +), scale = raw > 0 && distance > 0 ? distance / raw : 1
        var out: [Record] = [], driven = 0.0
        for (p, step) in zip(usable, steps) {
            driven += step * scale
            let time = UInt32(clamping: Int(p.timestamp.timeIntervalSince1970 - Self.epoch))
            if let last = out.last, time <= last.time {
                // Die Strecke des ausgelassenen Punkts bleibt erhalten.
                if time == last.time { out[out.count - 1].distance = driven }
                continue
            }
            out.append(Record(time: time, latitude: Self.semicircles(p.coordinate.latitude), longitude: Self.semicircles(p.coordinate.longitude),
                              altitude: UInt16(clamping: Int(((p.altitude + 500) * 5).rounded())), distance: driven,
                              speed: UInt16(clamping: Int((max(p.speed, 0) * 1000).rounded()))))
        }
        return out
    }

    private static func semicircles(_ degrees: Double) -> Int32 { Int32(clamping: Int((degrees * 2_147_483_648 / 180).rounded())) }
    private static func centimeters(_ meters: Double) -> UInt32 { UInt32(clamping: Int((meters * 100).rounded())) }

    // MARK: Datei

    private enum BaseType: UInt8 {
        case enumeration = 0x00, uint16 = 0x84, sint32 = 0x85, uint32 = 0x86, uint32z = 0x8C

        var size: Int {
            switch self {
            case .enumeration: 1
            case .uint16: 2
            case .sint32, .uint32, .uint32z: 4
            }
        }
    }

    private struct Writer {
        private var body: [UInt8] = []
        private var sizes: [UInt8: [Int]] = [:]

        mutating func define(_ local: UInt8, message: UInt16, _ fields: [(number: UInt8, type: BaseType)]) {
            body += [0x40 | local, 0, 0]
            append(Int64(message), size: 2)
            body.append(UInt8(fields.count))
            for f in fields { body += [f.number, UInt8(f.type.size), f.type.rawValue] }
            sizes[local] = fields.map(\.type.size)
        }

        mutating func write(_ local: UInt8, _ values: [Int64]) {
            let sizes = sizes[local] ?? []
            assert(sizes.count == values.count)
            body.append(local)
            for (value, size) in zip(values, sizes) { append(value, size: size) }
        }

        private mutating func append(_ value: Int64, size: Int) {
            for i in 0..<size { body.append(UInt8(truncatingIfNeeded: value >> (8 * i))) }
        }

        func file() -> Data {
            // Kopf: Länge, Protokoll 2.0, Profil 21.40, Länge der Daten, „.FIT“, Prüfsumme des Kopfs
            var out: [UInt8] = [14, 0x20, UInt8(2140 & 0xFF), UInt8(2140 >> 8)]
            for i in 0..<4 { out.append(UInt8(truncatingIfNeeded: body.count >> (8 * i))) }
            out += Array(".FIT".utf8)
            out += Self.bytes(FITActivity.crc(out))
            out += body
            out += Self.bytes(FITActivity.crc(out))
            return Data(out)
        }

        private static func bytes(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8)] }
    }

    /// Prüfsumme nach dem FIT-Protokoll (CRC-16, je 4 Bit).
    static func crc(_ bytes: some Sequence<UInt8>) -> UInt16 {
        let table: [UInt16] = [0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401, 0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400]
        var crc: UInt16 = 0
        for byte in bytes {
            for nibble in [byte & 0xF, byte >> 4] {
                crc = (crc >> 4) ^ table[Int(crc & 0xF)] ^ table[Int(nibble)]
            }
        }
        return crc
    }
}
