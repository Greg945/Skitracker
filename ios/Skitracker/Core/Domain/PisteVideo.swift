import Foundation

/// Video einer Pistenfahrt auf YouTube mit dem Ausschnitt, der nur diese Piste zeigt
/// (`<id>.videos.json`, Format siehe `docs/formats.md`). Es wird nichts heruntergeladen.
nonisolated struct PisteVideo: Codable, Hashable, Sendable {
    enum Coverage: String, Codable, Sendable {
        /// Die ganze Piste von oben bis unten.
        case full
        /// Nur ein Teil der Piste.
        case partial
    }

    /// Pistennummer wie im Pistenplan, z. B. „14a“.
    var ref: String
    /// YouTube-ID.
    var video: String
    /// Ausschnitt in ganzen Sekunden. Ohne `end` läuft das Video bis zum Schluss.
    var start: Int
    var end: Int?
    var coverage: Coverage
    var title: String
    var channel: String

    /// Länge des Ausschnitts, nil wenn er bis zum Schluss des Videos geht.
    var duration: TimeInterval? { end.map { TimeInterval($0 - start) } }

    /// ID mit 11 erlaubten Zeichen und ein sinnvoller Ausschnitt.
    var isValid: Bool {
        video.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil && start >= 0 && (end ?? .max) > start
    }

    /// Öffnet das Video bei YouTube ab dem Start der Piste.
    var watchURL: URL? { URL(string: "https://www.youtube.com/watch?v=\(video)&t=\(start)s") }
}

/// Inhalt von `<id>.videos.json`.
nonisolated struct PisteVideoCatalog: Codable, Sendable {
    var format: Int
    /// Tag, an dem alle Videos zuletzt geprüft wurden (JJJJ-MM-TT).
    var checked: String
    var videos: [PisteVideo]

    /// Video zur Piste (`Piste.groupKey`), nil wenn keines hinterlegt oder der Eintrag kaputt ist.
    func video(forPisteGroup key: String) -> PisteVideo? {
        videos.first { "piste:\($0.ref)" == key && $0.isValid }
    }
}
