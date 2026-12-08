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

    func headerLine(name: String, source: String) -> String {
        let header = Header(type: "header", version: ReplayParser.supportedVersion, name: name,
                            startDate: startDate, source: source)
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
    }
}

/// Schreibt während einer echten Aufzeichnung alle Rohdaten der Sensoren mit, als Replay-Datei in
/// „Dokumente/Replays“. So lässt sich ein echter Skitag später im Simulator nachspielen und die
/// Erkennung daran nachjustieren. Gepuffert: geschrieben wird höchstens alle 30 s (Akku).
final class RawSensorRecorder {
    let url: URL
    private let encoder: ReplayEncoder
    private var buffer: [String] = []
    private var lastFlush = Date.now
    private var handle: FileHandle?
    private(set) var lineCount = 0

    static let flushInterval: TimeInterval = 30
    static let flushLineLimit = 300

    init(directory: URL, startDate: Date = .now, source: String = "iPhone") throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let fileName = "Rohdaten_" + formatter.string(from: startDate)
        let name = fileName.replacingOccurrences(of: "_", with: " ")
        url = directory.appending(path: fileName + "." + ReplayCatalog.fileExtension)
        encoder = ReplayEncoder(startDate: startDate)
        let header = encoder.headerLine(name: name, source: source) + "\n"
        try Data(header.utf8).write(to: url)
        handle = try FileHandle(forWritingTo: url)
        _ = try handle?.seekToEnd()
    }

    func record(_ event: SensorEvent) {
        buffer.append(encoder.line(for: event))
        lineCount += 1
        if buffer.count >= Self.flushLineLimit || Date.now.timeIntervalSince(lastFlush) >= Self.flushInterval {
            flush()
        }
    }

    func flush() {
        lastFlush = .now
        guard !buffer.isEmpty, let handle else { return }
        let data = Data((buffer.joined(separator: "\n") + "\n").utf8)
        buffer.removeAll(keepingCapacity: true)
        try? handle.write(contentsOf: data)
    }

    func close() {
        flush()
        try? handle?.close()
        handle = nil
    }

    deinit { try? handle?.close() }
}
