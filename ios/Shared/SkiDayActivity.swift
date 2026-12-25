import ActivityKit
import Foundation

/// Live-Anzeige auf dem Sperrbildschirm während eines Skitags. Nur das Wichtigste: Tempo und Höchsttempo.
/// Gehört zur App und zur Widget-Erweiterung (Ordner `Shared`).
nonisolated struct SkiDayActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Ganze km/h.
        var speed: Int
        var maxSpeed: Int
        var activity: Activity
        /// Die eben gefahrene Piste zum Bewerten; nil = gerade nichts zu fragen.
        var rating: Rating?
    }

    struct Rating: Codable, Hashable {
        /// `Piste.groupKey`
        var piste: String
        var number: String
        var color: PisteColor
        /// nil = noch keine Sterne.
        var stars: Int?
    }

    enum PisteColor: String, Codable, Hashable { case blue, red, black, orange, grey }

    enum Activity: String, Codable, Hashable {
        case run, lift, pause

        var title: String {
            switch self {
            case .run: "Auf der Piste"
            case .lift: "Im Lift"
            case .pause: "Pause"
            }
        }

        var systemImage: String {
            switch self {
            case .run: "figure.skiing.downhill"
            case .lift: "cablecar"
            case .pause: "cup.and.saucer"
            }
        }
    }

    var start: Date
}
