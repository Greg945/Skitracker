import Foundation

/// Wann eine Videodatei (MP4, MOV) aufgenommen wurde. iPhones schreiben den Beginn auf die Sekunde genau hinein. Android trägt
/// die Zeit erst beim Beenden ein, dort zählt also Ende minus Länge.
nonisolated enum VideoTime {
    private static let maxMoov = 32 << 20
    /// Sekunden zwischen 1904 (MP4) und 1970.
    private static let mp4Epoch = 2_082_844_800.0
    private static let year2010 = 1_262_304_000.0
    private static let appleDate = "com.apple.quicktime.creationdate"

    /// Beginn der Aufnahme, Sekunden seit 1970; nil = steht nicht drin.
    static func start(of video: URL) -> Double? {
        guard let file = try? FileHandle(forReadingFrom: video) else { return nil }
        defer { try? file.close() }
        var offset: UInt64 = 0, quickTime = false
        while true {
            guard (try? file.seek(toOffset: offset)) != nil, let head = try? file.read(upToCount: 16), head.count >= 8 else { return nil }
            let h = Bytes(head)
            var size = UInt64(h.u32(0) ?? 0), used: UInt64 = 8
            if size == 1 { size = h.u64(8) ?? 0; used = 16 }
            guard size >= used, size < 1 << 50 else { return nil }   // 0 = bis zum Dateiende, danach kommt kein „moov“ mehr
            switch h.text(4, 4) {
            case "ftyp": quickTime = h.text(8, 4) == "qt  "
            case "moov":
                let count = Int(size - used)
                guard count <= maxMoov, (try? file.seek(toOffset: offset + used)) != nil, let body = try? file.read(upToCount: count), body.count == count else { return nil }
                return read(Bytes(body), quickTime)
            default: break
            }
            offset += size
        }
    }

    private static func read(_ moov: Bytes, _ quickTime: Bool) -> Double? {
        var fromHeader: Double?
        for box in moov.children() {
            // Umgepackte Videos haben den Eintrag eine Ebene tiefer
            let meta = box.type == "udta" ? box.body.children().first { $0.type == "meta" }?.body : box.type == "meta" ? box.body : nil
            if let meta, let t = creationDate(meta) { return plausible(t) }
            guard box.type == "mvhd" else { continue }
            let b = box.body, long = b.data.first == 1
            guard let created = long ? b.u64(4).map(Double.init) : b.u32(4).map(Double.init), let scale = b.u32(long ? 20 : 12), scale > 0,
                  let length = long ? b.u64(24).map(Double.init) : b.u32(16).map(Double.init) else { continue }
            fromHeader = plausible(created - mp4Epoch - (quickTime ? 0 : length / Double(scale)))
        }
        return fromHeader
    }

    private static func creationDate(_ meta: Bytes) -> Double? {
        // In MP4 stehen vor den Kästen vier Byte Version, in MOV nicht
        let boxes = (meta.text(4, 4) == "hdlr" ? meta : Bytes(meta.data.dropFirst(4))).children()
        guard let keys = boxes.first(where: { $0.type == "keys" })?.body, let count = keys.u32(4) else { return nil }
        var at = 8, i: UInt32 = 1
        while i <= count {
            guard let size = keys.u32(at), size >= 8 else { return nil }
            if keys.text(at + 8, Int(size) - 8) == appleDate { break }
            at += Int(size)
            i += 1
        }
        guard i <= count, let list = boxes.first(where: { $0.type == "ilst" })?.body, let item = list.children().first(where: { $0.code == i })?.body,
              let data = item.children().first(where: { $0.type == "data" })?.body, let text = data.text(8, data.data.count - 8) else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZZZZZ"   // liest „+0100“, „+01:00“ und „Z“
        return format.date(from: text)?.timeIntervalSince1970
    }

    private static func plausible(_ t: Double) -> Double? { t > year2010 ? t : nil }

    private struct Bytes {
        let data: Data

        init(_ data: Data) { self.data = Data(data) }   // eigene Kopie, damit der Index bei 0 beginnt

        func u32(_ at: Int) -> UInt32? {
            guard at >= 0, at + 4 <= data.count else { return nil }
            return data[at..<at + 4].reduce(0) { $0 << 8 | UInt32($1) }
        }
        func u64(_ at: Int) -> UInt64? {
            guard let high = u32(at), let low = u32(at + 4) else { return nil }
            return UInt64(high) << 32 | UInt64(low)
        }
        func text(_ at: Int, _ count: Int) -> String? {
            guard at >= 0, count >= 0, at + count <= data.count else { return nil }
            return String(data: data[at..<at + count], encoding: .utf8)
        }
        func children() -> [(type: String?, code: UInt32, body: Bytes)] {
            var out: [(type: String?, code: UInt32, body: Bytes)] = [], at = 0
            while let size = u32(at), let code = u32(at + 4), size >= 8, at + Int(size) <= data.count {
                out.append((text(at + 4, 4), code, Bytes(data[at + 8..<at + Int(size)])))
                at += Int(size)
            }
            return out
        }
    }
}
