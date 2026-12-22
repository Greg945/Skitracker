import Compression
import CoreGraphics
import Foundation
import ImageIO

/// Geländehöhe aus der mitgelieferten `terrain.pmtiles` (Mapterhorn, Terrarium-kodierte WebP-Kacheln,
/// bis Zoom 12 ≈ 13 m Raster). Liest PMTiles v3 selbst (Kopf, gzip-Verzeichnisse, Hilbert-Kachel-IDs),
/// ohne Fremdbibliothek; Kacheln werden beim ersten Zugriff dekodiert und im Speicher gehalten.
nonisolated final class TerrainTiles: ElevationModel, @unchecked Sendable {
    private let data: Data
    private let zoom: Int
    private let rootOffset: Int, rootLength: Int
    private let leafOffset: Int
    private let tileDataOffset: Int
    private let lock = NSLock()
    private var tiles: [Int: Grid?] = [:]
    private var directories: [Int: [Entry]] = [:]

    private struct Entry { var tileID: Int; var offset: Int; var length: Int; var runLength: Int }

    /// Dekodierte Kachel: Höhen zeilenweise von Nord nach Süd.
    private struct Grid { var size: Int; var heights: [Float] }

    enum TerrainError: Error { case notPMTiles, unsupported }

    init(url: URL) throws {
        let file = try Data(contentsOf: url, options: .alwaysMapped)
        guard file.count >= 127, file.prefix(7) == Data("PMTiles".utf8), file[7] == 3 else { throw TerrainError.notPMTiles }
        func u64(_ o: Int) -> Int { Int(file.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt64.self) }) }
        data = file
        rootOffset = u64(8); rootLength = u64(16)
        leafOffset = u64(40)
        tileDataOffset = u64(56)
        let internalCompression = file[97], tileType = file[99]
        zoom = Int(file[101])
        guard internalCompression == 2 || internalCompression == 1, tileType == 4 || tileType == 2 else {
            throw TerrainError.unsupported
        }
    }

    /// Lädt das Geländemodell eines Skigebiets aus dem App-Paket (`<id>.terrain.pmtiles`).
    static func bundled(resortID: String, bundle: Bundle = .main) -> TerrainTiles? {
        guard let url = bundle.url(forResource: "\(resortID).terrain", withExtension: "pmtiles") else { return nil }
        return try? TerrainTiles(url: url)
    }

    func elevation(latitude: Double, longitude: Double) -> Double? {
        elevation(latitude: latitude, longitude: longitude, zoom: zoom)
    }

    /// Die Datei enthält je Zoomstufe alle Kacheln, die das Skigebiet berühren; die groben reichen
    /// deshalb viel weiter (Zoom 9 ≈ 50 km, Zoom 7 ≈ 200 km Kantenlänge).
    func coarseElevation(latitude: Double, longitude: Double) -> Double? {
        for z in stride(from: min(9, zoom), through: min(7, zoom), by: -1) {
            if let h = elevation(latitude: latitude, longitude: longitude, zoom: z) { return h }
        }
        return nil
    }

    private func elevation(latitude: Double, longitude: Double, zoom: Int) -> Double? {
        // Pixelkoordinaten in Web-Mercator auf dieser Zoomstufe
        let n = Double(1 << zoom)
        let x = (longitude + 180) / 360 * n
        let latRad = latitude * .pi / 180
        let y = (1 - log(tan(latRad) + 1 / cos(latRad)) / .pi) / 2 * n
        let tx = Int(x.rounded(.down)), ty = Int(y.rounded(.down))
        guard let grid = grid(z: zoom, x: tx, y: ty) else { return nil }
        let px = (x - Double(tx)) * Double(grid.size) - 0.5
        let py = (y - Double(ty)) * Double(grid.size) - 0.5
        let x0 = min(max(Int(px.rounded(.down)), 0), grid.size - 2), y0 = min(max(Int(py.rounded(.down)), 0), grid.size - 2)
        let fx = min(max(px - Double(x0), 0), 1), fy = min(max(py - Double(y0), 0), 1)
        func h(_ i: Int, _ j: Int) -> Double { Double(grid.heights[j * grid.size + i]) }
        let top = h(x0, y0) * (1 - fx) + h(x0 + 1, y0) * fx
        let bottom = h(x0, y0 + 1) * (1 - fx) + h(x0 + 1, y0 + 1) * fx
        return top * (1 - fy) + bottom * fy
    }

    // MARK: Kacheln

    private func grid(z: Int, x: Int, y: Int) -> Grid? {
        let id = Self.tileID(z: z, x: x, y: y)
        lock.lock()
        if let cached = tiles[id] { lock.unlock(); return cached }
        lock.unlock()
        let decoded = findTile(id).flatMap { Self.decode(data.subdata(in: (tileDataOffset + $0.offset)..<(tileDataOffset + $0.offset + $0.length))) }
        lock.lock()
        if tiles.count > 32 { tiles.removeAll() }
        tiles[id] = decoded
        lock.unlock()
        return decoded
    }

    private func findTile(_ id: Int) -> (offset: Int, length: Int)? {
        var dirOffset = rootOffset, dirLength = rootLength
        for _ in 0..<4 {
            let entries = directory(offset: dirOffset, length: dirLength)
            guard let i = Self.lastIndex(entries, atMost: id) else { return nil }
            let e = entries[i]
            if e.runLength > 0 {
                return id < e.tileID + e.runLength ? (e.offset, e.length) : nil
            }
            // Blattverzeichnis
            dirOffset = leafOffset + e.offset
            dirLength = e.length
        }
        return nil
    }

    private static func lastIndex(_ entries: [Entry], atMost id: Int) -> Int? {
        var lo = 0, hi = entries.count - 1, found: Int?
        while lo <= hi {
            let mid = (lo + hi) / 2
            if entries[mid].tileID <= id { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return found
    }

    private func directory(offset: Int, length: Int) -> [Entry] {
        lock.lock()
        if let d = directories[offset] { lock.unlock(); return d }
        lock.unlock()
        let raw = data.subdata(in: offset..<(offset + length))
        let bytes = [UInt8](Self.gunzip(raw) ?? raw)
        var o = 0
        func varint() -> Int {
            var v = 0, shift = 0
            while o < bytes.count {
                let b = bytes[o]; o += 1
                v |= Int(b & 0x7f) << shift
                if b & 0x80 == 0 { break }
                shift += 7
            }
            return v
        }
        let n = varint()
        var entries = [Entry](repeating: Entry(tileID: 0, offset: 0, length: 0, runLength: 0), count: n)
        var last = 0
        for i in 0..<n { last += varint(); entries[i].tileID = last }
        for i in 0..<n { entries[i].runLength = varint() }
        for i in 0..<n { entries[i].length = varint() }
        for i in 0..<n {
            let v = varint()
            entries[i].offset = (v == 0 && i > 0) ? entries[i - 1].offset + entries[i - 1].length : v - 1
        }
        lock.lock()
        directories[offset] = entries
        lock.unlock()
        return entries
    }

    /// PMTiles-Kachel-ID: Kacheln aller kleineren Zoomstufen plus Hilbert-Index.
    static func tileID(z: Int, x: Int, y: Int) -> Int {
        var acc = 0
        for i in 0..<z { acc += 1 << (2 * i) }
        let n = 1 << z
        var d = 0, x = x, y = y
        var s = n / 2
        while s > 0 {
            let rx = (x & s) > 0 ? 1 : 0
            let ry = (y & s) > 0 ? 1 : 0
            d += s * s * ((3 * rx) ^ ry)
            // drehen
            if ry == 0 {
                if rx == 1 { x = s - 1 - x; y = s - 1 - y }
                swap(&x, &y)
            }
            s /= 2
        }
        return acc + d
    }

    /// Terrarium: Höhe = R·256 + G + B/256 − 32768.
    private static func decode(_ tile: Data) -> Grid? {
        guard let source = CGImageSourceCreateWithData(tile as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let w = image.width, h = image.height
        guard w == h, w > 1 else { return nil }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let ok = pixels.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        var heights = [Float](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            let r = Float(pixels[4 * i]), g = Float(pixels[4 * i + 1]), b = Float(pixels[4 * i + 2])
            heights[i] = r * 256 + g + b / 256 - 32768
        }
        return Grid(size: w, heights: heights)
    }

    /// gzip → rohes DEFLATE (Compression kann kein gzip-Kopfteil).
    static func gunzip(_ d: Data) -> Data? {
        let b = [UInt8](d)
        guard b.count > 18, b[0] == 0x1f, b[1] == 0x8b, b[2] == 8 else { return nil }
        let flags = b[3]
        var o = 10
        if flags & 4 != 0 { o += 2 + Int(b[o]) + Int(b[o + 1]) << 8 }
        if flags & 8 != 0 { while o < b.count, b[o] != 0 { o += 1 }; o += 1 }
        if flags & 16 != 0 { while o < b.count, b[o] != 0 { o += 1 }; o += 1 }
        if flags & 2 != 0 { o += 2 }
        guard o < b.count - 8 else { return nil }
        let expected = Int(b[b.count - 4]) | Int(b[b.count - 3]) << 8 | Int(b[b.count - 2]) << 16 | Int(b[b.count - 1]) << 24
        let capacity = max(expected, 64)
        var out = [UInt8](repeating: 0, count: capacity)
        let n = b.withUnsafeBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                compression_decode_buffer(dst.baseAddress!, capacity, src.baseAddress! + o, b.count - o - 8, nil, COMPRESSION_ZLIB)
            }
        }
        return n > 0 ? Data(out.prefix(n)) : nil
    }
}
