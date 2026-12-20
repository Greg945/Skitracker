import Foundation

/// Visitenkarte eines Fahrers für die Crew (Freunde ohne Server, Gregs Entscheidung vom 20.12.2026):
/// Name, Saisonsummen, Bestwerte und gefahrene Pisten. Wird als `.skicrew`-Datei (JSON) verschickt,
/// z. B. per AirDrop oder Nachricht, und beim Freund importiert. Format in `docs/formats.md`.
nonisolated struct CrewCard: Codable, Hashable, Sendable, Identifiable {
    static let fileExtension = "skicrew"
    static let currentFormat = 1

    var format = CrewCard.currentFormat
    var id: UUID
    var name: String
    /// Farbe des Avatars als Hex („#3A5BF0“).
    var color: String
    /// Stand der Werte.
    var updated: Date
    var resortID: String
    var days = 0
    var runs = 0
    /// Höhenmeter bergab, m.
    var descent = 0.0
    /// m
    var distance = 0.0
    /// m/s
    var topSpeed = 0.0
    /// Längster Sprung, s.
    var longestAirtime: Double?
    /// Tiefste Kurvenlage, Grad.
    var maxLean: Double?
    /// Härtester Schwung, g.
    var maxG: Double?
    /// Gefahrene Pisten (`Piste.groupKey`).
    var pistes: [String] = []
    /// Anzahl der nummerierten Pisten des Skigebiets (für den Anteil).
    var pisteTotal = 0
    /// Beispielfreund, der in der App mitfährt (nicht importiert).
    var isDemo = false

    var completion: Double { pisteTotal > 0 ? min(1, Double(pistes.count) / Double(pisteTotal)) : 0 }
    var initial: String { name.first.map { String($0).uppercased() } ?? "?" }

    func encoded() throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(self)
    }

    static func decode(_ data: Data) throws -> CrewCard {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let card = try d.decode(CrewCard.self, from: data)
        guard card.format <= currentFormat else { throw DecodeError.newerFormat }
        return card
    }

    enum DecodeError: LocalizedError {
        case newerFormat
        var errorDescription: String? { "Die Crew-Karte stammt aus einer neueren App-Version." }
    }

    private enum CodingKeys: String, CodingKey {
        case format, id, name, color, updated, resortID, days, runs, descent, distance, topSpeed
        case longestAirtime, maxLean, maxG, pistes, pisteTotal, isDemo
    }

    init(id: UUID = UUID(), name: String, color: String, updated: Date = .now, resortID: String) {
        self.id = id; self.name = name; self.color = color; self.updated = updated; self.resortID = resortID
    }

    /// Tolerant: fehlende Felder (ältere/fremde Karten) bekommen Standardwerte.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(Int.self, forKey: .format) ?? 1
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#3A5BF0"
        updated = try c.decodeIfPresent(Date.self, forKey: .updated) ?? .distantPast
        resortID = try c.decodeIfPresent(String.self, forKey: .resortID) ?? ""
        days = try c.decodeIfPresent(Int.self, forKey: .days) ?? 0
        runs = try c.decodeIfPresent(Int.self, forKey: .runs) ?? 0
        descent = try c.decodeIfPresent(Double.self, forKey: .descent) ?? 0
        distance = try c.decodeIfPresent(Double.self, forKey: .distance) ?? 0
        topSpeed = try c.decodeIfPresent(Double.self, forKey: .topSpeed) ?? 0
        longestAirtime = try c.decodeIfPresent(Double.self, forKey: .longestAirtime)
        maxLean = try c.decodeIfPresent(Double.self, forKey: .maxLean)
        maxG = try c.decodeIfPresent(Double.self, forKey: .maxG)
        pistes = try c.decodeIfPresent([String].self, forKey: .pistes) ?? []
        pisteTotal = try c.decodeIfPresent(Int.self, forKey: .pisteTotal) ?? 0
        isDemo = try c.decodeIfPresent(Bool.self, forKey: .isDemo) ?? false
    }
}

/// Kopf-an-Kopf zweier Fahrer: je Wert, wer vorne liegt, und der Punktestand.
nonisolated struct HeadToHead: Sendable, Equatable {
    enum Metric: String, CaseIterable, Sendable {
        case completion, descent, topSpeed, runs, airtime, lean
    }

    struct Row: Sendable, Equatable, Identifiable {
        var metric: Metric
        var mine: Double
        var theirs: Double
        var id: Metric { metric }
        /// true = ich vorne, false = der andere, nil = gleich.
        var mineAhead: Bool? { mine == theirs ? nil : mine > theirs }
        var difference: Double { mine - theirs }
    }

    var rows: [Row]
    var myScore: Int { rows.filter { $0.mineAhead == true }.count }
    var theirScore: Int { rows.filter { $0.mineAhead == false }.count }

    init(me: CrewCard, friend: CrewCard) {
        var rows: [Row] = [
            Row(metric: .completion, mine: me.completion, theirs: friend.completion),
            Row(metric: .descent, mine: me.descent, theirs: friend.descent),
            Row(metric: .topSpeed, mine: me.topSpeed, theirs: friend.topSpeed),
            Row(metric: .runs, mine: Double(me.runs), theirs: Double(friend.runs)),
        ]
        if me.longestAirtime != nil || friend.longestAirtime != nil {
            rows.append(Row(metric: .airtime, mine: me.longestAirtime ?? 0, theirs: friend.longestAirtime ?? 0))
        }
        if me.maxLean != nil || friend.maxLean != nil {
            rows.append(Row(metric: .lean, mine: me.maxLean ?? 0, theirs: friend.maxLean ?? 0))
        }
        self.rows = rows
    }
}

/// Rangliste: alle Karten nach einem Wert sortiert.
nonisolated enum CrewRanking {
    static func ranked(_ cards: [CrewCard], by metric: HeadToHead.Metric) -> [CrewCard] {
        cards.sorted { value($0, metric) > value($1, metric) }
    }

    static func value(_ c: CrewCard, _ metric: HeadToHead.Metric) -> Double {
        switch metric {
        case .completion: c.completion
        case .descent: c.descent
        case .topSpeed: c.topSpeed
        case .runs: Double(c.runs)
        case .airtime: c.longestAirtime ?? 0
        case .lean: c.maxLean ?? 0
        }
    }

    /// Freunde, die beim Pisten-Anteil vor mir liegen („Alex hat dich überholt“).
    static func ahead(of me: CrewCard, in friends: [CrewCard]) -> [CrewCard] {
        friends.filter { $0.resortID == me.resortID && $0.completion > me.completion }
    }
}
