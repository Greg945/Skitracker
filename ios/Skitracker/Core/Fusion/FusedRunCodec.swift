import Foundation

/// Binärformat einer fusionierten Abfahrt (`FusedRunRecord.payload`, Backup).
/// Version (UInt8), Länge (UInt32) + JSON-Kopf (Start, Ursprung, Qualität, Verfahrensversion),
/// Anzahl (UInt32), je Messung Float32: t, ENU, v ENU, Quaternion xyzw, σ ENU, Körpertempo (Version 1:
/// 15 × 4 = 60 Byte), ab Version 2 dazu IMU-Querkraft und -Kraft nach oben (NaN = keine), 68 Byte.
/// ENU relativ zum Ursprung, daher reicht Float32 (mm-genau über einige km).
nonisolated enum FusedRunCodec {
    static let version: UInt8 = 2
    static let bytesPerSample = 68
    static func bytesPerSample(version: UInt8) -> Int { version == 1 ? 60 : 68 }

    private struct Header: Codable {
        var startDate: Date
        var frame: LocalFrame
        var quality: FusedRun.Quality
        var algorithmVersion: Int
    }

    static func encode(_ run: FusedRun) -> Data {
        let header = Header(startDate: run.startDate, frame: run.frame, quality: run.quality,
                            algorithmVersion: run.algorithmVersion)
        let json = (try? JSONEncoder().encode(header)) ?? Data()
        var d = Data(capacity: 9 + json.count + run.samples.count * bytesPerSample)
        d.append(version)
        append(UInt32(json.count), to: &d)
        d.append(json)
        append(UInt32(run.samples.count), to: &d)
        for s in run.samples {
            for v in [s.t, s.east, s.north, s.up, s.vEast, s.vNorth, s.vUp,
                      s.attitude.x, s.attitude.y, s.attitude.z, s.attitude.w,
                      s.sigmaEast, s.sigmaNorth, s.sigmaUp, s.bodySpeed,
                      s.imuForceLateral ?? .nan, s.imuForceUp ?? .nan] {
                append(Float(v), to: &d)
            }
        }
        return d
    }

    static func decode(_ data: Data) -> FusedRun? {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> FusedRun? in
            guard raw.count >= 9, raw[0] == 1 || raw[0] == version else { return nil }
            let size = bytesPerSample(version: raw[0])
            let jsonLength = Int(raw.loadUnaligned(fromByteOffset: 1, as: UInt32.self))
            guard 5 + jsonLength + 4 <= raw.count else { return nil }
            let json = Data(bytes: raw.baseAddress! + 5, count: jsonLength)
            guard let header = try? JSONDecoder().decode(Header.self, from: json) else { return nil }
            var o = 5 + jsonLength
            let count = Int(raw.loadUnaligned(fromByteOffset: o, as: UInt32.self))
            o += 4
            guard o + count * size <= raw.count else { return nil }
            var samples: [FusedRun.Sample] = []
            samples.reserveCapacity(count)
            for i in 0..<count {
                let b = o + i * size
                func f(_ k: Int) -> Double { Double(raw.loadUnaligned(fromByteOffset: b + 4 * k, as: Float.self)) }
                func optional(_ k: Int) -> Double? { size > 4 * k ? (f(k).isNaN ? nil : f(k)) : nil }
                samples.append(FusedRun.Sample(
                    t: f(0), east: f(1), north: f(2), up: f(3), vEast: f(4), vNorth: f(5), vUp: f(6),
                    attitude: Quaternion(x: f(7), y: f(8), z: f(9), w: f(10)),
                    sigmaEast: f(11), sigmaNorth: f(12), sigmaUp: f(13), bodySpeed: f(14),
                    imuForceLateral: optional(15), imuForceUp: optional(16)))
            }
            return FusedRun(startDate: header.startDate, frame: header.frame, samples: samples,
                            quality: header.quality, algorithmVersion: header.algorithmVersion)
        }
    }

    private static func append<T: BitwiseCopyable>(_ value: T, to data: inout Data) {
        withUnsafeBytes(of: value) { data.append(contentsOf: $0) }
    }
}
