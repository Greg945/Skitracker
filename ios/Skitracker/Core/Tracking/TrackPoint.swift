import Foundation

/// Ein gespeicherter, gefilterter Punkt der Aufzeichnung.
nonisolated struct TrackPoint: Hashable, Codable, Sendable {
    var timestamp: Date
    var coordinate: GeoPoint
    /// Fusionierte Höhe (Barometer + GPS), m über Meer.
    var altitude: Double
    /// Geglättete Geschwindigkeit, m/s.
    var speed: Double
    var horizontalAccuracy: Double
    /// Bewegungssensoren seit dem vorigen Punkt (nur mit Technik-Analyse), sonst nil.
    var motion: PointMotion? = nil
}

/// Technik-Werte der Bewegungssensoren zwischen zwei Trackpunkten (siehe `MotionFeatureExtractor`).
nonisolated struct PointMotion: Hashable, Codable, Sendable {
    /// Stärkste Drehrate um die Senkrechte, rad/s; positiv = Linkskurve.
    var yawRate: Double = 0
    /// Wechsel Links/Rechts.
    var turnSwitches: Int = 0
    /// Höchste Gesamtbeschleunigung, g.
    var maxG: Double = 1
    /// Längste Flugzeit eines Sprungs, s (0 = keiner).
    var airtime: Double = 0

    /// Fasst eine weitere Sekunde dazu.
    mutating func add(_ m: MotionReading) {
        if let y = m.yawRate, abs(y) > abs(yawRate) { yawRate = y }
        turnSwitches += m.turnSwitches ?? 0
        if let g = m.maxG { maxG = max(maxG, g) }
        if let a = m.airtime { airtime = max(airtime, a) }
    }
}

/// Kompakte Binärkodierung für viele Punkte (Little Endian). Wird in `TrackChunkRecord`
/// gespeichert und im Backup verwendet.
/// - Version 1: 36 Byte pro Punkt.
/// - Version 2: dazu 16 Byte Bewegungswerte (`PointMotion`, NaN = keine). Nur wenn mindestens ein
///   Punkt des Blocks Bewegungswerte hat, sonst bleibt es bei Version 1.
nonisolated enum TrackPointCodec {
    static let version: UInt8 = 1
    static let motionVersion: UInt8 = 2
    static let bytesPerPoint = 36
    static let bytesPerMotionPoint = 52

    static func encode(_ points: [TrackPoint]) -> Data {
        let withMotion = points.contains { $0.motion != nil }
        var data = Data(capacity: 1 + points.count * (withMotion ? bytesPerMotionPoint : bytesPerPoint))
        data.append(withMotion ? motionVersion : version)
        for p in points {
            append(p.timestamp.timeIntervalSinceReferenceDate, to: &data)
            append(p.coordinate.latitude, to: &data)
            append(p.coordinate.longitude, to: &data)
            append(Float(p.altitude), to: &data)
            append(Float(p.speed), to: &data)
            append(Float(p.horizontalAccuracy), to: &data)
            guard withMotion else { continue }
            let m = p.motion
            append(m.map { Float($0.yawRate) } ?? .nan, to: &data)
            append(m.map { Float($0.turnSwitches) } ?? .nan, to: &data)
            append(m.map { Float($0.maxG) } ?? .nan, to: &data)
            append(m.map { Float($0.airtime) } ?? .nan, to: &data)
        }
        return data
    }

    static func decode(_ data: Data) -> [TrackPoint] {
        guard let first = data.first, first == version || first == motionVersion else { return [] }
        let withMotion = first == motionVersion
        let stride = withMotion ? bytesPerMotionPoint : bytesPerPoint
        let bytes = [UInt8](data.dropFirst())
        let count = bytes.count / stride
        var points: [TrackPoint] = []
        points.reserveCapacity(count)
        for i in 0..<count {
            var o = i * stride
            let t: Double = read(bytes, &o)
            let lat: Double = read(bytes, &o)
            let lon: Double = read(bytes, &o)
            let alt: Float = read(bytes, &o)
            let speed: Float = read(bytes, &o)
            let acc: Float = read(bytes, &o)
            var point = TrackPoint(
                timestamp: Date(timeIntervalSinceReferenceDate: t),
                coordinate: GeoPoint(latitude: lat, longitude: lon),
                altitude: Double(alt), speed: Double(speed), horizontalAccuracy: Double(acc))
            if withMotion {
                let yaw: Float = read(bytes, &o)
                let turns: Float = read(bytes, &o)
                let g: Float = read(bytes, &o)
                let air: Float = read(bytes, &o)
                if !yaw.isNaN {
                    point.motion = PointMotion(yawRate: Double(yaw), turnSwitches: Int(turns),
                                               maxG: Double(g), airtime: Double(air))
                }
            }
            points.append(point)
        }
        return points
    }

    private static func append<T: BitwiseCopyable>(_ value: T, to data: inout Data) {
        withUnsafeBytes(of: value) { data.append(contentsOf: $0) }
    }

    private static func read<T: BitwiseCopyable>(_ bytes: [UInt8], _ offset: inout Int) -> T {
        let size = MemoryLayout<T>.size
        let value = bytes[offset..<offset + size].withUnsafeBytes { $0.loadUnaligned(as: T.self) }
        offset += size
        return value
    }
}
