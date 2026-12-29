import AVFoundation
import Foundation
import Observation

/// Kamera für die Clips der KI-Technikanalyse. Ohne Ton: Der hilft bei der Technik nicht, und Umstehende bleiben ungehört.
@Observable
final class CoachCamera: NSObject {
    static let maxSeconds = 60.0

    enum Access { case unknown, denied, ready, failed }

    private(set) var access = Access.unknown
    private(set) var isRecording = false
    private(set) var seconds = 0.0
    var problem: String?
    /// Fertiger Clip: Datei, Beginn auf der Uhr dieses iPhones (Sekunden seit 1970), Länge.
    @ObservationIgnored var onFinished: ((URL, Double, Double) -> Void)?

    @ObservationIgnored nonisolated(unsafe) let session = AVCaptureSession()
    @ObservationIgnored private let output = AVCaptureMovieFileOutput()
    @ObservationIgnored private let queue = DispatchQueue(label: "skitracker.coach.camera")
    @ObservationIgnored private var device: AVCaptureDevice?
    @ObservationIgnored private var rotation: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var estimate = StartEstimator()
    @ObservationIgnored private var poll: Task<Void, Never>?

    func start() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else { access = .denied; return }
        if device == nil { configure() }
        guard device != nil else { access = .failed; return }
        access = .ready
        let session = session
        queue.async { if !session.isRunning { session.startRunning() } }
    }

    func stop() {
        if output.isRecording { output.stopRecording() }
        let session = session
        queue.async { if session.isRunning { session.stopRunning() } }
    }

    private func configure() {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: camera) else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = session.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .high
        guard session.canAddInput(input), session.canAddOutput(output) else { return }
        session.addInput(input)
        session.addOutput(output)
        output.maxRecordedDuration = CMTime(seconds: Self.maxSeconds, preferredTimescale: 600)
        output.movieFragmentInterval = .invalid
        if let connection = output.connection(with: .video) {
            if connection.isVideoStabilizationSupported { connection.preferredVideoStabilizationMode = .standard }
            // H.264, damit auch ältere Android-Handys den Clip abspielen; 8 Mbit/s lassen sich noch gut verschicken.
            let keys = output.supportedOutputSettingsKeys(for: connection)
            var settings: [String: Any] = [:]
            if keys.contains(AVVideoCodecKey), output.availableVideoCodecTypes.contains(.h264) { settings[AVVideoCodecKey] = AVVideoCodecType.h264 }
            if !settings.isEmpty, keys.contains(AVVideoCompressionPropertiesKey) { settings[AVVideoCompressionPropertiesKey] = [AVVideoAverageBitRateKey: 8_000_000] }
            if !settings.isEmpty { output.setOutputSettings(settings, for: connection) }
        }
        rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
        device = camera
    }

    /// Zoom, 1 = ohne.
    var zoom: CGFloat { device?.videoZoomFactor ?? 1 }

    func setZoom(_ value: CGFloat) {
        guard let device, (try? device.lockForConfiguration()) != nil else { return }
        device.videoZoomFactor = min(max(value, device.minAvailableVideoZoomFactor), min(device.maxAvailableVideoZoomFactor, 10))
        device.unlockForConfiguration()
    }

    func toggle() {
        if output.isRecording { output.stopRecording(); return }
        guard access == .ready, session.isRunning, !isRecording else { return }
        problem = nil
        seconds = 0
        estimate = StartEstimator()
        // Die App steht immer hochkant; quer gefilmt soll das Video trotzdem richtig liegen.
        if let connection = output.connection(with: .video), let angle = rotation?.videoRotationAngleForHorizonLevelCapture, connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        isRecording = true
        output.startRecording(to: FileManager.default.temporaryDirectory.appending(path: "film-\(UUID().uuidString).mov"), recordingDelegate: self)
        poll = Task { [weak self] in
            while !Task.isCancelled {
                self?.sample()
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    // DEVICE-VERIFY: Wie genau die Startzeit stimmt (beide Handys eine Stoppuhr filmen lassen).
    private func sample() {
        guard output.isRecording else { return }
        let recorded = output.recordedDuration.seconds
        estimate.add(now: Date.now.timeIntervalSince1970, recorded: recorded)
        if recorded.isFinite { seconds = recorded }
    }

    private func finished(_ url: URL, failed: Bool) async {
        poll?.cancel()
        poll = nil
        defer { isRecording = false; try? FileManager.default.removeItem(at: url) }
        guard !failed, let start = estimate.start else { problem = String(localized: "Die Aufnahme ist fehlgeschlagen."); return }
        // Von QuickTime nach MP4 umpacken (ohne neu zu rechnen), damit Android dieselbe Art Datei bekommt.
        let asset = AVURLAsset(url: url)
        let target = url.deletingPathExtension().appendingPathExtension("mp4")
        let length = (try? await asset.load(.duration).seconds) ?? 0
        guard length >= 1 else { problem = String(localized: "Der Clip war zu kurz."); return }
        do {
            guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else { throw CocoaError(.fileWriteUnknown) }
            try await export.export(to: target, as: .mp4)
            onFinished?(target, start, length)
        } catch {
            problem = String(localized: "Der Clip ließ sich nicht speichern. Ist genug Speicher frei?")
        }
    }
}

extension CoachCamera: AVCaptureFileOutputRecordingDelegate {
    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: (any Error)?) {
        // Nach 60 s meldet iOS einen „Fehler“, obwohl die Datei in Ordnung ist.
        let usable = error == nil || ((error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? false)
        Task { @MainActor in await self.finished(outputFileURL, failed: !usable) }
    }
}
