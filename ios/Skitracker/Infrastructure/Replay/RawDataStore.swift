import Foundation

/// Rohdaten in „Dokumente/Replays“: belegter Platz, Aufräumen nach `SensorPlan.keepRawDays` und
/// Löschen von Hand (Einstellungen → Genauigkeit & Akku).
///
/// Gelöscht werden nur die großen IMU-Dateien (`.skimotion`). Die `.skireplay`-Dateien (GPS,
/// Barometer, ein paar MB pro Tag) bleiben als Diagnose; ohne IMU-Datei lässt sich eine Abfahrt
/// aber nicht mehr neu fusionieren.
nonisolated struct RawDataStore: Sendable {
    var directory: URL?

    struct Usage: Hashable, Sendable {
        /// Bytes der IMU-Rohdaten (`.skimotion`).
        var imuBytes: Int64 = 0
        /// Bytes der Replay-Dateien (`.skireplay`).
        var replayBytes: Int64 = 0
        var imuFiles = 0
    }

    func usage() -> Usage {
        var u = Usage()
        for (url, size, _) in files() {
            if url.pathExtension == ImuFileCodec.fileExtension {
                u.imuBytes += size
                u.imuFiles += 1
            } else if url.pathExtension == ReplayCatalog.fileExtension {
                u.replayBytes += size
            }
        }
        return u
    }

    /// Löscht IMU-Dateien, die älter als `days` Tage sind. Gibt die Anzahl zurück.
    @discardableResult
    func removeIMU(olderThan days: Int, now: Date = .now) -> Int {
        let limit = now.addingTimeInterval(-Double(days) * 86_400)
        var removed = 0
        for (url, _, date) in files() where url.pathExtension == ImuFileCodec.fileExtension && date < limit {
            if (try? FileManager.default.removeItem(at: url)) != nil { removed += 1 }
        }
        return removed
    }

    /// Löscht alle IMU-Dateien außer `keeping` (z. B. die der laufenden Aufnahme).
    @discardableResult
    func removeAllIMU(keeping: Set<URL> = []) -> Int {
        var removed = 0
        for (url, _, _) in files() where url.pathExtension == ImuFileCodec.fileExtension
            && !keeping.contains(url.standardizedFileURL) {
            if (try? FileManager.default.removeItem(at: url)) != nil { removed += 1 }
        }
        return removed
    }

    private func files() -> [(URL, Int64, Date)] {
        guard let directory,
              let urls = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return [] }
        return urls.map { url in
            let v = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            return (url.standardizedFileURL, Int64(v?.fileSize ?? 0), v?.contentModificationDate ?? .distantPast)
        }
    }
}
