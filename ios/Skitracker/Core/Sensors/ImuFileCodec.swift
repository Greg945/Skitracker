import Foundation

/// Binäres Format der IMU-Rohdaten (`.skimotion`, FUSION_PLAN 4.3), Begleitdatei zur `.skireplay`.
/// JSON Lines wären für 50–100 Hz zu groß und zu langsam.
///
/// Kopf (20 Byte): „SKIM“, Version (UInt16), Referenzsystem (UInt16, 0 = xArbitraryZVertical),
/// Rate (Float32, Hz), Startdatum (Float64, Sekunden seit 2001).
/// Danach Blöcke: Flags (UInt8, Bit 0 = LZFSE-komprimiert), Länge der Nutzdaten (UInt32), Nutzdaten:
/// Anker-Datum (Float64), Anker-Laufzeit (Float64), Anzahl (UInt32), dann je Messung 44 Byte:
/// Laufzeit-Versatz zum Anker (Float32), f xyz, ω xyz, q xyzw (je Float32). Alles Little Endian.
/// Ein abgeschnittener letzter Block (Absturz beim Schreiben) wird übersprungen.
nonisolated enum ImuFileCodec {
    static let magic: [UInt8] = Array("SKIM".utf8)
    static let version: UInt16 = 1
    static let headerSize = 20
    static let bytesPerSample = 44
    static let fileExtension = "skimotion"

    struct Header: Hashable, Sendable {
        var version: UInt16 = ImuFileCodec.version
        /// 0 = xArbitraryZVertical
        var referenceFrame: UInt16 = 0
        var sampleRate: Double
        var startDate: Date
    }

    enum DecodeError: Error, Equatable { case notAnImuFile, unsupportedVersion(UInt16) }

    static func encodeHeader(_ h: Header) -> Data {
        var d = Data(magic)
        append(h.version, to: &d)
        append(h.referenceFrame, to: &d)
        append(Float(h.sampleRate), to: &d)
        append(h.startDate.timeIntervalSinceReferenceDate, to: &d)
        return d
    }

    /// Ein Block. `compress`: LZFSE (spart bei Rauschdaten wenig, kostet Rechenzeit; Standard aus).
    static func encodeBlock(_ batch: ImuBatch, compress: Bool = false) -> Data {
        var p = Data(capacity: 20 + batch.samples.count * bytesPerSample)
        append(batch.timestamp.timeIntervalSinceReferenceDate, to: &p)
        append(batch.anchorUptime, to: &p)
        append(UInt32(batch.samples.count), to: &p)
        for s in batch.samples {
            append(Float(s.uptime - batch.anchorUptime), to: &p)
            for v in [s.f.x, s.f.y, s.f.z, s.w.x, s.w.y, s.w.z, s.q.x, s.q.y, s.q.z, s.q.w] {
                append(Float(v), to: &p)
            }
        }
        var flags: UInt8 = 0
        if compress, let c = try? (p as NSData).compressed(using: .lzfse) as Data {
            p = c
            flags = 1
        }
        var out = Data(capacity: p.count + 5)
        out.append(flags)
        append(UInt32(p.count), to: &out)
        out.append(p)
        return out
    }

    static func decodeHeader(_ data: Data) throws -> Header {
        let bytes = [UInt8](data.prefix(headerSize))
        guard bytes.count == headerSize, Array(bytes[0..<4]) == magic else { throw DecodeError.notAnImuFile }
        var o = 4
        let v: UInt16 = read(bytes, &o)
        guard v <= version else { throw DecodeError.unsupportedVersion(v) }
        let frame: UInt16 = read(bytes, &o)
        let rate: Float = read(bytes, &o)
        let start: Double = read(bytes, &o)
        return Header(version: v, referenceFrame: frame, sampleRate: Double(rate),
                      startDate: Date(timeIntervalSinceReferenceDate: start))
    }

    /// Liest die ganze Datei. Für große Dateien `blocks(in:)` mit Zeitfilter nutzen.
    static func decode(_ data: Data) throws -> (header: Header, batches: [ImuBatch]) {
        let header = try decodeHeader(data)
        var batches: [ImuBatch] = []
        forEachBlock(in: data) { batches.append($0); return true }
        return (header, batches)
    }

    /// Nur die Pakete im Zeitraum (± ein Paket Rand). Die Nutzdaten anderer Blöcke werden nicht
    /// entpackt; der Anker steht unkomprimiert vorn, wenn der Block nicht komprimiert ist.
    static func batches(in data: Data, from start: Date, to end: Date) -> [ImuBatch] {
        var out: [ImuBatch] = []
        forEachBlock(in: data, keep: { anchor in
            anchor >= start.addingTimeInterval(-2) && anchor <= end.addingTimeInterval(2)
        }) { out.append($0); return true }
        return out
    }

    /// Geht alle vollständigen Blöcke durch. `keep` filtert vorab nach dem Anker-Datum (nur bei
    /// unkomprimierten Blöcken möglich). `body` gibt false zurück, um abzubrechen.
    static func forEachBlock(in data: Data, keep: ((Date) -> Bool)? = nil, _ body: (ImuBatch) -> Bool) {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            var o = headerSize
            while o + 5 <= raw.count {
                let flags = raw[o]
                let length = Int(raw.loadUnaligned(fromByteOffset: o + 1, as: UInt32.self).littleEndian)
                let start = o + 5
                guard length >= 20, start + length <= raw.count else { return }   // abgeschnitten
                o = start + length
                if flags & 1 == 0, let keep {
                    let anchor = raw.loadUnaligned(fromByteOffset: start, as: Double.self)
                    if !keep(Date(timeIntervalSinceReferenceDate: anchor)) { continue }
                }
                let payload: Data
                if flags & 1 == 1 {
                    let packed = Data(bytes: raw.baseAddress! + start, count: length)
                    guard let p = try? (packed as NSData).decompressed(using: .lzfse) as Data else { continue }
                    payload = p
                } else {
                    payload = Data(bytes: raw.baseAddress! + start, count: length)
                }
                guard let batch = decodePayload(payload) else { continue }
                if let keep, flags & 1 == 1, !keep(batch.timestamp) { continue }
                if !body(batch) { return }
            }
        }
    }

    private static func decodePayload(_ payload: Data) -> ImuBatch? {
        payload.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> ImuBatch? in
            guard raw.count >= 20 else { return nil }
            let anchorDate = raw.loadUnaligned(fromByteOffset: 0, as: Double.self)
            let anchorUptime = raw.loadUnaligned(fromByteOffset: 8, as: Double.self)
            let count = Int(raw.loadUnaligned(fromByteOffset: 16, as: UInt32.self))
            guard 20 + count * bytesPerSample <= raw.count else { return nil }
            var samples: [ImuSample] = []
            samples.reserveCapacity(count)
            for i in 0..<count {
                let base = 20 + i * bytesPerSample
                func f(_ k: Int) -> Double { Double(raw.loadUnaligned(fromByteOffset: base + 4 * k, as: Float.self)) }
                samples.append(ImuSample(
                    uptime: anchorUptime + f(0),
                    f: Vector3(x: f(1), y: f(2), z: f(3)),
                    w: Vector3(x: f(4), y: f(5), z: f(6)),
                    q: Quaternion(x: f(7), y: f(8), z: f(9), w: f(10))))
            }
            return ImuBatch(timestamp: Date(timeIntervalSinceReferenceDate: anchorDate),
                            anchorUptime: anchorUptime, samples: samples)
        }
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
