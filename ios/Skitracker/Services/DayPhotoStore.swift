import ImageIO
import Observation
import UIKit
import UniformTypeIdentifiers

/// Fotos der Skitage als Dateien (`DayPhotos/<Tag>/<Aufnahmezeit in ms>-<Nr>.jpg` in Application Support), nur auf diesem iPhone.
/// Wird der Tag gelöscht, verschwinden sie mit ihm. Nicht im Backup der App, sonst würde es riesig.
@Observable
final class DayPhotoStore {
    struct Photo: Identifiable, Hashable {
        var file: URL
        /// Aufnahmezeit
        var time: Date
        var id: URL { file }
    }

    /// Höchstens so viele je Tag: bei rund 0,5 MB je Foto 15 MB.
    static let limit = 30
    /// Lange Seite der gespeicherten Fotos in Pixeln.
    nonisolated static let maxSide = 1920

    /// Steigt bei jeder Änderung, damit Ansichten neu lesen.
    private(set) var revision = 0
    @ObservationIgnored private let root: URL?

    init(directory: URL?) { root = directory?.appendingPathComponent("DayPhotos") }

    private func folder(_ day: UUID) -> URL? { root?.appendingPathComponent(day.uuidString) }

    /// Die Fotos des Tages, das älteste zuerst.
    func photos(of day: UUID) -> [Photo] {
        _ = revision
        let files = folder(day).flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        return files.filter { $0.pathExtension == "jpg" }.compactMap { f in
            f.lastPathComponent.split(separator: "-").first.flatMap { Double($0) }.map { Photo(file: f, time: Date(timeIntervalSince1970: $0 / 1000)) }
        }.sorted { ($0.time, $0.file.lastPathComponent) < ($1.time, $1.file.lastPathComponent) }
    }

    func room(for day: UUID) -> Int { max(0, Self.limit - photos(of: day).count) }

    /// Verkleinert ein Foto und legt es beim Tag ab. `fallback`: Zeit, wenn im Bild keine steht. false = unlesbar oder voll.
    func add(_ data: Data, to day: UUID, fallback: Date) async -> Bool {
        let small = await Task.detached(priority: .userInitiated) { Self.shrink(data, side: Self.maxSide).map { ($0, Self.takenAt(data)) } }.value
        guard let (jpeg, taken) = small, let folder = folder(day), room(for: day) > 0 else { return false }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let millis = Int(((taken ?? fallback).timeIntervalSince1970 * 1000).rounded())
        var n = 1
        while FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(millis)-\(n).jpg").path) { n += 1 }
        do { try jpeg.write(to: folder.appendingPathComponent("\(millis)-\(n).jpg"), options: .atomic) } catch { return false }
        revision += 1
        return true
    }

    func delete(_ photo: Photo) {
        try? FileManager.default.removeItem(at: photo.file)
        revision += 1
    }

    func deleteAll(of day: UUID) {
        guard let folder = folder(day), FileManager.default.fileExists(atPath: folder.path) else { return }
        try? FileManager.default.removeItem(at: folder)
        revision += 1
    }

    // MARK: Bilder

    /// Bild in höchstens `side` Pixeln, richtig herum gedreht (EXIF).
    nonisolated static func image(_ source: CGImageSource?, side: Int) -> UIImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: side]
        return source.flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }.map { UIImage(cgImage: $0) }
    }

    nonisolated static func image(at file: URL, side: Int) -> UIImage? { image(CGImageSourceCreateWithURL(file as CFURL, nil), side: side) }

    nonisolated static func shrink(_ data: Data, side: Int) -> Data? {
        image(CGImageSourceCreateWithData(data as CFData, nil), side: side)?.jpegData(compressionQuality: 0.84)
    }

    /// Aufnahmezeit aus den Bilddaten, nil wenn sie fehlt (z. B. bei Bildschirmfotos).
    nonisolated static func takenAt(_ data: Data) -> Date? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = info[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f.date(from: text)
    }
}

/// Wo ein Foto entstanden ist: Piste oder Lift zur Aufnahmezeit, nil außerhalb der Fahrten.
nonisolated enum PhotoPlace {
    static func title(at time: Date, segments: [Segment], points: [TrackPoint], resort: Resort?) -> String? {
        guard let segment = segments.first(where: { $0.start <= time && time <= $0.end }) else { return nil }
        let index = points.lastIndex { $0.timestamp <= time }
        let match = index.flatMap { i in segment.matches?.first { $0.key != nil && $0.startIndex <= i && i <= $0.endIndex } }
        return (match?.key ?? segment.primaryKey).flatMap { resort?.title(forGroup: $0) }
    }
}
