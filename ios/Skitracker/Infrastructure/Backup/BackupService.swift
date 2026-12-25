import Foundation
import Observation
import SwiftData

/// Sichert alle Skitage in eine JSON-Datei und liest sie wieder ein.
/// Wichtig, weil die kostenlose Signatur alle 7 Tage abläuft (PLAN 2.1).
nonisolated struct BackupFile: Codable, Sendable {
    static let currentVersion = 1

    struct Day: Codable, Sendable {
        var id: UUID
        var startDate: Date
        var endDate: Date?
        var resortID: String?
        var note: String?
        var distance: Double
        var movingTime: Double
        var maxSpeed: Double
        var ascent: Double
        var descent: Double
        var maxAltitude: Double?
        var minAltitude: Double?
        var pointCount: Int
        /// `TrackingMode.rawValue`; fehlt in älteren Backups (= Skitag).
        var mode: String? = nil
        /// Alle Punkte, kodiert mit `TrackPointCodec` (im JSON als Base64).
        var points: Data
        /// Fusionierte Abfahrten (`FusedRunCodec`); fehlt in älteren Backups.
        var fusedRuns: [FusedRun]? = nil
        /// Korrekturen von Hand; fehlt in älteren Backups und bei unveränderten Tagen.
        var edits: DayEdits? = nil
    }

    struct FusedRun: Codable, Sendable {
        var startDate: Date
        var endDate: Date
        var algorithmVersion: Int
        var payload: Data
    }

    var version: Int
    var exportedAt: Date
    var appVersion: String
    var days: [Day]
    /// Eigene Pisten-Bewertungen; fehlt in älteren Backups.
    var ratings: RatingBook? = nil
}

final class BackupService {
    private let repository: DayRepository
    /// Tage aus der zuletzt eingespielten Datei, deren Punkte nicht lesbar waren (beschädigt oder aus einer neueren App).
    private(set) var unreadableDays: [Date] = []
    /// Pisten-Bewertungen, die mitgesichert werden.
    var ratings: RatingStore?
    /// So viele Bewertungen kamen aus der zuletzt eingespielten Datei dazu.
    private(set) var importedRatings = 0

    init(repository: DayRepository) {
        self.repository = repository
    }

    /// Alle abgeschlossenen Skitage als JSON.
    func exportData(appVersion: String = Bundle.main.versionString) throws -> Data {
        try Self.encode(makeFile(appVersion: appVersion))
    }

    /// Inhalt des Backups. Das Schreiben als JSON dauert bei einer ganzen Saison am längsten und darf neben den Hauptthread.
    func makeFile(appVersion: String = Bundle.main.versionString) throws -> BackupFile {
        let days = try repository.allDays().filter { !$0.isActive }.map { day in
            BackupFile.Day(
                id: day.id, startDate: day.startDate, endDate: day.endDate, resortID: day.resortID,
                note: day.note, distance: day.distance, movingTime: day.movingTime,
                maxSpeed: day.maxSpeed, ascent: day.ascent, descent: day.descent,
                maxAltitude: day.maxAltitude, minAltitude: day.minAltitude, pointCount: day.pointCount,
                mode: day.mode == .ski ? nil : day.trackingMode,
                points: TrackPointCodec.encode(repository.storedPoints(of: day)),
                fusedRuns: day.fusedRuns.isEmpty ? nil : day.fusedRuns.sorted { $0.startDate < $1.startDate }.map {
                    BackupFile.FusedRun(startDate: $0.startDate, endDate: $0.endDate,
                                        algorithmVersion: $0.algorithmVersion, payload: $0.payload)
                },
                edits: day.edits.isEmpty ? nil : day.edits)
        }
        return BackupFile(version: BackupFile.currentVersion, exportedAt: .now, appVersion: appVersion, days: days,
                          ratings: ratings.flatMap { $0.book.isEmpty ? nil : $0.book })
    }

    nonisolated static func encode(_ file: BackupFile) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(file)
    }

    /// Ein Tag aus dem Backup, fertig gelesen und ausgewertet; fehlt nur noch das Eintragen in den Speicher.
    nonisolated struct PreparedDay: Sendable {
        var day: BackupFile.Day
        var start: Date?
        var pointCount: Int
        var analysis: DayAnalyzer.Result
    }

    nonisolated struct Prepared: Sendable {
        var days: [PreparedDay] = []
        var unreadable: [Date] = []
        var ratings: RatingBook?
    }

    /// Liest ein Backup ein. Bereits vorhandene Tage (gleiche ID) werden übersprungen.
    /// - Returns: Anzahl neu importierter Tage.
    @discardableResult
    func importData(_ data: Data) throws -> Int {
        try insert(Self.prepare(data, existing: existingIDs(), analyzer: repository.analyzer))
    }

    /// Wie `importData`, aber Lesen und Auswerten laufen neben dem Hauptthread: Bei einer ganzen Saison stünde die App sonst so lange.
    func importFile(at url: URL) async throws -> Int {
        let existing = try existingIDs(), analyzer = repository.analyzer
        let prepared = try await Task.detached(priority: .userInitiated) {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            return try Self.prepare(Data(contentsOf: url), existing: existing, analyzer: analyzer)
        }.value
        return try insert(prepared)
    }

    private func existingIDs() throws -> Set<UUID> { Set(try repository.allDays().map(\.id)) }

    nonisolated static func prepare(_ data: Data, existing: Set<UUID>, analyzer: DayAnalyzer) throws -> Prepared {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(BackupFile.self, from: data)
        guard file.version <= BackupFile.currentVersion else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        var result = Prepared(ratings: file.ratings)
        for d in file.days where !existing.contains(d.id) {
            let points = TrackPointCodec.decode(d.points)
            // Nicht als leeren Tag anlegen: Er würde später den guten Stand mit derselben ID aussperren.
            guard !points.isEmpty || d.pointCount == 0 else { result.unreadable.append(d.startDate); continue }
            var analyzer = analyzer
            analyzer.tuning = (d.mode.flatMap(TrackingMode.init(rawValue:)) ?? .ski).segmentTuning
            // Abschnitte werden nicht gesichert, sondern aus den Punkten neu berechnet.
            result.days.append(PreparedDay(day: d, start: points.first?.timestamp, pointCount: points.count,
                                           analysis: analyzer.analyze(d.edits?.adjust(points) ?? points)))
        }
        return result
    }

    private func insert(_ prepared: Prepared) throws -> Int {
        let context = repository.context
        var imported = 0
        unreadableDays = prepared.unreadable
        // Noch einmal nachsehen: Während des Auswertens kann der Tag dazugekommen sein.
        for p in prepared.days where try repository.day(id: p.day.id) == nil {
            let d = p.day
            let day = SkiDayRecord(id: d.id, startDate: d.startDate, isActive: false, resortID: d.resortID)
            day.endDate = d.endDate; day.note = d.note
            day.distance = d.distance; day.movingTime = d.movingTime; day.maxSpeed = d.maxSpeed
            day.ascent = d.ascent; day.descent = d.descent
            day.maxAltitude = d.maxAltitude; day.minAltitude = d.minAltitude; day.pointCount = d.pointCount
            day.mode = d.mode.flatMap(TrackingMode.init(rawValue:)) ?? .ski
            context.insert(day)
            if let start = p.start {
                let chunk = TrackChunkRecord(index: 0, startDate: start, pointCount: p.pointCount, payload: d.points)
                context.insert(chunk)
                chunk.day = day
            }
            // Fusionierte Abfahrten mitsichern: Die Rohdaten werden nach einiger Zeit gelöscht.
            for f in d.fusedRuns ?? [] {
                let record = FusedRunRecord(startDate: f.startDate, endDate: f.endDate,
                                            algorithmVersion: f.algorithmVersion, payload: f.payload)
                context.insert(record)
                record.day = day
            }
            day.editsData = try d.edits.map { try JSONEncoder().encode($0) }
            try repository.store(p.analysis, in: day)
            imported += 1
        }
        try context.save()
        importedRatings = prepared.ratings.flatMap { ratings?.merge($0) } ?? 0
        return imported
    }

    static func suggestedFileName(date: Date = .now) -> String {
        "Skitracker-Backup-\(date.formatted(.iso8601.year().month().day()))"
    }
}

/// Sichert nach jedem Skitag von selbst in „Dateien → Skitracker → Backups“ und behält die letzten Stände.
/// Schützt vor Verlust in der App; gegen ein verlorenes iPhone hilft nur eine Kopie woanders.
@Observable
final class AutoBackupService {
    /// So viele Stände bleiben liegen.
    nonisolated static let keep = 3
    /// Danach erinnern die Einstellungen an eine Kopie außerhalb des iPhones.
    static let exportReminder: TimeInterval = 14 * 24 * 3600

    var isEnabled: Bool { didSet { defaults.set(isEnabled, forKey: "autoBackup") } }
    private(set) var lastBackup: Date?
    /// Letztes Mal von Hand exportiert (Datei außerhalb der App).
    private(set) var lastExport: Date?
    private(set) var errorMessage: String?

    @ObservationIgnored private let backup: BackupService
    @ObservationIgnored private let directory: URL?
    @ObservationIgnored private let defaults: UserDefaults

    init(backup: BackupService, directory: URL?, defaults: UserDefaults) {
        self.backup = backup
        self.directory = directory
        self.defaults = defaults
        isEnabled = defaults.object(forKey: "autoBackup") as? Bool ?? true
        lastBackup = defaults.object(forKey: "autoBackupDate") as? Date
        lastExport = defaults.object(forKey: "exportDate") as? Date
    }

    func noteExport() {
        lastExport = .now
        defaults.set(lastExport, forKey: "exportDate")
    }

    func needsExport(dayCount: Int, now: Date = .now) -> Bool {
        dayCount > 0 && now.timeIntervalSince(lastExport ?? .distantPast) > Self.exportReminder
    }

    /// Nach dem Beenden eines Skitags. Schreibt erst vollständig, räumt danach alte Stände weg.
    func run() async {
        guard isEnabled, let directory else { return }
        do {
            let file = try backup.makeFile()
            let name = Self.fileName(for: .now)
            try await Task.detached(priority: .utility) {
                let files = FileManager.default
                try files.createDirectory(at: directory, withIntermediateDirectories: true)
                try BackupService.encode(file).write(to: directory.appending(path: name), options: .atomic)
                let sizes = try files.contentsOfDirectory(atPath: directory.path).reduce(into: [String: Int]()) { sizes, name in
                    let attributes = try? files.attributesOfItem(atPath: directory.appending(path: name).path)
                    sizes[name] = (attributes?[.size] as? NSNumber)?.intValue ?? 0
                }
                for old in Self.outdated(sizes) {
                    try? files.removeItem(at: directory.appending(path: old))
                }
            }.value
            lastBackup = .now
            defaults.set(lastBackup, forKey: "autoBackupDate")
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    nonisolated static let prefix = "Skitracker-Auto-"

    nonisolated static func fileName(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmm"
        return "\(prefix)\(f.string(from: date)).json"
    }

    /// Nur eigene Dateien (Name → Größe), die ältesten zuerst; der Name sortiert nach Datum. Die größte bleibt immer: Gehen Tage in
    /// der App verloren, werden die neuen Sicherungen kleiner und würden sonst nach drei Skitagen die letzte vollständige verdrängen.
    nonisolated static func outdated(_ sizes: [String: Int]) -> [String] {
        let own = sizes.filter { $0.key.hasPrefix(prefix) && $0.key.hasSuffix(".json") }
        let largest = own.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key
        return own.keys.sorted().dropLast(keep).filter { $0 != largest }
    }
}
