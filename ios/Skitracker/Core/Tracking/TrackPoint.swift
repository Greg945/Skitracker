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
    /// Kurvenlage zum Zeitpunkt der stärksten Drehung, Grad, mit Vorzeichen (positiv = links):
    /// atan(v(t)·ω(t)/g) mit dem ungeglätteten Doppler-Tempo zu genau diesem Zeitpunkt
    /// (FUSION_PLAN 6.1). nil = zu langsam oder ältere Daten.
    var lean: Double? = nil
    /// Kurvenradius r = v/|ω| zum selben Zeitpunkt, m (nil = Geradeausfahrt oder zu langsam).
    var radius: Double? = nil
    /// Mittlere Drehrate um die Senkrechte über den Zeitraum, rad/s.
    var meanYawRate: Double? = nil

    /// Fasst eine weitere Sekunde dazu (ohne Kurvenlage; die setzt die Engine mit dem Tempo).
    mutating func add(_ m: MotionReading) {
        if let y = m.yawRate, abs(y) > abs(yawRate) { yawRate = y }
        turnSwitches += m.turnSwitches ?? 0
        if let g = m.maxG { maxG = max(maxG, g) }
        if let a = m.airtime { airtime = max(airtime, a) }
    }

    /// Kurvenlage und Radius aus Drehrate und zeitgleichem Tempo, nil unter `minLeanSpeed`.
    static func lean(speed v: Double, yawRate w: Double, tuning: MotionTuning) -> (lean: Double, radius: Double?)? {
        guard v >= tuning.minLeanSpeed else { return nil }
        let angle = min(atan(abs(v * w) / 9.81) * 180 / .pi, 75)
        let r = abs(w) > 1e-6 ? v / abs(w) : .infinity
        let radius = (tuning.minRadius...tuning.maxRadius).contains(r) ? r : nil
        return (angle * (w >= 0 ? 1 : -1), radius)
    }
}

/// Kompakte Binärkodierung für viele Punkte (Little Endian). Wird in `TrackChunkRecord`
/// gespeichert und im Backup verwendet.
/// - Version 1: 36 Byte pro Punkt.
/// - Version 2: dazu 16 Byte Bewegungswerte (`PointMotion`, NaN = keine). Nur wenn mindestens ein
///   Punkt des Blocks Bewegungswerte hat, sonst bleibt es bei Version 1.
/// - Version 3: dazu 12 Byte Kurvenlage, Radius, mittlere Drehrate (NaN = keine). Schreiben immer
///   v3, sobald Bewegungswerte da sind; v1 und v2 bleiben lesbar.
nonisolated enum TrackPointCodec {
    static let version: UInt8 = 1
    static let motionVersionV2: UInt8 = 2
    static let motionVersion: UInt8 = 3
    static let bytesPerPoint = 36
    static let bytesPerMotionPointV2 = 52
    static let bytesPerMotionPoint = 64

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
            append(m?.lean.map(Float.init) ?? .nan, to: &data)
            append(m?.radius.map(Float.init) ?? .nan, to: &data)
            append(m?.meanYawRate.map(Float.init) ?? .nan, to: &data)
        }
        return data
    }

    static func decode(_ data: Data) -> [TrackPoint] {
        guard let first = data.first, [version, motionVersionV2, motionVersion].contains(first) else { return [] }
        let withMotion = first != version
        let v3 = first == motionVersion
        let stride = v3 ? bytesPerMotionPoint : withMotion ? bytesPerMotionPointV2 : bytesPerPoint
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
                if v3 {
                    let lean: Float = read(bytes, &o)
                    let radius: Float = read(bytes, &o)
                    let mean: Float = read(bytes, &o)
                    if point.motion != nil {
                        point.motion?.lean = lean.isNaN ? nil : Double(lean)
                        point.motion?.radius = radius.isNaN ? nil : Double(radius)
                        point.motion?.meanYawRate = mean.isNaN ? nil : Double(mean)
                    }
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
