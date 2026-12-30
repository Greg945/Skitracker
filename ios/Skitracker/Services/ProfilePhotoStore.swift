import ImageIO
import Observation
import UIKit

/// Eigenes Profilbild: quadratisch zugeschnitten und verkleinert in Application Support. `forFriends` geht verschlüsselt an die Freunde.
@Observable
final class ProfilePhotoStore {
    private(set) var image: UIImage?
    /// Kleine Fassung für die Freunde.
    @ObservationIgnored private(set) var forFriends: SharedPhoto?
    /// Bild gewählt oder entfernt.
    @ObservationIgnored var onChanged: (() -> Void)?
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let smallFile: URL?
    /// Geladene Bilder der Freunde, je Datei mit Stand.
    @ObservationIgnored private var friends: [String: (version: Int, image: UIImage?)] = [:]

    init(directory: URL?) {
        file = directory?.appendingPathComponent("profile-photo.jpg")
        smallFile = directory?.appendingPathComponent("profile-photo-small.jpg")
        image = file.flatMap { UIImage(contentsOfFile: $0.path) }
        if image != nil, let file, let smallFile {
            // Wer das Bild vor den Freunden gewählt hat, hat noch keine kleine Fassung
            let small = (try? Data(contentsOf: smallFile)) ?? (try? Data(contentsOf: file)).flatMap(Self.smallJPEG)
            forFriends = small.map(SharedPhoto.init)
            if let small, !FileManager.default.fileExists(atPath: smallFile.path) { try? small.write(to: smallFile, options: .atomic) }
        }
    }

    /// Bild eines Freunds. Es kommt von einem anderen Handy, deshalb nichts Großes auspacken.
    func friendImage(_ id: String, version: Int?, file: URL?) -> UIImage? {
        guard let version, let file else { return nil }
        if let known = friends[id], known.version == version { return known.image }
        let image = (try? Data(contentsOf: file)).flatMap { Self.pixels($0) }.flatMap { $0.w <= 1024 && $0.h <= 1024 ? UIImage(contentsOfFile: file.path) : nil }
        friends[id] = (version, image)
        return image
    }

    /// Bild aus der Mediathek übernehmen. Wirft, wenn es sich nicht lesen oder speichern lässt.
    func set(_ data: Data) async throws {
        let square = await Task.detached(priority: .userInitiated) { Self.squareJPEG(data) }.value
        guard let square, let new = UIImage(data: square) else { throw CocoaError(.fileReadCorruptFile) }
        let small = await Task.detached(priority: .userInitiated) { Self.smallJPEG(square) }.value
        if let file {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try square.write(to: file, options: .atomic)
        }
        if let smallFile {
            try? FileManager.default.removeItem(at: smallFile)
            try? small?.write(to: smallFile, options: .atomic)
        }
        image = new
        forFriends = small.map(SharedPhoto.init)
        onChanged?()
    }

    func remove() {
        for f in [file, smallFile].compactMap({ $0 }) { try? FileManager.default.removeItem(at: f) }
        image = nil
        forFriends = nil
        onChanged?()
    }

    /// Fassung für die Freunde, klein genug für den Server.
    nonisolated static func smallJPEG(_ data: Data) -> Data? {
        for quality in [0.85, 0.7, 0.5, 0.3] {
            if let jpeg = squareJPEG(data, side: SharedPhoto.side, quality: quality), jpeg.count <= SharedPhoto.maxBytes { return jpeg }
        }
        return nil
    }

    private nonisolated static func pixels(_ data: Data) -> (w: Int, h: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { return nil }
        return (w, h)
    }

    /// Mitte des Bilds als Quadrat, höchstens `side` Pixel, richtig herum gedreht (EXIF).
    nonisolated static func squareJPEG(_ data: Data, side: Int = 512, quality: CGFloat = 0.88) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let (w, h) = pixels(data) else { return nil }
        // Die Grenze gilt für die lange Seite, das Quadrat kommt aus der kurzen.
        let long = min(max(w, h), Int((Double(side) * Double(max(w, h)) / Double(min(w, h))).rounded(.up)))
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: long]
        guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let edge = min(small.width, small.height, side)
        let rect = CGRect(x: (small.width - edge) / 2, y: (small.height - edge) / 2, width: edge, height: edge)
        return small.cropping(to: rect).flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: quality) }
    }
}
