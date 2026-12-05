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
}

/// Kompakte Binärkodierung für viele Punkte (36 Byte pro Punkt, Little Endian).
/// Wird in `TrackChunkRecord` gespeichert und im Backup verwendet.
nonisolated enum TrackPointCodec {
    static let version: UInt8 = 1
    static let bytesPerPoint = 36

    static func encode(_ points: [TrackPoint]) -> Data {
        var data = Data(capacity: 1 + points.count * bytesPerPoint)
        data.append(version)
        for p in points {
            append(p.timestamp.timeIntervalSinceReferenceDate, to: &data)
            append(p.coordinate.latitude, to: &data)
            append(p.coordinate.longitude, to: &data)
            append(Float(p.altitude), to: &data)
            append(Float(p.speed), to: &data)
            append(Float(p.horizontalAccuracy), to: &data)
        }
        return data
    }

    static func decode(_ data: Data) -> [TrackPoint] {
        guard let first = data.first, first == version else { return [] }
        let bytes = [UInt8](data.dropFirst())
        let count = bytes.count / bytesPerPoint
        var points: [TrackPoint] = []
        points.reserveCapacity(count)
        for i in 0..<count {
            var o = i * bytesPerPoint
            let t: Double = read(bytes, &o)
            let lat: Double = read(bytes, &o)
            let lon: Double = read(bytes, &o)
            let alt: Float = read(bytes, &o)
            let speed: Float = read(bytes, &o)
            let acc: Float = read(bytes, &o)
            points.append(TrackPoint(
                timestamp: Date(timeIntervalSinceReferenceDate: t),
                coordinate: GeoPoint(latitude: lat, longitude: lon),
                altitude: Double(alt), speed: Double(speed), horizontalAccuracy: Double(acc)))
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
