import Foundation
import SwiftData

/// Version 1 des Speicherschemas. Änderungen immer als neue `VersionedSchema` +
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

typealias SkiDayRecord = SkitrackerSchemaV1.SkiDayRecord
typealias TrackChunkRecord = SkitrackerSchemaV1.TrackChunkRecord

enum SkitrackerMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SkitrackerSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

enum PersistenceController {
    /// `inMemory` für Tests, Previews und UI-Tests.
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SkitrackerSchemaV1.self)
        let config: ModelConfiguration
        if inMemory {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            // Ordner beim ersten Start selbst anlegen, sonst scheitert das Anlegen der Datenbank.
            let dir = URL.applicationSupportDirectory
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            config = ModelConfiguration(schema: schema, url: dir.appending(path: "Skitracker.store"))
        }
        return try ModelContainer(for: schema, migrationPlan: SkitrackerMigrationPlan.self,
                                  configurations: [config])
    }
}
