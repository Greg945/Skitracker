import CoreTransferable
import Foundation
import Observation
import UniformTypeIdentifiers

/// Steuert eine Messung im Sensor-Labor: Sensor lesen, alles in einer `SensorSeries` sammeln und
/// höchstens 10× pro Sekunde ein fertiges Bild (`Frame`) für die Ansicht veröffentlichen.
/// Bei 100 Hz würde SwiftUI sonst bei jedem Messwert neu rendern.
@Observable
final class SensorLabModel {
    /// Was die Ansicht zeigt: ausgedünnte Kurven und Kennzahlen.
    struct Frame {
        var curves: [[ChartPoint]] = []
        var latest: [Double] = []
        var stats: [ChannelStats] = []
        var count = 0
        var duration: Double = 0
        var rate: Double?
        /// Zeitachse der Kurven: von … bis (s seit Messbeginn).
        var xRange: ClosedRange<Double> = 0...10
    }

    let sensor: LabSensor
    var rate: Double {
        didSet { if isRunning, rate != oldValue { restartReader() } }
    }
    /// Sichtbarer Zeitraum der Kurven, s.
    var window: Double = 10 {
        didSet { publish() }
    }
    private(set) var isRunning = false
    private(set) var frame = Frame()
    private(set) var isSimulated = false
    private(set) var errorMessage: String?
    private(set) var startDate = Date.now

    @ObservationIgnored private var series: SensorSeries
    @ObservationIgnored private let reader = LabSensorReader()
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private var ticker: Task<Void, Never>?
    /// Zeit der ersten Messung (Sensoruhr) für die Zeitachse.
    @ObservationIgnored private var origin: Date?

    static let windows: [Double] = [5, 10, 30, 60]

    init(sensor: LabSensor) {
        self.sensor = sensor
        rate = sensor.supportsRate ? 50 : 1
        series = SensorSeries(channelCount: sensor.channels.count)
        frame.stats = Array(repeating: ChannelStats(), count: sensor.channels.count)
        reader.onSample = { [weak self] date, values in self?.add(date, values) }
    }

    var hasData: Bool { frame.count > 0 }

    func start() {
        guard !isRunning else { return }
        if series.count == 0 { startDate = .now; origin = nil }
        isRunning = true
        restartReader()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self else { return }
                if self.dirty { self.publish() }
            }
        }
    }

    func pause() {
        reader.stop()
        ticker?.cancel()
        ticker = nil
        isRunning = false
        publish()
    }

    func toggle() { isRunning ? pause() : start() }

    func reset() {
        series.removeAll()
        origin = nil
        startDate = .now
        publish()
    }

    /// CSV der ganzen Messung (nur im Pausenzustand anbieten: dann ändert sich die Reihe nicht).
    var export: SensorCSVExport {
        SensorCSVExport(sensor: sensor, series: series, startDate: startDate)
    }

    // MARK: Intern

    private func restartReader() {
        reader.start(sensor, rate: rate)
        isSimulated = reader.isSimulated
        errorMessage = reader.errorMessage
    }

    private func add(_ date: Date, _ values: [Double]) {
        guard isRunning else { return }
        let origin = self.origin ?? date
        self.origin = origin
        let t = date.timeIntervalSince(origin)
        // Zeitsprünge rückwärts (z. B. GPS-Cache) nicht einsortieren.
        if let last = series.times.last, t < last { return }
        series.append(time: t, values: values)
        dirty = true
        if errorMessage != reader.errorMessage { errorMessage = reader.errorMessage }
    }

    private func publish() {
        dirty = false
        let end = max(series.times.last ?? 0, window)
        var f = Frame()
        f.curves = sensor.channels.indices.map { c in
            sensor.channels[c].charted ? series.window(channel: c, seconds: window) : []
        }
        f.latest = series.latest
        f.stats = series.stats
        f.count = series.count + series.dropped
        f.duration = series.duration
        f.rate = series.rate
        f.xRange = (end - window)...end
        frame = f
    }
}

/// Teilen der Messung als CSV-Datei. Erzeugt den Text erst beim Teilen.
nonisolated struct SensorCSVExport: Transferable {
    let sensor: LabSensor
    let series: SensorSeries
    let startDate: Date

    var fileName: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return "Skitracker_\(sensor.rawValue)_\(f.string(from: startDate)).csv"
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { item in
            Data(item.series.csv(channels: item.sensor.channels, startDate: item.startDate).utf8)
        }
        .suggestedFileName { $0.fileName }
    }
}
