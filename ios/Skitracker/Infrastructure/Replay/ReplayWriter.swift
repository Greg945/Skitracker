import Foundation

/// Schreibt Sensorereignisse im Replay-Format (`.skireplay`, JSON Lines), das `ReplayParser` liest.
/// Reine Umwandlung ohne Datei, damit sie testbar ist (Hin- und Rückweg).
nonisolated struct ReplayEncoder: Sendable {
    let startDate: Date

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()

    func headerLine(name: String, source: String, imuFile: String? = nil) -> String {
        let header = Header(type: "header", version: ReplayParser.supportedVersion, name: name,
                            startDate: startDate, source: source, imuFile: imuFile)
        return Self.string(header)
    }

    func line(for event: SensorEvent) -> String {
        var r = Record(t: Self.round(event.timestamp.timeIntervalSince(startDate), 3), type: "")
        switch event {
        case .location(let l):
            r.type = "location"
            r.lat = Self.round(l.coordinate.latitude, 7)
            r.lon = Self.round(l.coordinate.longitude, 7)
            r.alt = l.altitude.map { Self.round($0, 2) }
            r.hAcc = Self.round(l.horizontalAccuracy, 2)
            r.vAcc = l.verticalAccuracy.map { Self.round($0, 2) }
            r.speed = l.speed.map { Self.round($0, 3) }
            r.speedAcc = l.speedAccuracy.map { Self.round($0, 3) }
            r.course = l.course.map { Self.round($0, 1) }
            r.courseAcc = l.courseAccuracy.map { Self.round($0, 1) }
        case .altitude(let a):
            r.type = "altitude"
            r.rel = Self.round(a.relativeAltitude, 3)
            r.pressure = a.pressure.map { Self.round($0, 4) }
        case .activity(let a):
            r.type = "activity"
            r.activity = a.kind.rawValue
            r.confidence = a.confidence.rawValue
            r.since = a.since.map { Self.round($0.timeIntervalSince(startDate), 1) }
        case .absoluteAltitude(let a):
            r.type = "absAltitude"
            r.alt = Self.round(a.altitude, 2)
            r.acc = Self.round(a.accuracy, 2)
            r.prec = Self.round(a.precision, 2)
        case .motion(let m):
            r.type = "motion"
            r.peak = Self.round(m.peakAcceleration, 3)
            r.rms = Self.round(m.vibration, 3)
            r.rot = Self.round(m.rotation, 3)
            r.n = m.sampleCount
            r.yaw = m.yawRate.map { Self.round($0, 3) }
            r.turns = m.turnSwitches
            r.maxG = m.maxG.map { Self.round($0, 3) }
            r.minG = m.minG.map { Self.round($0, 3) }
            r.air = m.airtime.map { Self.round($0, 2) }
            r.yawMean = m.meanYawRate.map { Self.round($0, 3) }
            r.yawAngle = m.yawAngle.map { Self.round($0, 3) }
            r.peakAge = m.peakAge.map { Self.round($0, 2) }
        case .imu(let b):
            // Rohdaten stehen in der Begleitdatei (`.skimotion`); hier nur ein Hinweis, den der Parser überspringt.
            r.type = "imu"
            r.n = b.samples.count
        }
        return Self.string(r)
    }

    private static func round(_ value: Double, _ digits: Int) -> Double {
        let f = pow(10, Double(digits))
        return (value * f).rounded() / f
    }

    private static func string(_ value: some Encodable) -> String {
        (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    private struct Header: Encodable {
        var type: String
        var version: Int
        var name: String
        var startDate: Date
        var source: String
        var imuFile: String?
    }

    /// Gleiche Schlüssel wie `ReplayParser.RawRecord`; nil-Werte fallen weg.
    private struct Record: Encodable {
        var t: TimeInterval
        var type: String
        var lat: Double?, lon: Double?, alt: Double?
        var hAcc: Double?, vAcc: Double?
        var speed: Double?, speedAcc: Double?, course: Double?, courseAcc: Double?
        var rel: Double?, pressure: Double?
        var activity: String?, confidence: String?, since: Double?
        var acc: Double?, prec: Double?
        var peak: Double?, rms: Double?, rot: Double?, n: Int?
        var yaw: Double?, turns: Int?, maxG: Double?, minG: Double?, air: Double?
        var yawMean: Double?, yawAngle: Double?, peakAge: Double?
    }
}

/// Schreibt während einer echten Aufzeichnung alle Rohdaten der Sensoren mit, als Replay-Datei in
/// „Dokumente/Replays“. So lässt sich ein echter Skitag später im Simulator nachspielen und die
/// Erkennung daran nachjustieren. Gepuffert: geschrieben wird höchstens alle 30 s (Akku).
/// IMU-Rohdaten (`.imu`) landen in der binären Begleitdatei `<name>.skimotion` (FUSION_PLAN 4.3),
/// die erst beim ersten Paket entsteht.
final class RawSensorRecorder {
    let url: URL
    /// Begleitdatei für IMU-Rohdaten (existiert erst, wenn Pakete kamen).
    let imuURL: URL
    private let encoder: ReplayEncoder
    private let startDate: Date
    private var buffer: [String] = []
    private var lastFlush = Date.now
    private var handle: FileHandle?
    private var imuWriter: ImuFileWriter?
    private(set) var lineCount = 0
    private(set) var imuSampleCount = 0

    static let flushInterval: TimeInterval = 30
    static let flushLineLimit = 300

    /// Dateiname ohne Endung für einen Startzeitpunkt (auch zum Wiederfinden der Datei eines Tages).
    static func baseName(for startDate: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return "Rohdaten_" + formatter.string(from: startDate)
    }

    init(directory: URL, startDate: Date = .now, source: String = "iPhone") throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileName = Self.baseName(for: startDate)
        let name = fileName.replacingOccurrences(of: "_", with: " ")
        url = directory.appending(path: fileName + "." + ReplayCatalog.fileExtension)
        imuURL = directory.appending(path: fileName + "." + ImuFileCodec.fileExtension)
        self.startDate = startDate
        encoder = ReplayEncoder(startDate: startDate)
        let header = encoder.headerLine(name: name, source: source, imuFile: imuURL.lastPathComponent) + "\n"
        try Data(header.utf8).write(to: url)
        handle = try FileHandle(forWritingTo: url)
        _ = try handle?.seekToEnd()
    }

    func record(_ event: SensorEvent) {
        if case .imu(let batch) = event {
            recordIMU(batch)
            return
        }
        buffer.append(encoder.line(for: event))
        lineCount += 1
        if buffer.count >= Self.flushLineLimit || Date.now.timeIntervalSince(lastFlush) >= Self.flushInterval {
            flush()
        }
    }

    private func recordIMU(_ batch: ImuBatch) {
        if imuWriter == nil {
            let rate = batch.samples.count > 1
                ? Double(batch.samples.count - 1) / max(batch.samples.last!.uptime - batch.samples.first!.uptime, 1e-3)
                : 0
            imuWriter = try? ImuFileWriter(url: imuURL, header: .init(sampleRate: rate.rounded(), startDate: startDate))
        }
        imuWriter?.append(batch)
        imuSampleCount += batch.samples.count
    }

    func flush() {
        lastFlush = .now
        imuWriter?.flush()
        guard !buffer.isEmpty, let handle else { return }
        let data = Data((buffer.joined(separator: "\n") + "\n").utf8)
        buffer.removeAll(keepingCapacity: true)
        try? handle.write(contentsOf: data)
    }

    func close() {
        flush()
        imuWriter?.close()
        imuWriter = nil
        try? handle?.close()
        handle = nil
    }

    deinit { try? handle?.close() }
}

/// Schreibt `.skimotion` blockweise, gepuffert (höchstens alle 30 s auf die Platte).
final class ImuFileWriter {
    let url: URL
    private var handle: FileHandle?
    private var pending = Data()
    private var lastFlush = Date.now
    static let flushInterval: TimeInterval = 30
    static let flushBytes = 512 * 1024

    init(url: URL, header: ImuFileCodec.Header) throws {
        self.url = url
        if !FileManager.default.fileExists(atPath: url.path) {
            try ImuFileCodec.encodeHeader(header).write(to: url)
        }
        handle = try FileHandle(forWritingTo: url)
        _ = try handle?.seekToEnd()
    }

    func append(_ batch: ImuBatch) {
        pending.append(ImuFileCodec.encodeBlock(batch))
        if pending.count >= Self.flushBytes || Date.now.timeIntervalSince(lastFlush) >= Self.flushInterval { flush() }
    }

    func flush() {
        lastFlush = .now
        guard !pending.isEmpty, let handle else { return }
        try? handle.write(contentsOf: pending)
        pending.removeAll(keepingCapacity: true)
    }

    func close() {
        flush()
        try? handle?.close()
        handle = nil
    }

    deinit { try? handle?.close() }
}
