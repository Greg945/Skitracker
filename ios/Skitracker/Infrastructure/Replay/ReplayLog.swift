import Foundation

/// Eine geladene Replay-Datei (`.skireplay`, JSON Lines).
///
/// Zeile 1: `{"type":"header","version":1,"name":…,"startDate":ISO8601,"source":…}`
/// danach je Zeile ein Ereignis mit `t` (Sekunden seit Start) und `type`:
/// `location`, `altitude`, `absAltitude`, `activity`, `motion` oder `truth` (Soll-Segment für Tests).
/// Unbekannte Typen werden ignoriert, damit ältere App-Versionen neuere Dateien lesen können.
nonisolated struct ReplayLog: Sendable {
    struct Header: Codable, Sendable, Hashable {
        var version: Int
        var name: String
        var startDate: Date
        var source: String?
        /// Sollwerte bei synthetischen Replays (aus der rauschfreien Bewegung berechnet).
        var expected: Expected?
        /// Begleitdatei mit IMU-Rohdaten (`.skimotion`), falls vorhanden.
        var imuFile: String? = nil
    }

    struct Expected: Codable, Sendable, Hashable {
        var distance: Double
        var ascent: Double
        var descent: Double
        var maxSpeed: Double
        var movingTime: Double
        var runs: Int
        var lifts: Int
    }

    struct Entry: Sendable, Hashable {
        var offset: TimeInterval
        var event: SensorEvent
    }

    struct TruthMarker: Sendable, Hashable {
        var offset: TimeInterval
        var kind: SegmentKind
        /// Soll-Pisten bzw. -Lifte (`groupKey`), nur in Replays auf echten Pisten.
        var keys: [String]? = nil
    }

    var header: Header
    var entries: [Entry]
    var truth: [TruthMarker]

    var duration: TimeInterval { entries.last?.offset ?? 0 }

    /// Soll-Segment zu einem Zeitpunkt (nur bei synthetischen Replays vorhanden).
    func truthKind(at offset: TimeInterval) -> SegmentKind? {
        truth.last(where: { $0.offset <= offset })?.kind
    }
}

nonisolated enum ReplayError: Error, Equatable, LocalizedError {
    case emptyFile
    case missingHeader
    case unsupportedVersion(Int)
    case invalidLine(Int)

    var errorDescription: String? {
        switch self {
        case .emptyFile: "Die Replay-Datei ist leer."
        case .missingHeader: "Die erste Zeile ist kein gültiger Header."
        case .unsupportedVersion(let v): "Replay-Version \(v) wird nicht unterstützt."
        case .invalidLine(let n): "Zeile \(n) ist fehlerhaft."
        }
    }
}

nonisolated enum ReplayParser {
    static let supportedVersion = 1

    static func parse(_ data: Data) throws -> ReplayLog {
        var lines = data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true)
        guard !lines.isEmpty else { throw ReplayError.emptyFile }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let headerLine = lines.removeFirst()
        guard let raw = try? decoder.decode(RawHeader.self, from: Data(headerLine)),
              raw.type == "header" else { throw ReplayError.missingHeader }
        guard raw.version <= supportedVersion else { throw ReplayError.unsupportedVersion(raw.version) }
        let header = ReplayLog.Header(version: raw.version, name: raw.name,
                                      startDate: raw.startDate, source: raw.source,
                                      expected: raw.expected, imuFile: raw.imuFile)

        var entries: [ReplayLog.Entry] = []
        var truth: [ReplayLog.TruthMarker] = []
        entries.reserveCapacity(lines.count)

        for (index, line) in lines.enumerated() {
            guard let record = try? decoder.decode(RawRecord.self, from: Data(line)) else {
                throw ReplayError.invalidLine(index + 2)
            }
            let date = header.startDate.addingTimeInterval(record.t)
            switch record.type {
            case "location":
                guard let lat = record.lat, let lon = record.lon else { throw ReplayError.invalidLine(index + 2) }
                let reading = LocationReading(
                    timestamp: date, coordinate: GeoPoint(latitude: lat, longitude: lon),
                    altitude: record.alt, horizontalAccuracy: record.hAcc ?? 10,
                    verticalAccuracy: record.vAcc, speed: record.speed,
                    speedAccuracy: record.speedAcc, course: record.course, courseAccuracy: record.courseAcc)
                entries.append(.init(offset: record.t, event: .location(reading)))
            case "altitude":
                guard let rel = record.rel else { throw ReplayError.invalidLine(index + 2) }
                entries.append(.init(offset: record.t, event: .altitude(
                    AltitudeReading(timestamp: date, relativeAltitude: rel, pressure: record.pressure))))
            case "activity":
                let kind = record.activity.flatMap(ActivityReading.Kind.init(rawValue:)) ?? .unknown
                let confidence = record.confidence.flatMap(ActivityReading.Confidence.init(rawValue:)) ?? .low
                entries.append(.init(offset: record.t, event: .activity(
                    ActivityReading(timestamp: date, kind: kind, confidence: confidence,
                                    since: record.since.map { header.startDate.addingTimeInterval($0) }))))
            case "absAltitude":
                guard let alt = record.alt else { throw ReplayError.invalidLine(index + 2) }
                entries.append(.init(offset: record.t, event: .absoluteAltitude(
                    AbsoluteAltitudeReading(timestamp: date, altitude: alt, accuracy: record.acc ?? 10,
                                            precision: record.prec ?? 1))))
            case "motion":
                entries.append(.init(offset: record.t, event: .motion(
                    MotionReading(timestamp: date, peakAcceleration: record.peak ?? 0, vibration: record.rms ?? 0,
                                  rotation: record.rot ?? 0, sampleCount: record.n ?? 0,
                                  yawRate: record.yaw, turnSwitches: record.turns, maxG: record.maxG,
                                  minG: record.minG, airtime: record.air, meanYawRate: record.yawMean,
                                  yawAngle: record.yawAngle, peakAge: record.peakAge))))
            case "truth":
                if let kind = record.kind.flatMap(SegmentKind.init(rawValue:)) {
                    truth.append(.init(offset: record.t, kind: kind, keys: record.keys))
                }
            default:
                continue   // unbekannter Typ: überspringen
            }
        }
        entries.sort { $0.offset < $1.offset }   // stabil, Reihenfolge gleicher Zeiten bleibt
        return ReplayLog(header: header, entries: entries, truth: truth)
    }

    /// Lädt und parst eine Datei abseits des Main Actors, mit IMU-Begleitdatei, falls vorhanden.
    @concurrent
    static func load(contentsOf url: URL) async throws -> ReplayLog {
        var log = try parse(Data(contentsOf: url))
        if let imu = imuURL(for: url, header: log.header), let data = try? Data(contentsOf: imu) {
            attachIMU(data, to: &log)
        }
        return log
    }

    /// Begleitdatei laut Header, sonst gleicher Name mit `.skimotion`; nil, wenn es keine gibt.
    static func imuURL(for replay: URL, header: ReplayLog.Header) -> URL? {
        let dir = replay.deletingLastPathComponent()
        let candidates = [header.imuFile.map { dir.appending(path: $0) },
                          replay.deletingPathExtension().appendingPathExtension(ImuFileCodec.fileExtension)]
        // Mitgelieferte Replays liegen flach im App-Paket; die Begleitdatei auch.
        return candidates.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Hängt die IMU-Pakete als `.imu`-Ereignisse an. Hat die Datei keine `motion`-Zeilen (synthetische
    /// Replays), entstehen die Sekunden-Zusammenfassungen aus den Rohdaten wie live.
    static func attachIMU(_ data: Data, to log: inout ReplayLog, tuning: MotionTuning = .standard) {
        guard let (_, batches) = try? ImuFileCodec.decode(data), !batches.isEmpty else { return }
        let start = log.header.startDate
        var added = batches.map { ReplayLog.Entry(offset: $0.timestamp.timeIntervalSince(start), event: .imu($0)) }
        let hasMotion = log.entries.contains { if case .motion = $0.event { true } else { false } }
        if !hasMotion {
            let convention = QuaternionConvention.detect(Array(batches.prefix(30).flatMap(\.samples)))
            var extractor = MotionFeatureExtractor(tuning: tuning)
            for batch in batches {
                for s in batch.samples {
                    let g = convention.gravity(s.q)
                    let sample = MotionSample(time: s.uptime, userAcceleration: s.f - g, gravity: g, rotationRate: s.w)
                    if let features = extractor.add(sample) {
                        let date = batch.date(of: s)
                        added.append(.init(offset: date.timeIntervalSince(start),
                                           event: .motion(MotionReading(timestamp: date, features: features))))
                    }
                }
            }
        }
        log.entries.append(contentsOf: added)
        log.entries.sort { $0.offset < $1.offset }
    }

    private struct RawHeader: Decodable {
        var type: String
        var version: Int
        var name: String
        var startDate: Date
        var source: String?
        var expected: ReplayLog.Expected?
        var imuFile: String?
    }

    private struct RawRecord: Decodable {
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
        var kind: String?
        var keys: [String]?
    }
}
