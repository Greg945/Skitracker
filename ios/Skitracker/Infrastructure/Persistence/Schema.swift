import Foundation
import SwiftData

/// Version 1 des Speicherschemas (Phase 1). Änderungen immer als neue `VersionedSchema` +
/// Eintrag im `SkitrackerMigrationPlan`, nie dieses Schema verändern, sobald es ausgeliefert ist.
enum SkitrackerSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [SkiDayRecord.self, TrackChunkRecord.self] }

    @Model
    final class SkiDayRecord {
        @Attribute(.unique) var id: UUID
        var startDate: Date
        var endDate: Date?
        /// true, solange die Aufzeichnung läuft (auch nach einem App-Neustart).
        var isActive: Bool
        var resortID: String?
        var note: String?

        // Kennzahlen (Kopie aus der Engine, damit Listen schnell laden)
        var distance: Double
        var movingTime: Double
        var maxSpeed: Double
        var ascent: Double
        var descent: Double
        var maxAltitude: Double?
        var minAltitude: Double?
        var pointCount: Int

        /// Kompletter Engine-Zustand als JSON, für die Wiederaufnahme nach einem Neustart.
        @Attribute(.externalStorage) var engineState: Data?

        @Relationship(deleteRule: .cascade, inverse: \TrackChunkRecord.day)
        var chunks: [TrackChunkRecord] = []

        init(id: UUID = UUID(), startDate: Date, isActive: Bool = true, resortID: String? = nil) {
            self.id = id
            self.startDate = startDate
            self.isActive = isActive
            self.resortID = resortID
            distance = 0; movingTime = 0; maxSpeed = 0; ascent = 0; descent = 0; pointCount = 0
        }
    }

    /// Ein Block Trackpunkte (binär, siehe `TrackPointCodec`). Ein Tag hat viele Blöcke.
    @Model
    final class TrackChunkRecord {
        var index: Int
        var startDate: Date
        var pointCount: Int
        @Attribute(.externalStorage) var payload: Data
        var day: SkiDayRecord?

        init(index: Int, startDate: Date, pointCount: Int, payload: Data) {
            self.index = index
            self.startDate = startDate
            self.pointCount = pointCount
            self.payload = payload
        }
    }
}

/// Version 2 (Phase 2): Abschnitte (Abfahrten, Liftfahrten …) als Zwischenspeicher am Tag.
/// Neue Felder haben Standardwerte, daher reicht eine leichte Migration von V1.
enum SkitrackerSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] { [SkiDayRecord.self, TrackChunkRecord.self] }

    @Model
    final class SkiDayRecord {
        @Attribute(.unique) var id: UUID
        var startDate: Date
        var endDate: Date?
        /// true, solange die Aufzeichnung läuft (auch nach einem App-Neustart).
        var isActive: Bool
        var resortID: String?
        var note: String?

        // Kennzahlen (Kopie aus der Engine, damit Listen schnell laden)
        var distance: Double
        var movingTime: Double
        var maxSpeed: Double
        var ascent: Double
        var descent: Double
        var maxAltitude: Double?
        var minAltitude: Double?
        var pointCount: Int

        // Abschnitte (aus den Punkten berechnet, siehe `SegmentDetector`)
        var runCount: Int = 0
        var liftCount: Int = 0
        /// JSON von `[Segment]`. Gilt nur, wenn `segmentsVersion == SegmentDetector.version`.
        @Attribute(.externalStorage) var segmentsData: Data?
        var segmentsVersion: Int = 0

        /// Kompletter Engine-Zustand als JSON, für die Wiederaufnahme nach einem Neustart.
        @Attribute(.externalStorage) var engineState: Data?

        @Relationship(deleteRule: .cascade, inverse: \TrackChunkRecord.day)
        var chunks: [TrackChunkRecord] = []

        init(id: UUID = UUID(), startDate: Date, isActive: Bool = true, resortID: String? = nil) {
            self.id = id
            self.startDate = startDate
            self.isActive = isActive
            self.resortID = resortID
            distance = 0; movingTime = 0; maxSpeed = 0; ascent = 0; descent = 0; pointCount = 0
        }
    }

    /// Ein Block Trackpunkte (binär, siehe `TrackPointCodec`). Ein Tag hat viele Blöcke.
    @Model
    final class TrackChunkRecord {
        var index: Int
        var startDate: Date
        var pointCount: Int
        @Attribute(.externalStorage) var payload: Data
        var day: SkiDayRecord?

        init(index: Int, startDate: Date, pointCount: Int, payload: Data) {
            self.index = index
            self.startDate = startDate
            self.pointCount = pointCount
            self.payload = payload
        }
    }
}

/// Version 3: Modus des Tages (Skitag oder Testmodus Gehen, siehe `TrackingMode`).
/// Neues Feld mit Standardwert, daher reicht eine leichte Migration von V2.
enum SkitrackerSchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] { [SkiDayRecord.self, TrackChunkRecord.self] }

    @Model
    final class SkiDayRecord {
        @Attribute(.unique) var id: UUID
        var startDate: Date
        var endDate: Date?
        /// true, solange die Aufzeichnung läuft (auch nach einem App-Neustart).
        var isActive: Bool
        var resortID: String?
        var note: String?

        // Kennzahlen (Kopie aus der Engine, damit Listen schnell laden)
        var distance: Double
        var movingTime: Double
        var maxSpeed: Double
        var ascent: Double
        var descent: Double
        var maxAltitude: Double?
        var minAltitude: Double?
        var pointCount: Int

        // Abschnitte (aus den Punkten berechnet, siehe `SegmentDetector`)
        var runCount: Int = 0
        var liftCount: Int = 0
        /// JSON von `[Segment]`. Gilt nur, wenn `segmentsVersion == SegmentDetector.version`.
        @Attribute(.externalStorage) var segmentsData: Data?
        var segmentsVersion: Int = 0

        /// `TrackingMode.rawValue`: „ski“ oder „walkingTest“.
        var trackingMode: String = "ski"

        /// Kompletter Engine-Zustand als JSON, für die Wiederaufnahme nach einem Neustart.
        @Attribute(.externalStorage) var engineState: Data?

        @Relationship(deleteRule: .cascade, inverse: \TrackChunkRecord.day)
        var chunks: [TrackChunkRecord] = []

        init(id: UUID = UUID(), startDate: Date, isActive: Bool = true, resortID: String? = nil) {
            self.id = id
            self.startDate = startDate
            self.isActive = isActive
            self.resortID = resortID
            distance = 0; movingTime = 0; maxSpeed = 0; ascent = 0; descent = 0; pointCount = 0
        }
    }

    /// Ein Block Trackpunkte (binär, siehe `TrackPointCodec`). Ein Tag hat viele Blöcke.
    @Model
    final class TrackChunkRecord {
        var index: Int
        var startDate: Date
        var pointCount: Int
        @Attribute(.externalStorage) var payload: Data
        var day: SkiDayRecord?

        init(index: Int, startDate: Date, pointCount: Int, payload: Data) {
            self.index = index
            self.startDate = startDate
            self.pointCount = pointCount
            self.payload = payload
        }
    }
}

/// Version 4 (Fusion, FUSION_PLAN 5.5): fusionierte Abfahrten (`FusedRunRecord`) und der Name der
/// Rohdatei des Tages. Neue Felder mit Standardwerten, neue Tabelle: leichte Migration von V3.
enum SkitrackerSchemaV4: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)
    static var models: [any PersistentModel.Type] { [SkiDayRecord.self, TrackChunkRecord.self, FusedRunRecord.self] }

    @Model
    final class SkiDayRecord {
        @Attribute(.unique) var id: UUID
        var startDate: Date
        var endDate: Date?
        /// true, solange die Aufzeichnung läuft (auch nach einem App-Neustart).
        var isActive: Bool
        var resortID: String?
        var note: String?

        // Kennzahlen (Kopie aus der Engine, damit Listen schnell laden)
        var distance: Double
        var movingTime: Double
        var maxSpeed: Double
        var ascent: Double
        var descent: Double
        var maxAltitude: Double?
        var minAltitude: Double?
        var pointCount: Int

        // Abschnitte (aus den Punkten berechnet, siehe `SegmentDetector`)
        var runCount: Int = 0
        var liftCount: Int = 0
        /// JSON von `[Segment]`. Gilt nur, wenn `segmentsVersion == SegmentDetector.version`.
        @Attribute(.externalStorage) var segmentsData: Data?
        var segmentsVersion: Int = 0

        /// `TrackingMode.rawValue`: „ski“ oder „walkingTest“.
        var trackingMode: String = "ski"

        /// Kompletter Engine-Zustand als JSON, für die Wiederaufnahme nach einem Neustart.
        @Attribute(.externalStorage) var engineState: Data?

        @Relationship(deleteRule: .cascade, inverse: \TrackChunkRecord.day)
        var chunks: [TrackChunkRecord] = []

        /// Dateiname der Rohdaten (`.skireplay` in Dokumente/Replays), für die Fusion.
        var rawReplayName: String?

        @Relationship(deleteRule: .cascade, inverse: \FusedRunRecord.day)
        var fusedRuns: [FusedRunRecord] = []

        init(id: UUID = UUID(), startDate: Date, isActive: Bool = true, resortID: String? = nil) {
            self.id = id
            self.startDate = startDate
            self.isActive = isActive
            self.resortID = resortID
            distance = 0; movingTime = 0; maxSpeed = 0; ascent = 0; descent = 0; pointCount = 0
        }
    }

    /// Ein Block Trackpunkte (binär, siehe `TrackPointCodec`). Ein Tag hat viele Blöcke.
    @Model
    final class TrackChunkRecord {
        var index: Int
        var startDate: Date
        var pointCount: Int
        @Attribute(.externalStorage) var payload: Data
        var day: SkiDayRecord?

        init(index: Int, startDate: Date, pointCount: Int, payload: Data) {
            self.index = index
            self.startDate = startDate
            self.pointCount = pointCount
            self.payload = payload
        }
    }

    /// Eine fusionierte Abfahrt (binär, siehe `FusedRunCodec`).
    @Model
    final class FusedRunRecord {
        var startDate: Date
        var endDate: Date
        var algorithmVersion: Int
        @Attribute(.externalStorage) var payload: Data
        var day: SkiDayRecord?

        init(startDate: Date, endDate: Date, algorithmVersion: Int, payload: Data) {
            self.startDate = startDate
            self.endDate = endDate
            self.algorithmVersion = algorithmVersion
            self.payload = payload
        }
    }
}

/// Version 5: Korrekturen von Hand (`DayEdits`: Anfang/Ende abschneiden, Lift und Abfahrt tauschen).
/// Neues optionales Feld: leichte Migration von V4.
enum SkitrackerSchemaV5: VersionedSchema {
    static let versionIdentifier = Schema.Version(5, 0, 0)
    static var models: [any PersistentModel.Type] { [SkiDayRecord.self, TrackChunkRecord.self, FusedRunRecord.self] }

    @Model
    final class SkiDayRecord {
        @Attribute(.unique) var id: UUID
        var startDate: Date
        var endDate: Date?
        /// true, solange die Aufzeichnung läuft (auch nach einem App-Neustart).
        var isActive: Bool
        var resortID: String?
        var note: String?

        // Kennzahlen (Kopie aus der Engine, damit Listen schnell laden)
        var distance: Double
        var movingTime: Double
        var maxSpeed: Double
        var ascent: Double
        var descent: Double
        var maxAltitude: Double?
        var minAltitude: Double?
        var pointCount: Int

        // Abschnitte (aus den Punkten berechnet, siehe `SegmentDetector`)
        var runCount: Int = 0
        var liftCount: Int = 0
        /// JSON von `[Segment]`. Gilt nur, wenn `segmentsVersion == SegmentDetector.version`.
        @Attribute(.externalStorage) var segmentsData: Data?
        var segmentsVersion: Int = 0

        /// `TrackingMode.rawValue`: „ski“ oder „walkingTest“.
        var trackingMode: String = "ski"

        /// Kompletter Engine-Zustand als JSON, für die Wiederaufnahme nach einem Neustart.
        @Attribute(.externalStorage) var engineState: Data?

        @Relationship(deleteRule: .cascade, inverse: \TrackChunkRecord.day)
        var chunks: [TrackChunkRecord] = []

        /// Dateiname der Rohdaten (`.skireplay` in Dokumente/Replays), für die Fusion.
        var rawReplayName: String?

        /// JSON von `DayEdits`; nil = unverändert.
        var editsData: Data?

        @Relationship(deleteRule: .cascade, inverse: \FusedRunRecord.day)
        var fusedRuns: [FusedRunRecord] = []

        init(id: UUID = UUID(), startDate: Date, isActive: Bool = true, resortID: String? = nil) {
            self.id = id
            self.startDate = startDate
            self.isActive = isActive
            self.resortID = resortID
            distance = 0; movingTime = 0; maxSpeed = 0; ascent = 0; descent = 0; pointCount = 0
        }
    }

    /// Ein Block Trackpunkte (binär, siehe `TrackPointCodec`). Ein Tag hat viele Blöcke.
    @Model
    final class TrackChunkRecord {
        var index: Int
        var startDate: Date
        var pointCount: Int
        @Attribute(.externalStorage) var payload: Data
        var day: SkiDayRecord?

        init(index: Int, startDate: Date, pointCount: Int, payload: Data) {
            self.index = index
            self.startDate = startDate
            self.pointCount = pointCount
            self.payload = payload
        }
    }

    /// Eine fusionierte Abfahrt (binär, siehe `FusedRunCodec`).
    @Model
    final class FusedRunRecord {
        var startDate: Date
        var endDate: Date
        var algorithmVersion: Int
        @Attribute(.externalStorage) var payload: Data
        var day: SkiDayRecord?

        init(startDate: Date, endDate: Date, algorithmVersion: Int, payload: Data) {
            self.startDate = startDate
            self.endDate = endDate
            self.algorithmVersion = algorithmVersion
            self.payload = payload
        }
    }
}

typealias SkiDayRecord = SkitrackerSchemaV5.SkiDayRecord
typealias TrackChunkRecord = SkitrackerSchemaV5.TrackChunkRecord
typealias FusedRunRecord = SkitrackerSchemaV5.FusedRunRecord

extension SkiDayRecord {
    var mode: TrackingMode {
        get { TrackingMode(rawValue: trackingMode) ?? .ski }
        set { trackingMode = newValue.rawValue }
    }

    /// Korrekturen von Hand; schreiben nur über `DayRepository`.
    var edits: DayEdits {
        editsData.flatMap { try? JSONDecoder().decode(DayEdits.self, from: $0) } ?? DayEdits()
    }
}

enum SkitrackerMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SkitrackerSchemaV1.self, SkitrackerSchemaV2.self, SkitrackerSchemaV3.self, SkitrackerSchemaV4.self,
         SkitrackerSchemaV5.self]
    }
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: SkitrackerSchemaV1.self, toVersion: SkitrackerSchemaV2.self),
         .lightweight(fromVersion: SkitrackerSchemaV2.self, toVersion: SkitrackerSchemaV3.self),
         .lightweight(fromVersion: SkitrackerSchemaV3.self, toVersion: SkitrackerSchemaV4.self),
         .lightweight(fromVersion: SkitrackerSchemaV4.self, toVersion: SkitrackerSchemaV5.self)]
    }
}

enum PersistenceController {
    /// Aktuelles Schema. Bei einer neuen Version hier und in den Typaliasen oben umstellen.
    static let currentSchema = SkitrackerSchemaV5.self

    /// `inMemory` für Tests, Previews und UI-Tests; `url` nur für Tests (Migration).
    static func makeContainer(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        let schema = Schema(versionedSchema: currentSchema)
        let config: ModelConfiguration
        if inMemory {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            // Ordner beim ersten Start selbst anlegen, sonst scheitert das Anlegen der Datenbank.
            let storeURL = url ?? URL.applicationSupportDirectory.appending(path: "Skitracker.store")
            try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            config = ModelConfiguration(schema: schema, url: storeURL)
        }
        return try ModelContainer(for: schema, migrationPlan: SkitrackerMigrationPlan.self,
                                  configurations: [config])
    }
}
