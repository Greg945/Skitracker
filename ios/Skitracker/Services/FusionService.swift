import Foundation
import Observation

/// Rechnet die Fusion je Abfahrt (FUSION_PLAN 5.1) abseits des Main Actors und speichert das Ergebnis.
///
/// Auslöser (`SensorPlan.FusionTiming`): nach jeder Abfahrt im Lift (`TrackingService`), am Tagesende,
/// beim Laden mit offener App oder von Hand („Neu berechnen“). Nie bei starker Erwärmung des iPhones.
/// Die Live-Aufzeichnung bleibt davon unberührt.
@Observable
final class FusionService {
    /// Woher die Rohdaten kommen.
    enum Source: Sendable {
        /// aus dem Speicher der laufenden Aufnahme (GPS, Barometer; IMU aus Datei oder Speicher)
        case memory(locations: [LocationReading], altitudes: [AltitudeReading], batches: [ImuBatch], imuFiles: [URL])
        /// aus den Rohdatei(en) des Tages in „Dokumente/Replays“
        case files([URL])
    }

    private(set) var isRunning = false
    /// Kurzer Stand für die Anzeige („2 Abfahrten berechnet“, „zu warm, später“ …).
    private(set) var lastMessage: String?
    /// Zählt hoch, wenn neue Ergebnisse gespeichert wurden (Ansichten laden dann neu).
    private(set) var revision = 0

    @ObservationIgnored private let repository: DayRepository
    @ObservationIgnored private let directory: URL?
    @ObservationIgnored var tuning: () -> FusionTuning = { .standard }
    /// Schalter „Barometer benutzen“; aus = Höhe der Bahn nur aus GPS und Geländemodell.
    @ObservationIgnored var usesBarometer: () -> Bool = { true }
    /// Wird je gerechneter Abfahrt mit der Rechenzeit (s) gerufen (Akku-Statistik).
    @ObservationIgnored var onComputed: ((Double) -> Void)?
    /// Je gespeicherter Abfahrt (Tag, Ergebnis): z. B. das Verhältnis der Drehraten für die Live-Kurvenlage.
    @ObservationIgnored var onFused: ((UUID, FusedRun) -> Void)?
    @ObservationIgnored var turnTuning: () -> TurnTuning = { .standard }
    /// Höhenmodell zum Skigebiet eines Tages (Geländehöhe auf der Abfahrt, KORREKTUR2 1.5), nil = keins.
    @ObservationIgnored var terrainFor: (String?) -> (any ElevationModel)? = { _ in nil }
    @ObservationIgnored private var pending: [() async -> Void] = []
    @ObservationIgnored private var draining = false

    init(repository: DayRepository, directory: URL?) {
        self.repository = repository
        self.directory = directory
    }

    var canRun: Bool { ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue }

    // MARK: Auslöser

    /// Nach einer Abfahrt (live): nur diese eine.
    func fuseRun(start: Date, end: Date, dayID: UUID, source: Source) {
        enqueue { [weak self] in
            guard let self, let day = try? self.repository.day(id: dayID) else { return }
            _ = await self.compute(runs: [(start, end)], day: day, source: source)
        }
    }

    /// Alle (oder nur noch fehlende) Abfahrten eines Tages.
    @discardableResult
    func fuseDay(_ day: SkiDayRecord, onlyMissing: Bool = true, source: Source? = nil) async -> Int {
        let runs = repository.segments(of: day).filter { $0.kind == .run }
            .filter { !onlyMissing || !repository.hasFusedRun(start: $0.start, end: $0.end, in: day) }
            .map { ($0.start, $0.end) }
        guard !runs.isEmpty else { return 0 }
        let src = source ?? .files(rawFiles(for: day))
        return await compute(runs: runs, day: day, source: src)
    }

    /// Von Hand eine Abfahrt neu rechnen. Gibt zurück, ob es geklappt hat.
    func fuse(segment: Segment, in day: SkiDayRecord) async -> Bool {
        await compute(runs: [(segment.start, segment.end)], day: day, source: .files(rawFiles(for: day)), force: true) > 0
    }

    /// Entwickler: eine Abfahrt mit beiden Lage-Varianten rechnen (A = Apple-Lage, B = Gyroskop), ohne zu
    /// speichern (FUSION_PLAN 10, Nacharbeit 3). nil, wenn eine Variante nicht rechnen konnte.
    func compareVariants(segment: Segment, in day: SkiDayRecord) async -> (apple: FusedRun, gyro: FusedRun)? {
        isRunning = true
        defer { isRunning = false }
        var a = tuning(), b = tuning()
        a.attitudeSource = .apple
        b.attitudeSource = .gyro
        let turns = turnTuning(), source = Source.files(rawFiles(for: day))
        let runs = [(segment.start, segment.end)]
        let terrain = terrainFor(day.resortID), baro = usesBarometer()
        let result = await Task.detached(priority: .userInitiated) {
            (Self.fuse(runs: runs, source: source, tuning: a, turns: turns, terrain: terrain, usesBarometer: baro).first?.2,
             Self.fuse(runs: runs, source: source, tuning: b, turns: turns, terrain: terrain, usesBarometer: baro).first?.2)
        }.value
        guard let apple = result.0, let gyro = result.1 else { return nil }
        return (apple, gyro)
    }

    /// Beim Laden (App offen): fehlende Abfahrten der letzten Tage nachholen.
    func fusePendingWhileCharging(days: [SkiDayRecord]) async {
        for day in days where !day.isActive && !rawFiles(for: day).isEmpty {
            guard canRun else { return }
            await fuseDay(day)
        }
    }

    /// Ob es für den Tag Rohdaten mit IMU gibt (sonst ist keine Fusion möglich).
    func hasRawData(for day: SkiDayRecord) -> Bool {
        rawFiles(for: day).contains { FileManager.default.fileExists(atPath: Self.imuURL(for: $0).path) }
    }

    // MARK: Rechnen

    private func enqueue(_ job: @escaping () async -> Void) {
        pending.append(job)
        guard !draining else { return }
        draining = true
        Task {
            while !pending.isEmpty {
                let next = pending.removeFirst()
                await next()
            }
            draining = false
        }
    }

    @discardableResult
    private func compute(runs: [(Date, Date)], day: SkiDayRecord, source: Source, force: Bool = false) async -> Int {
        guard canRun || force else {
            lastMessage = String(localized: "iPhone zu warm, Fusion später")
            return 0
        }
        isRunning = true
        defer { isRunning = false }
        let tuning = tuning(), turns = turnTuning(), terrain = terrainFor(day.resortID), baro = usesBarometer()
        let started = Date()
        let results = await Task.detached(priority: .utility) {
            Self.fuse(runs: runs, source: source, tuning: tuning, turns: turns, terrain: terrain, usesBarometer: baro)
        }.value
        var stored = 0
        for (start, end, run) in results {
            guard let run else { continue }
            do {
                try repository.store(fused: run, from: start, to: end, in: day)
                stored += 1
                onFused?(day.id, run)
            } catch {
                lastMessage = error.localizedDescription
            }
        }
        // Rechenzeit je Abfahrt für die Statistik
        let perRun = Date().timeIntervalSince(started) / Double(max(results.count, 1))
        for _ in results { onComputed?(perRun) }
        if stored > 0 {
            revision += 1
            lastMessage = String(localized: "\(stored) Abfahrten fusioniert")
        } else if results.isEmpty || results.allSatisfy({ $0.2 == nil }) {
            lastMessage = String(localized: "Keine Rohdaten für die Fusion")
        }
        return stored
    }

    /// Reine Rechnung, ohne Main Actor: Rohdaten laden, je Abfahrt fusionieren, auf die Abfahrt kürzen.
    nonisolated static func fuse(runs: [(Date, Date)], source: Source, tuning: FusionTuning,
                                 turns: TurnTuning = .standard, terrain: (any ElevationModel)? = nil,
                                 usesBarometer: Bool = true) -> [(Date, Date, FusedRun?)] {
        var locations: [LocationReading] = [], altitudes: [AltitudeReading] = []
        var memoryBatches: [ImuBatch] = [], imuFiles: [URL] = []
        switch source {
        case .memory(let l, let a, let b, let files):
            locations = l; altitudes = a; memoryBatches = b; imuFiles = files
        case .files(let urls):
            for url in urls {
                guard let data = try? Data(contentsOf: url), let log = try? ReplayParser.parse(data) else { continue }
                for e in log.entries {
                    switch e.event {
                    case .location(let r): locations.append(r)
                    case .altitude(let r): altitudes.append(r)
                    default: break
                    }
                }
                if let imu = ReplayParser.imuURL(for: url, header: log.header) { imuFiles.append(imu) }
            }
        }
        if !usesBarometer { altitudes = [] }
        // IMU-Dateien nur einblenden (nicht ganz lesen): je Abfahrt nur der nötige Ausschnitt
        let mapped = imuFiles.compactMap { try? Data(contentsOf: $0, options: .alwaysMapped) }
        return runs.map { start, end in
            let from = start.addingTimeInterval(-tuning.margin), to = end.addingTimeInterval(tuning.margin)
            var batches = memoryBatches.filter { $0.timestamp >= from.addingTimeInterval(-2) && $0.timestamp <= to.addingTimeInterval(2) }
            for data in mapped { batches += ImuFileCodec.batches(in: data, from: from, to: to) }
            guard let input = FusionInput.make(locations: locations, altitudes: altitudes, batches: batches,
                                               from: start, to: end, tuning: tuning, terrain: terrain),
                  let run = FusionEngine.fuse(input, tuning: tuning, turns: turns) else { return (start, end, nil) }
            let trimmed = run.trimmed(from: start, to: end)
            return (start, end, trimmed.samples.count > 10 ? trimmed : nil)
        }
    }

    // MARK: Dateien

    /// Rohdateien eines Tages: laut Tag gespeichert und alle, die in seinem Zeitraum begonnen haben
    /// (nach einem Neustart der App entsteht eine weitere Datei).
    func rawFiles(for day: SkiDayRecord) -> [URL] {
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return [] }
        let start = day.startDate.addingTimeInterval(-120)
        let end = (day.endDate ?? .now).addingTimeInterval(60)
        return files.filter { url in
            guard url.pathExtension == ReplayCatalog.fileExtension else { return false }
            if url.lastPathComponent == day.rawReplayName { return true }
            guard let date = Self.date(ofRawFile: url) else { return false }
            return date >= start && date <= end
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func imuURL(for replay: URL) -> URL {
        replay.deletingPathExtension().appendingPathExtension(ImuFileCodec.fileExtension)
    }

    nonisolated static func date(ofRawFile url: URL) -> Date? {
        let name = url.deletingPathExtension().lastPathComponent
        guard name.hasPrefix("Rohdaten_") else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return formatter.date(from: String(name.dropFirst("Rohdaten_".count)))
    }
}
