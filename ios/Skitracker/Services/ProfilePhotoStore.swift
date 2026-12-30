import ImageIO
import Observation
import UIKit

/// Eigenes Profilbild: quadratisch zugeschnitten und verkleinert in Application Support. Es verlässt das iPhone nicht.
@Observable
final class ProfilePhotoStore {
    private(set) var image: UIImage?
    @ObservationIgnored private let file: URL?

    init(directory: URL?) {
        file = directory?.appendingPathComponent("profile-photo.jpg")
        image = file.flatMap { UIImage(contentsOfFile: $0.path) }
    }

    /// Bild aus der Mediathek übernehmen. Wirft, wenn es sich nicht lesen oder speichern lässt.
    func set(_ data: Data) async throws {
        let square = await Task.detached(priority: .userInitiated) { Self.squareJPEG(data) }.value
        guard let square, let new = UIImage(data: square) else { throw CocoaError(.fileReadCorruptFile) }
        if let file {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try square.write(to: file, options: .atomic)
        }
        image = new
    }

    func remove() {
        if let file { try? FileManager.default.removeItem(at: file) }
        image = nil
    }

    /// Mitte des Bilds als Quadrat, höchstens `side` Pixel, richtig herum gedreht (EXIF).
    nonisolated static func squareJPEG(_ data: Data, side: Int = 512) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { return nil }
        // Die Grenze gilt für die lange Seite, das Quadrat kommt aus der kurzen.
        let long = min(max(w, h), Int((Double(side) * Double(max(w, h)) / Double(min(w, h))).rounded(.up)))
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: long]
        guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let edge = min(small.width, small.height, side)
        let rect = CGRect(x: (small.width - edge) / 2, y: (small.height - edge) / 2, width: edge, height: edge)
        return small.cropping(to: rect).flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.88) }
    }
}
