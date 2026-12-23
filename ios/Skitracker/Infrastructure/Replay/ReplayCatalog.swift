import Foundation

/// Findet Replay-Dateien: mitgelieferte im App-Paket und eigene in „Dokumente/Replays“
/// (z. B. Rohdaten-Aufzeichnungen vom iPhone oder über die Dateien-App importiert).
nonisolated struct ReplayCatalog: Sendable {
    struct Item: Identifiable, Hashable, Sendable {
        var url: URL
        var isBundled: Bool
        var id: URL { url }
        var displayName: String {
            url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " ")
        }
    }

    static let fileExtension = "skireplay"

    var bundle: Bundle = .main
    var documentsDirectory: URL? = FileManager.default
        .urls(for: .documentDirectory, in: .userDomainMask).first?
        .appending(path: "Replays", directoryHint: .isDirectory)

    func items() -> [Item] {
        let bundled = (bundle.urls(forResourcesWithExtension: Self.fileExtension, subdirectory: nil) ?? [])
            .map { Item(url: $0, isBundled: true) }
        var own: [Item] = []
        if let dir = documentsDirectory,
           let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            own = files.filter { $0.pathExtension == Self.fileExtension }
                .map { Item(url: $0, isBundled: false) }
        }
        // Mitgelieferte zuerst, dann eigene Aufzeichnungen (Datum im Namen), neueste oben.
        return bundled.sorted { $0.displayName < $1.displayName } + own.sorted { $0.displayName > $1.displayName }
    }
}
