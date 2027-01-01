import Foundation

/// Bewertung einer Piste: Sterne, Eigenschaften und ein kurzer Kommentar. Format in `docs/formats.md`.
nonisolated struct PisteRating: Codable, Equatable, Sendable {
    /// Bleibende Eigenschaften; wie sie heute ist, steht im `PisteReport`.
    enum Tag: String, Codable, CaseIterable, Sendable {
        case view, carving, wide, varied, easygoing
        case crowded, narrow, flat, bumpy
    }

    static let maxNote = 100
    /// Emojis brauchen bis zu 25 Byte; alle Bewertungen zusammen müssen durch den Server passen.
    static let maxNoteBytes = 240

    /// 1 bis 5
    var stars: Int
    var tags: [Tag]
    var note: String?
    /// Zuletzt geändert, s seit 1970.
    var t: Double

    enum CodingKeys: String, CodingKey { case stars = "s", tags = "g", note = "n", t }

    init(stars: Int, tags: [Tag] = [], note: String? = nil, at time: Date) {
        self.init(stars: stars, tags: tags, note: note, t: time.timeIntervalSince1970.rounded())
    }

    private init(stars: Int, tags: [Tag], note: String?, t: Double) {
        self.stars = min(max(stars, 1), 5)
        self.tags = Tag.allCases.filter(tags.contains)
        self.note = note.flatMap(Self.clean)
        self.t = t
    }

    /// Tolerant und begrenzt: Die Werte kommen auch von anderen Geräten und neueren Versionen.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let stars = try c.decode(Double.self, forKey: .stars)
        guard stars >= 1, stars <= 5 else { throw DecodingError.dataCorruptedError(forKey: .stars, in: c, debugDescription: "Sterne") }
        self.init(stars: Int(stars.rounded()), tags: ((try? c.decode([String].self, forKey: .tags)) ?? []).compactMap(Tag.init(rawValue:)),
                  note: try? c.decode(String.self, forKey: .note), t: (try? c.decode(Double.self, forKey: .t)) ?? 0)
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(stars, forKey: .stars)
        if !tags.isEmpty { try c.encode(tags, forKey: .tags) }
        try c.encodeIfPresent(note, forKey: .note)
        try c.encode(t, forKey: .t)
    }

    var date: Date { Date(timeIntervalSince1970: t) }

    /// Eine Zeile, höchstens `maxNote` Zeichen; leer = kein Kommentar.
    static func clean(_ note: String) -> String? {
        var s = note.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(maxNote)
        while s.utf8.count > maxNoteBytes { s.removeLast() }
        return s.isEmpty ? nil : String(s)
    }
}

/// Wie eine Piste gerade ist. Zählt nur am selben Tag.
nonisolated struct PisteReport: Codable, Equatable, Sendable {
    enum Condition: String, Codable, CaseIterable, Sendable {
        case groomed, powder, icy, slushy, moguls, stones, crowded
    }

    var condition: Condition
    /// s seit 1970
    var t: Double

    enum CodingKeys: String, CodingKey { case condition = "c", t }

    init(_ condition: Condition, at time: Date) {
        self.condition = condition
        t = time.timeIntervalSince1970.rounded()
    }

    var date: Date { Date(timeIntervalSince1970: t) }

    /// Meldungen mit falsch gehender Uhr (mehr als eine Stunde voraus) zählen nicht.
    func isCurrent(at now: Date, calendar: Calendar = .current) -> Bool {
        calendar.isDate(date, inSameDayAs: now) && date.timeIntervalSince(now) < 3600
    }
}

/// Alle Bewertungen einer Person, je Piste (`Piste.groupKey`).
nonisolated struct RatingBook: Codable, Equatable, Sendable {
    var ratings: [String: PisteRating] = [:]
    var reports: [String: PisteReport] = [:]

    /// Beste Zeiten für den Vergleich. Nur in dem, was Freunde bekommen, nie in der eigenen Datei oder im Backup.
    var times: [String: PisteTime] = [:]

    enum CodingKeys: String, CodingKey { case ratings, reports, times }

    /// Der Server nimmt höchstens 32.000 Zeichen (`RATINGS_BLOB` in server/src/index.ts). Verschlüsselt und als Base64 wird aus
    /// 3 Byte 4 Zeichen, dazu 28 Byte für Nonce und Prüfsumme.
    static let maxBytes = 32_000 / 4 * 3 - 28

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Eine unlesbare Bewertung (z. B. aus einer neueren Version) darf die anderen nicht mitreißen.
        ratings = ((try? c.decode([String: Lenient<PisteRating>].self, forKey: .ratings)) ?? [:]).compactMapValues(\.value)
        reports = ((try? c.decode([String: Lenient<PisteReport>].self, forKey: .reports)) ?? [:]).compactMapValues(\.value)
        times = ((try? c.decode([String: Lenient<PisteTime>].self, forKey: .times)) ?? [:]).compactMapValues(\.value)
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(ratings, forKey: .ratings)
        try c.encode(reports, forKey: .reports)
        if !times.isEmpty { try c.encode(times, forKey: .times) }
    }

    var isEmpty: Bool { ratings.isEmpty && reports.isEmpty && times.isEmpty }

    /// Was die Freunde bekommen: ohne alte Meldungen und klein genug für den Server. nil = nichts zu teilen.
    func shared(at now: Date) -> RatingBook? {
        var book = self
        book.reports = reports.filter { $0.value.isCurrent(at: now) }
        // Passt es nicht, fallen zuerst die ältesten Zeiten weg, dann die ältesten Kommentare, dann die ältesten Bewertungen.
        if book.size > Self.maxBytes {
            for key in times.sorted(by: { ($0.value.t, $0.key) < ($1.value.t, $1.key) }).map(\.key) where book.size > Self.maxBytes { book.times[key] = nil }
        }
        let oldest = ratings.sorted { ($0.value.t, $0.key) < ($1.value.t, $1.key) }.map(\.key)
        for key in oldest where book.ratings[key]?.note != nil && book.size > Self.maxBytes { book.ratings[key]?.note = nil }
        for key in oldest where book.size > Self.maxBytes { book.ratings[key] = nil }
        return book.isEmpty ? nil : book
    }

    private var size: Int { (try? JSONEncoder().encode(self).count) ?? 0 }

    /// Aus einem Backup dazunehmen: Je Piste gilt die neuere Bewertung. Gibt zurück, wie viele neu oder neuer waren.
    @discardableResult
    mutating func merge(_ other: RatingBook) -> Int {
        var count = 0
        for (key, r) in other.ratings where r.t > ratings[key]?.t ?? -1 { ratings[key] = r; count += 1 }
        for (key, r) in other.reports where r.t > reports[key]?.t ?? -1 { reports[key] = r }
        return count
    }
}

private nonisolated struct Lenient<Value: Decodable & Sendable>: Decodable, Sendable {
    var value: Value?
    init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
}

/// Bewertungen von dir und deinen Freunden zusammen.
nonisolated struct CrewRatings: Sendable {
    struct Rater: Hashable, Sendable, Identifiable {
        /// `CrewRider.me` = du.
        var id: String
        var name: String
        var color: String
        /// Beispielfreund „Alex“.
        var isDemo = false
        var isMe: Bool { id == CrewRider.me }
        var initial: String { name.first.map { String($0).uppercased() } ?? "?" }
    }

    struct Entry: Equatable, Sendable, Identifiable {
        var rater: Rater
        var rating: PisteRating
        var id: String { rater.id }
    }

    struct Report: Equatable, Sendable, Identifiable {
        var rater: Rater
        var report: PisteReport
        var id: String { rater.id }
    }

    struct Summary: Equatable, Sendable, Identifiable {
        /// `Piste.groupKey`
        var key: String
        var average: Double
        var count: Int
        /// Häufigste Eigenschaften, höchstens drei.
        var tags: [PisteRating.Tag]
        var id: String { key }
    }

    var books: [(rater: Rater, book: RatingBook)]

    /// Einzelne Bewertungen einer Piste: du zuerst, dann die neuesten.
    func entries(for key: String) -> [Entry] {
        books.compactMap { b in b.book.ratings[key].map { Entry(rater: b.rater, rating: $0) } }
            .sorted { ($0.rater.isMe ? 1 : 0, $0.rating.t, $1.rater.name) > ($1.rater.isMe ? 1 : 0, $1.rating.t, $0.rater.name) }
    }

    /// Meldungen von heute, die neueste zuerst.
    func reports(for key: String, at now: Date) -> [Report] {
        books.compactMap { b in b.book.reports[key].map { Report(rater: b.rater, report: $0) } }
            .filter { $0.report.isCurrent(at: now) }
            .sorted { $0.report.t > $1.report.t }
    }

    func summary(for key: String) -> Summary? { Self.summary(key, books.compactMap { $0.book.ratings[key] }) }

    private static func summary(_ key: String, _ ratings: [PisteRating]) -> Summary? {
        guard !ratings.isEmpty else { return nil }
        let counts = ratings.flatMap(\.tags).reduce(into: [PisteRating.Tag: Int]()) { $0[$1, default: 0] += 1 }
        let order = PisteRating.Tag.allCases
        let tags = order.filter { counts[$0] != nil }.sorted { counts[$0]! > counts[$1]! }   // stabil: sonst in der festen Reihenfolge
        return Summary(key: key, average: Double(ratings.reduce(0) { $0 + $1.stars }) / Double(ratings.count), count: ratings.count,
                       tags: Array(tags.prefix(3)))
    }

    /// Bestenliste: nach Schnitt, bei gleichem Schnitt zählen mehr Stimmen, dann die Nummer.
    func ranking() -> [Summary] {
        Set(books.flatMap(\.book.ratings.keys)).compactMap(summary(for:)).sorted(by: Self.better)
    }

    /// Ab diesem Schnitt gilt eine Piste als Tipp.
    static let tipAverage = 4.0

    /// Was Freunde mögen und du noch nicht gefahren bist. Der Schnitt zählt nur die Freunde.
    func tips(undriven: Set<String>) -> [Summary] {
        let friends = CrewRatings(books: books.filter { !$0.rater.isMe })
        let mine = books.first { $0.rater.isMe }?.book
        return friends.ranking().filter { $0.average >= Self.tipAverage && undriven.contains($0.key) && mine?.ratings[$0.key] == nil }
    }

    private static func better(_ a: Summary, _ b: Summary) -> Bool {
        if a.average != b.average { return a.average > b.average }
        if a.count != b.count { return a.count > b.count }
        return a.key.localizedStandardCompare(b.key) == .orderedAscending
    }
}
