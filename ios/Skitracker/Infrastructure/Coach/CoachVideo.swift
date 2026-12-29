import AVFoundation
import CoreImage
import Foundation
import UIKit

/// Macht aus Clip und Messwerten das, was Gemini bekommt: Video mit Datenleiste und ein Diagramm.
nonisolated enum CoachVideo {
    /// Schreibt `video` mit Datenleiste als MP4 (720 Punkte kurze Seite) nach `target`.
    static func prepare(_ video: URL, data: RideData, to target: URL) async throws {
        try? FileManager.default.removeItem(at: target)
        let asset = AVURLAsset(url: video)
        let failure = HeliumError("Das Video ließ sich nicht vorbereiten.")
        let bars = BarCache(data: data)
        // Kurze Seite auf 720: So viel braucht Gemini, und das Hochladen am Berg bleibt kurz.
        let filtered = try? await AVVideoComposition.videoComposition(with: asset, applyingCIFiltersWithHandler: { request in
            let source = request.sourceImage
            let size = scaled(source.extent.size)
            let frame = CGRect(origin: .zero, size: size)
            let picture = source
                .transformed(by: CGAffineTransform(translationX: -source.extent.minX, y: -source.extent.minY))
                .transformed(by: CGAffineTransform(scaleX: size.width / source.extent.width, y: size.height / source.extent.height))
            guard let bar = bars.image(at: request.compositionTime.seconds, width: size.width) else {
                request.finish(with: picture.cropped(to: frame), context: nil)
                return
            }
            let placed = bar.transformed(by: CGAffineTransform(translationX: ((size.width - bar.extent.width) / 2).rounded(), y: (size.height * 0.015).rounded()))
            request.finish(with: placed.composited(over: picture).cropped(to: frame), context: nil)
        })
        // DEVICE-VERIFY: Leiste liegt am unteren Rand, hochkant und quer.
        guard let composition = filtered?.mutableCopy() as? AVMutableVideoComposition,
              let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { throw failure }
        composition.renderSize = scaled(composition.renderSize)
        // HDR-Videos anderer Kameras werden zu normalen Farben, sonst überstrahlt die weiße Schrift.
        composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        export.videoComposition = composition
        do {
            try await export.export(to: target, as: .mp4)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw failure
        }
    }

    /// Kleinere Fassung fürs Verschicken: 720p, H.264. Der Clip hat schon keinen Ton.
    /// DEVICE-VERIFY: Größe je Minute, Hochkant bleibt hochkant.
    static func shrink(_ video: URL, to target: URL) async throws {
        try? FileManager.default.removeItem(at: target)
        guard let export = AVAssetExportSession(asset: AVURLAsset(url: video), presetName: AVAssetExportPreset1280x720) else { throw HeliumError("Das Video ließ sich nicht vorbereiten.") }
        try await export.export(to: target, as: .mp4)
        let sizes = [video, target].map { (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }
        if sizes[1] >= sizes[0] {   // lohnt sich nicht
            try FileManager.default.removeItem(at: target)
            try FileManager.default.copyItem(at: video, to: target)
        }
    }

    /// Fremdes Video übernehmen: ohne Ton, höchstens `maxSeconds`. Das Bild bleibt, wie es ist. Liefert die Länge in s.
    static func importVideo(_ source: URL, to target: URL, maxSeconds: Double) async throws -> Double {
        let failure = HeliumError("Das Video lässt sich nicht öffnen.")
        let asset = AVURLAsset(url: source)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (range, transform) = try? await track.load(.timeRange, .preferredTransform) else { throw failure }
        let length = min(range.duration.seconds, maxSeconds)
        guard length >= 1 else { throw HeliumError("Das Video ist zu kurz.") }
        let silent = AVMutableComposition()
        guard let copy = silent.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw failure }
        do {
            try copy.insertTimeRange(CMTimeRange(start: range.start, duration: CMTime(seconds: length, preferredTimescale: 600)), of: track, at: .zero)
        } catch { throw failure }
        copy.preferredTransform = transform
        // Zuerst nur umpacken. Was nicht in eine MP4-Datei passt, wird neu gerechnet.
        for preset in [AVAssetExportPresetPassthrough, AVAssetExportPreset1920x1080] {
            try? FileManager.default.removeItem(at: target)
            guard let export = AVAssetExportSession(asset: silent, presetName: preset) else { continue }
            if (try? await export.export(to: target, as: .mp4)) != nil { return length }
            try Task.checkCancellation()
        }
        throw failure
    }

    /// Höchstens 720 Punkte auf der kurzen Seite, gerade Zahlen für den Encoder.
    private static func scaled(_ size: CGSize) -> CGSize {
        let k = min(1, 720 / max(1, min(size.width, size.height)))
        return CGSize(width: (size.width * k / 2).rounded() * 2, height: (size.height * k / 2).rounded() * 2)
    }

    /// Zeichnet die Leiste nur neu, wenn sich der Text ändert. AVFoundation fragt von wechselnden Threads aus.
    nonisolated private final class BarCache: @unchecked Sendable {
        private let data: RideData
        private let lock = NSLock()
        private var text = ""
        private var cached: CIImage?

        init(data: RideData) { self.data = data }

        func image(at time: Double, width: CGFloat) -> CIImage? {
            lock.lock()
            defer { lock.unlock() }
            let next = data.bar(at: time)
            if next == text { return cached }
            text = next
            let string = NSAttributedString(string: next, attributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: max(16, width * 0.034), weight: .semibold), .foregroundColor: UIColor.white])
            let inner = string.size()
            let size = CGSize(width: ceil(inner.width) + 24, height: ceil(inner.height) + 12)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let image = UIGraphicsImageRenderer(size: size, format: format).image { c in
                UIColor.black.setFill()
                c.fill(CGRect(origin: .zero, size: size))
                string.draw(at: CGPoint(x: 12, y: 6))
            }
            cached = image.cgImage.map { CIImage(cgImage: $0) }
            return cached
        }
    }

    /// Tempo und Kurvenlage über die Zeit, mit nummerierten Schwüngen. nil ohne Messwerte.
    static func chart(_ data: RideData, duration: Double) -> UIImage? {
        guard data.points.count >= 2, duration > 0 else { return nil }
        let size = CGSize(width: 1200, height: 640), left: CGFloat = 90, right: CGFloat = 1180, bottom: CGFloat = 590, top: CGFloat = 50
        let ink = UIColor(red: 0.08, green: 0.16, blue: 0.31, alpha: 1), blue = UIColor(red: 0.17, green: 0.36, blue: 0.56, alpha: 1)
        let red = UIColor(red: 0.83, green: 0.16, blue: 0.2, alpha: 1), grid = UIColor(red: 0.82, green: 0.86, blue: 0.9, alpha: 1)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        func x(_ t: Double) -> CGFloat { left + CGFloat(t / duration) * (right - left) }
        func write(_ s: String, _ at: CGPoint, color: UIColor = ink, centered: Bool = false) {
            let string = NSAttributedString(string: s, attributes: [.font: UIFont.systemFont(ofSize: 24, weight: .medium), .foregroundColor: color])
            string.draw(at: centered ? CGPoint(x: at.x - string.size().width / 2, y: at.y) : at)
        }
        func line(_ a: CGPoint, _ b: CGPoint) {
            let path = UIBezierPath()
            path.move(to: a)
            path.addLine(to: b)
            grid.setStroke()
            path.stroke()
        }
        let visible = data.points.filter { $0.t >= 0 && $0.t <= duration }
        let hasLean = visible.contains { $0.lean != nil }
        func curve(_ y0: CGFloat, _ y1: CGFloat, _ low: Double, _ high: Double, _ color: UIColor, _ name: String, _ value: (RidePoint) -> Double?) {
            func y(_ v: Double) -> CGFloat { y1 - CGFloat((v - low) / (high - low)) * (y1 - y0) }
            for mark in [low, (low + high) / 2, high] {
                line(CGPoint(x: left, y: y(mark)), CGPoint(x: right, y: y(mark)))
                write("\(Int(mark))", CGPoint(x: 8, y: y(mark) - 14))
            }
            let path = UIBezierPath()
            path.lineWidth = 4
            var pen = false
            for p in visible {
                guard let v = value(p) else { pen = false; continue }
                let point = CGPoint(x: x(p.t), y: y(v))
                if pen { path.addLine(to: point) } else { path.move(to: point) }
                pen = true
            }
            color.setStroke()
            path.stroke()
            write(name, CGPoint(x: left + 8, y: y0), color: color)
        }
        return UIGraphicsImageRenderer(size: size, format: format).image { c in
            UIColor.white.setFill()
            c.fill(CGRect(origin: .zero, size: size))
            for t in data.turns {
                let a = x(max(0, t.start)), b = x(min(duration, t.end))
                (t.left ? UIColor(red: 0.89, green: 0.93, blue: 0.96, alpha: 1) : UIColor(red: 0.99, green: 0.93, blue: 0.91, alpha: 1)).setFill()
                c.fill(CGRect(x: a, y: top, width: b - a, height: bottom - top))
                write("\(t.number)", CGPoint(x: (a + b) / 2, y: 14), centered: true)
            }
            for s in stride(from: 0.0, through: duration, by: duration > 30 ? 5 : duration > 12 ? 2 : 1) {
                line(CGPoint(x: x(s), y: top), CGPoint(x: x(s), y: bottom))
                write("\(Int(s)) s", CGPoint(x: x(s) + 3, y: 600))
            }
            let fastest = (max(20, visible.map(\.speed).max() ?? 20) / 20).rounded(.up) * 20
            curve(top, hasLean ? 290 : bottom, 0, fastest, blue, "Tempo km/h") { $0.speed }
            if hasLean {
                let steepest = (max(30, visible.compactMap { $0.lean.map(abs) }.max() ?? 30) / 10).rounded(.up) * 10
                curve(330, bottom, -steepest, steepest, red, "Kurvenlage Grad (+ links, − rechts)") { $0.lean }
            }
        }
    }
}
