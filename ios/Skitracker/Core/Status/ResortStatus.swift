import Foundation

/// Welche Lifte und Pisten gerade offen sind, laut ischgl.com. Kein amtlicher Dienst: Die Seite wird
/// gelesen, wie sie ist; passt sie nicht mehr, gibt es keinen Stand statt eines falschen.
nonisolated struct ResortStatus: Codable, Hashable, Sendable {
    enum State: String, Codable, Sendable { case open, closed, partly }

    /// Betriebszeiten in Minuten ab Mitternacht (Ortszeit des Skigebiets).
    struct Hours: Codable, Hashable, Sendable {
        var opens: Int
        var closes: Int
    }

    struct LiftState: Codable, Hashable, Sendable {
        var isOpen: Bool
        var hours: Hours?
    }

    /// Wann die App geladen hat.
    var fetched: Date
    /// „Letztes Update“ auf der Seite selbst, falls angegeben.
    var updated: Date?
    /// Schlüssel `Lift.groupKey` bzw. `Piste.groupKey`.
    var lifts: [String: LiftState]
    var pistes: [String: State]

    static let source = "ischgl.com"
    static let page = URL(string: "https://www.ischgl.com/en/winter/silvretta-arena/open-facilities")!

    /// Der Zeitpunkt, der in der App als „Stand“ steht.
    var asOf: Date { updated ?? fetched }

    /// Danach zählt der Stand nicht mehr für die Navigation und wird als alt gezeigt.
    static let maxAge: TimeInterval = 3 * 3600

    func isFresh(at now: Date) -> Bool {
        let age = now.timeIntervalSince(asOf)
        return age > -600 && age < Self.maxAge && now.timeIntervalSince(fetched) < Self.maxAge
    }

    var openLifts: Int { lifts.values.count(where: \.isOpen) }
    var openPistes: Int { pistes.values.count { $0 != .closed } }

    func state(forGroup key: String) -> State? {
        if let lift = lifts[key] { return lift.isOpen ? .open : .closed }
        return pistes[key]
    }

    /// Alles, was ganz geschlossen ist (für die Navigation; teilweise offene Pisten bleiben erlaubt).
    var closedGroups: Set<String> {
        Set(lifts.filter { !$0.value.isOpen }.keys).union(pistes.filter { $0.value == .closed }.keys)
    }
}

/// Liest die Seite „Offene Anlagen“ von ischgl.com. Je Bahn ein Block mit Status, Nummer, Betriebszeiten und
/// darunter die Pisten mit eigenem Status. Dieselbe Piste steht bei mehreren Bahnen und kann Abschnitte haben.
nonisolated enum ResortStatusParser {
    /// Weniger Bahnen oder Pisten heißt: Die Seite sieht anders aus als erwartet.
    static let minimumLifts = 20
    static let minimumPistes = 20

    static func parse(_ html: String, fetched: Date, timeZone: TimeZone) -> ResortStatus? {
        guard let list = html.range(of: "id=\"accordion-facilities\"") else { return nil }
        let blocks = html[list.upperBound...].components(separatedBy: "class=\"accordion-item facilities-accordion-item\"").dropFirst()
        var lifts: [String: ResortStatus.LiftState] = [:]
        var pistes: [String: ResortStatus.State] = [:]
        for block in blocks {
            let rows = block.components(separatedBy: "facilities-accordion-grid--slopes")
            guard let head = rows.first, let isOpen = openState(head),
                  let ref = text(in: head, after: "<span>", until: "</span>"), isReference(ref) else { continue }
            lifts["lift:\(ref)"] = .init(isOpen: isOpen, hours: hours(in: block))
            for row in rows.dropFirst() {
                guard let open = openState(row), let letter = row.range(of: "status__letter\">"),
                      let number = pisteNumber(row[letter.upperBound...]) else { continue }
                let key = "piste:\(number)", new: ResortStatus.State = open ? .open : .closed
                if let old = pistes[key], old != new { pistes[key] = .partly } else { pistes[key] = new }
            }
        }
        guard lifts.count >= minimumLifts, pistes.count >= minimumPistes else { return nil }
        return ResortStatus(fetched: fetched, updated: updated(html, timeZone: timeZone), lifts: lifts, pistes: pistes)
    }

    private static func openState(_ s: String) -> Bool? {
        let open = s.range(of: "status-icon--open")?.lowerBound, closed = s.range(of: "status-icon--closed")?.lowerBound
        switch (open, closed) {
        case (nil, nil): return nil
        case (_, nil): return true
        case (nil, _): return false
        case (let o?, let c?): return o < c
        }
    }

    private static func text(in s: String, after: String, until: String) -> String? {
        guard let a = s.range(of: after), let b = s.range(of: until, range: a.upperBound..<s.endIndex) else { return nil }
        return s[a.upperBound..<b.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isReference(_ s: String) -> Bool { s.wholeMatch(of: /[A-Z]\d{1,2}/) != nil }

    /// Nummer hinter dem Schwierigkeits-Zeichen: `…M</span></span> 14a </div>`.
    private static func pisteNumber(_ s: Substring) -> String? {
        s.prefix(400).firstMatch(of: /<\/span>\s*<\/span>\s*([0-9]{1,3}[a-z]?)\s*</).map { String($0.1) }
    }

    /// Reguläre Betriebszeiten („08:30 - 16:00“), nicht die vom Abend.
    static func hours(in block: String) -> ResortStatus.Hours? {
        guard let label = block.range(of: "Operating hours") else { return nil }
        guard let m = block[label.upperBound...].prefix(600).firstMatch(of: /(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})/),
              let a = Int(m.1), let b = Int(m.2), let c = Int(m.3), let d = Int(m.4),
              a < 24, c < 24, b < 60, d < 60, a * 60 + b < c * 60 + d else { return nil }
        return .init(opens: a * 60 + b, closes: c * 60 + d)
    }

    private static func updated(_ html: String, timeZone: TimeZone) -> Date? {
        guard let label = html.range(of: "Last update"),
              let m = html[label.upperBound...].prefix(80).firstMatch(of: /(\d{1,2})\.(\d{1,2})\.(\d{4}),?\s*(\d{1,2}):(\d{2})/) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: Int(m.3), month: Int(m.2), day: Int(m.1), hour: Int(m.4), minute: Int(m.5)))
    }
}

/// Betriebszeiten der Lifte für den Heimweg: vom heutigen Stand, sonst aus dem Paket (`<id>.hours.json`).
nonisolated struct LiftHours: Codable, Hashable, Sendable {
    /// Wann die Zeiten im Paket abgelesen wurden (JJJJ-MM-TT).
    var asOf: String
    var source: String
    /// Je `Lift.groupKey` [öffnet, schließt] in Minuten ab Mitternacht.
    var lifts: [String: [Int]]

    func closing(_ key: String) -> Int? { lifts[key].flatMap { $0.count == 2 ? $0[1] : nil } }

    /// Zeiten aus einem frischen Stand übernehmen, geschlossene Lifte fallen weg.
    func updated(with status: ResortStatus?) -> [String: Int] {
        var out = lifts.compactMapValues { $0.count == 2 ? $0[1] : nil }
        for (key, lift) in status?.lifts ?? [:] {
            if !lift.isOpen { out[key] = 0 } else if let h = lift.hours { out[key] = h.closes }
        }
        return out
    }
}
