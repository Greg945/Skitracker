import Foundation

/// Kopf einer Clip-Datei. Schlüssel auf iOS und Android gleich, siehe `docs/formats.md`.
nonisolated struct ClipHeader: Codable, Hashable, Sendable {
    var id: String
    /// Beginn des Videos, Sekunden seit 1970, schon auf die echte Uhrzeit umgerechnet, falls `uncertainty` gesetzt ist.
    var start: Double
    /// Länge, s.
    var duration: Double
    /// Genauigkeit der Uhrzeit, s; nil = die Uhr des filmenden Handys wurde nicht verglichen.
    var uncertainty: Double?
    /// Standort der Kamera, falls bekannt.
    var lat: Double?
    var lon: Double?
    /// Name der filmenden Person, falls eingetragen.
    var filmer: String?
    var v = 1

    var place: GeoPoint? {
        guard let lat, let lon else { return nil }
        return GeoPoint(latitude: lat, longitude: lon)
    }
}

/// `.skiclip`: Video samt Aufnahmezeit in einer Datei. Messenger schreiben fremde Dateien nicht um, Videos schon.
nonisolated enum ClipFile {
    static let fileExtension = "skiclip"
    static let maxVideo = 500_000_000
    private static let magic = Data("SKCLIP1\n".utf8)
    private static let maxHeader = 65_536
    private static let chunk = 1 << 20

    struct Broken: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    static func write(_ header: ClipHeader, video: URL, to target: URL) throws {
        let head = try JSONEncoder().encode(header)
        var intro = magic
        let length = UInt32(head.count)
        for i in 0..<4 { intro.append(UInt8(truncatingIfNeeded: length >> UInt32(8 * i))) }
        intro.append(head)
        try intro.write(to: target)
        let input = try FileHandle(forReadingFrom: video), output = try FileHandle(forWritingTo: target)
        defer { try? input.close(); try? output.close() }
        try output.seekToEnd()
        while let part = try input.read(upToCount: chunk), !part.isEmpty { try output.write(contentsOf: part) }
    }

    /// Prüft einen Kopf von einem anderen Handy.
    static func check(_ header: ClipHeader) throws {
        guard header.v == 1 else { throw Broken(message: "Der Clip kommt aus einer neueren Version. Bitte Skitracker aktualisieren.") }
        // Die Kennung wird zum Ordnernamen
        let allowed = header.id.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 }
        guard allowed, (8...64).contains(header.id.utf8.count), header.duration > 0, header.duration < 3600, header.start.isFinite else {
            throw Broken(message: "Der Clip ist beschädigt.")
        }
    }

    /// Liest den Kopf und schreibt das Video nach `video`.
    static func read(_ source: URL, video: URL) throws -> ClipHeader {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        guard let start = try input.read(upToCount: magic.count + 4), start.count == magic.count + 4, start.prefix(magic.count) == magic else {
            throw Broken(message: "Das ist kein Clip aus Skitracker.")
        }
        let length = start.suffix(4).reversed().reduce(0) { $0 << 8 | Int($1) }
        guard (2...maxHeader).contains(length), let head = try input.read(upToCount: length), head.count == length else {
            throw Broken(message: "Der Clip ist beschädigt.")
        }
        guard let header = try? JSONDecoder().decode(ClipHeader.self, from: head) else { throw Broken(message: "Der Clip ist beschädigt.") }
        try check(header)
        try Data().write(to: video)
        let output = try FileHandle(forWritingTo: video)
        defer { try? output.close() }
        var size = 0
        while let part = try input.read(upToCount: chunk), !part.isEmpty {
            size += part.count
            guard size <= maxVideo else { throw Broken(message: "Der Clip ist zu groß.") }
            try output.write(contentsOf: part)
        }
        guard size > 0 else { throw Broken(message: "Im Clip fehlt das Video.") }
        return header
    }
}

/// Clip geht von selbst an die Person, die gefilmt wurde.
nonisolated struct ClipDelivery: Codable, Hashable, Sendable {
    /// Verbindung zu diesem Freund.
    var crewID: String
    /// Mitglied, das den Clip bekommt.
    var to: String
    var name: String
    var sent = false
    /// Warum es endgültig nicht geht; nil = unterwegs oder gesendet.
    var problem: String?

    var isWaiting: Bool { !sent && problem == nil }
}

/// Ein Clip auf diesem iPhone, mit allem, was dazu gespeichert ist.
nonisolated struct CoachEntry: Codable, Hashable, Identifiable, Sendable {
    var header: ClipHeader
    /// Von jemand anderem gefilmt und hier geöffnet.
    var received = false
    /// Feineinstellung von Hand, s: positiv = Messwerte später.
    var shift = 0.0
    var context: CoachContext?
    var data: RideData?
    var report: CoachReport?
    var analyzedAt: Double?
    /// „Stimmt das?“ je Punkt (Titel).
    var feedback: [String: Bool] = [:]
    /// Normales Video aus der Mediathek: keine Startzeit, also keine Messwerte. Optional, damit ältere `clip.json` lesbar bleiben.
    var plainVideo: Bool?
    /// An wen der Clip von selbst geschickt wird; nil = niemand gewählt (auch bei älteren `clip.json`).
    var delivery: ClipDelivery?
    /// Beginn der Aufnahme laut Videodatei, Sekunden seit 1970 (nur normales Video).
    var recordedAt: Double?
    /// Normales Video: Messwerte dazunehmen. Muss man selbst einschalten.
    var usesTracking: Bool?

    var isPlainVideo: Bool { plainVideo == true }
    /// Zu diesem Clip wird eine Abfahrt gesucht.
    var wantsRide: Bool { !isPlainVideo || (usesTracking == true && recordedAt != nil) }

    var id: String { header.id }

    /// Beginn des Videos auf der Uhr dieses iPhones.
    func startHere(clock: ClockOffset?) -> Double {
        if isPlainVideo { return (recordedAt ?? header.start) - shift }
        return (header.uncertainty != nil ? header.start - (clock?.offset ?? 0) : header.start) - shift
    }
}
