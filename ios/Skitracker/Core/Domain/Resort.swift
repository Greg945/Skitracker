import Foundation

/// Kopfdaten eines Skigebiets-Pakets (`<id>.resort.json`, erzeugt von `Tools/fetch_resort.py`).
nonisolated struct ResortManifest: Codable, Hashable, Sendable {
    var id: String
    var name: String
    /// [Länge, Breite]
    var center: [Double]
    var zoom: Double
    /// [minLon, minLat, maxLon, maxLat]
    var bbox: [Double]
    var generated: String?
    var attribution: String
    /// Teilgebiete (z. B. Samnaun) für Abzeichen; fehlt in älteren Paketen.
    var regions: [Region]?
    /// Pistenrettung des Skigebiets; fehlt in älteren Paketen.
    var emergency: [EmergencyContact]?

    nonisolated struct Region: Codable, Hashable, Sendable {
        var id: String
        var name: String
        /// Lifte, deren Nummer so beginnt, gehören zum Teilgebiet.
        var liftRefPrefixes: [String]

        func contains(_ lift: Lift) -> Bool {
            guard let ref = lift.ref, let first = ref.first else { return false }
            return liftRefPrefixes.contains(String(first))
        }
    }

    func contains(_ p: GeoPoint) -> Bool {
        bbox.count == 4 && (bbox[0]...bbox[2]).contains(p.longitude) && (bbox[1]...bbox[3]).contains(p.latitude)
    }
}

/// Eine Piste (ein OSM-Weg). Mehrere Wege mit gleicher Nummer bilden zusammen eine Piste im Sinne
/// des Pistenplans, siehe `groupKey`.
nonisolated struct Piste: Hashable, Sendable, Identifiable {
    var id: String
    var ref: String?
    var name: String?
    var difficulty: PisteDifficulty
    var isArea: Bool
    var isConnection: Bool
    /// Linie bzw. Außenring der Fläche.
    var line: [GeoPoint]
    var length: Double
    var minElevation: Double?
    var maxElevation: Double?
    /// Höhe je Punkt von `line` (aus dem Paket), für Richtung bergab und Navigation.
    var elevations: [Double]? = nil

    /// Gruppiert Wege zu „einer Piste“: Nummer, sonst Name, sonst der Weg selbst.
    var groupKey: String {
        if let ref, !ref.isEmpty { return "piste:\(ref)" }
        if let name, !name.isEmpty { return "piste:\(name)" }
        return "piste:\(id)"
    }

    /// „12 Idjochabfahrt“, „Piste 12“, „Skiweg“ …
    var title: String {
        switch (ref, name) {
        // OSM trägt oft nur die Nummer auch als Namen ein („12“/„12“) → „Piste 12“
        case let (r?, n?) where !r.isEmpty && !n.isEmpty && n != r && !n.hasPrefix("Piste"): "\(r) \(n)"
        case let (r?, _) where !r.isEmpty: "Piste \(r)"
        case let (_, n?) where !n.isEmpty: n
        default: isConnection ? "Skiweg" : "Piste ohne Namen"
        }
    }
}

nonisolated struct Lift: Hashable, Sendable, Identifiable {
    var id: String
    var ref: String?
    var name: String?
    var kind: LiftKind
    /// Von der Tal- zur Bergstation.
    var line: [GeoPoint]
    var length: Double
    var bottomElevation: Double?
    var topElevation: Double?
    /// Fahrzeit laut OSM, s.
    var duration: Double?
    /// Personen pro Stunde.
    var capacity: Double?
    var heated: Bool?
    var bubble: Bool?

    /// Sektionen einer Bahn (gleiche Nummer, z. B. „Silvrettabahn I/II“) zählen als eine Bahn.
    var groupKey: String { "lift:\(ref?.isEmpty == false ? ref! : id)" }

    var title: String {
        switch (ref, name) {
        case let (r?, n?) where !r.isEmpty: "\(r) \(n)"
        case let (_, n?): n
        default: kind.title
        }
    }
}

/// Ein Skigebiet mit allen Pisten und Liften.
nonisolated struct Resort: Sendable {
    var manifest: ResortManifest
    var pistes: [Piste]
    var lifts: [Lift]

    var id: String { manifest.id }

    func piste(id: String) -> Piste? { pistes.first { $0.id == id } }
    func lift(id: String) -> Lift? { lifts.first { $0.id == id } }

    /// Ein Weg der Piste mit dieser Gruppe (für Farbe/Schwierigkeit).
    func piste(forGroup key: String) -> Piste? {
        pistes.filter { $0.groupKey == key && !$0.isArea }.max { $0.length < $1.length }
    }

    func lift(forGroup key: String) -> Lift? { lifts.first { $0.groupKey == key } }

    /// Titel einer Gruppe (Piste oder Lift) für Statistiken.
    func title(forGroup key: String) -> String {
        if let p = pistes.first(where: { $0.groupKey == key && !$0.isArea }) { return p.title }
        if let l = lifts.first(where: { $0.groupKey == key }) {
            // Bei mehreren Sektionen den gemeinsamen Namen ohne „I/II“ zeigen.
            let sections = lifts.filter { $0.groupKey == key }
            if sections.count > 1, let name = l.name {
                let base = name.replacingOccurrences(of: #"\s+(I{1,3}|IV|\d)$"#, with: "", options: .regularExpression)
                return [l.ref, base].compactMap { $0 }.joined(separator: " ")
            }
            return l.title
        }
        return "Unbekannt"
    }
}

extension LiftKind {
    nonisolated var title: String {
        switch self {
        case .cableCar: "Pendelbahn"
        case .gondola: "Gondelbahn"
        case .mixedLift: "Kombibahn"
        case .chairLift: "Sessellift"
        case .dragLift, .tBar, .jBar, .platter: "Schlepplift"
        case .ropeTow: "Seillift"
        case .magicCarpet: "Förderband"
        case .other: "Lift"
        }
    }
}

extension PisteDifficulty {
    nonisolated var title: String {
        switch self {
        case .novice, .easy: "leicht (blau)"
        case .intermediate: "mittel (rot)"
        case .advanced, .expert: "schwer (schwarz)"
        case .freeride, .extreme: "Skiroute"
        case .unknown: "unbekannt"
        }
    }
}
