import CryptoKit
import Foundation

/// Freunde, die ihre Position teilen (Gregs Entscheidung vom 22.12.2026). Auf dem Server und in den Typnamen heißt eine
/// Verbindung weiter „Crew“, in der App gibt es nur Freunde (Gregs Wunsch vom 30.12.2026). Alles, was der
/// Server bekommt, ist hier schon verschlüsselt. Format und Ablauf: `docs/formats.md`, `docs/features/live-crew.md`.
nonisolated enum CrewServer {
    /// Adresse des eigenen Servers (`server/`, Cloudflare).
    static let url = URL(string: "https://skitracker-crew.skitracker-crew-server.workers.dev")!
}

/// Base64url ohne Auffüllzeichen, wie im Link und auf dem Server.
nonisolated enum Base64URL {
    static func encode(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func decode(_ text: String) -> Data? {
        var s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        s += String(repeating: "=", count: (4 - s.count % 4) % 4)
        return Data(base64Encoded: s)
    }

    static func random(bytes: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        return encode(Data((0..<bytes).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }
}

/// Mitgliedschaft dieses iPhones: ersetzt das Konto. Bleibt nur auf dem Gerät.
nonisolated struct CrewMembership: Codable, Equatable, Sendable {
    var crewID: String
    /// Gemeinsamer Schlüssel (AES-256). Kennt nur, wer eingeladen wurde, nie der Server.
    var key: String
    var memberID: String
    /// Beweist dem Server, dass dieses iPhone das Mitglied ist.
    var secret: String

    static func founding() -> CrewMembership {
        CrewMembership(crewID: Base64URL.random(bytes: 16), key: Base64URL.random(bytes: 32),
                       memberID: Base64URL.random(bytes: 16), secret: Base64URL.random(bytes: 32))
    }

    static func joining(_ invite: CrewInvite) -> CrewMembership {
        CrewMembership(crewID: invite.crewID, key: invite.key,
                       memberID: Base64URL.random(bytes: 16), secret: Base64URL.random(bytes: 32))
    }

    var authorization: String { "Bearer \(memberID).\(secret)" }
}

/// Einladung im Link oder QR-Code: `https://<server>/j#1.<crew>.<schlüssel>.<code>`.
nonisolated struct CrewInvite: Equatable, Sendable, Identifiable {
    var crewID: String
    var key: String
    /// Gilt 24 Stunden und nur einmal.
    var code: String
    var id: String { code }

    init(crewID: String, key: String, code: String) {
        self.crewID = crewID; self.key = key; self.code = code
    }

    /// Findet die Einladung in einem Link oder in einer ganzen Nachricht.
    init?(text: String) {
        guard let m = text.firstMatch(of: /(?:^|[^\w.-])1\.([\w-]{22})\.([\w-]{43})\.([\w-]{22})(?![\w-])/.asciiOnlyWordCharacters()),
              Base64URL.decode(String(m.2))?.count == 32 else { return nil }
        self.init(crewID: String(m.1), key: String(m.2), code: String(m.3))
    }

    func link(server: URL = CrewServer.url) -> URL {
        URL(string: server.absoluteString + "/j#1.\(crewID).\(key).\(code)")!
    }
}

/// Name, Farbe und Werte eines Mitglieds.
nonisolated struct CrewProfile: Codable, Equatable, Sendable {
    static let maxName = 40
    /// Ein Familien-Emoji braucht 25 Byte; das ganze verschlüsselte Profil darf beim Server nur 1400 Zeichen haben.
    static let maxNameBytes = 160
    var name: String
    var color: String
    /// Von diesem Mitglied gesetzter Treffpunkt.
    var meet: CrewMeetingPoint?
    /// Winter- und Tageswerte (seit iOS 4.3); nil = nicht geteilt oder ältere Version.
    var stats: CrewStats?
    /// Bleibt je Handy gleich: Daran erkennt ein Freund, dass er dich schon hat. Fehlt in älteren Versionen.
    var pid: String?

    init(name: String, color: String, meet: CrewMeetingPoint? = nil, stats: CrewStats? = nil, pid: String? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var name = trimmed.prefix(Self.maxName)
        while name.utf8.count > Self.maxNameBytes { name.removeLast() }
        self.name = name.isEmpty ? "?" : String(name)
        self.color = color
        self.meet = meet
        self.stats = stats
        self.pid = pid.flatMap { (1...22).contains($0.count) ? $0 : nil }
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try c.decode(String.self, forKey: .name),
                  color: try c.decodeIfPresent(String.self, forKey: .color) ?? "#3A5BF0",
                  meet: (try? c.decodeIfPresent(CrewMeetingPoint.self, forKey: .meet)) ?? nil,
                  stats: (try? c.decodeIfPresent(CrewStats.self, forKey: .stats)) ?? nil,
                  pid: (try? c.decodeIfPresent(String.self, forKey: .pid)) ?? nil)
    }
}

/// Treffpunkt. Steckt verschlüsselt im Profil dessen, der ihn gesetzt hat; der Server merkt nichts davon.
nonisolated struct CrewMeetingPoint: Codable, Equatable, Sendable {
    static let maxTitle = 40
    /// Wann gesetzt, s seit 1970. Der neueste gilt.
    var t: Double
    /// Ort; fehlt er, ist der Treffpunkt aufgehoben.
    var lat: Double?
    var lon: Double?
    var title: String
    /// Ausgemachte Uhrzeit, s seit 1970.
    var at: Double?

    /// So lange bleibt ein Treffpunkt stehen, wenn ihn niemand aufhebt.
    static let maxAge: TimeInterval = 10 * 3600

    init(set now: Date, point: GeoPoint?, title: String, at: Date? = nil) {
        t = now.timeIntervalSince1970.rounded()
        lat = point.map { ($0.latitude * 1e5).rounded() / 1e5 }
        lon = point.map { ($0.longitude * 1e5).rounded() / 1e5 }
        var title = title.prefix(Self.maxTitle)
        while title.utf8.count > CrewProfile.maxNameBytes { title.removeLast() }
        self.title = String(title)
        self.at = at?.timeIntervalSince1970.rounded()
    }

    var point: GeoPoint? {
        guard let lat, let lon, (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return GeoPoint(latitude: lat, longitude: lon)
    }
    var time: Date? { at.map(Date.init(timeIntervalSince1970:)) }

    /// Der neueste gültige Treffpunkt aus deinem und denen deiner Freunde. Hast du deinen danach aufgehoben (`mine` ohne Ort),
    /// bleiben die älteren bei dir weg; was ein Freund aufhebt, gilt nur für seinen eigenen.
    static func current(mine: CrewMeetingPoint?, friends: [CrewMeetingPoint], now: Date) -> CrewMeetingPoint? {
        let all = friends + [mine].compactMap { $0 }
        guard let newest = all.filter({ $0.point != nil }).max(by: { $0.t < $1.t }) else { return nil }
        if let mine, mine.point == nil, newest.t <= mine.t { return nil }
        let start = max(newest.t, newest.at ?? 0)
        return now.timeIntervalSince1970 - start < maxAge ? newest : nil
    }
}

/// Eine geteilte Position.
nonisolated struct CrewPosition: Codable, Equatable, Sendable {
    enum Activity: String, Codable, Sendable { case run, lift, idle }

    /// Zeitpunkt der Messung, s seit 1970.
    var t: Double
    var lat: Double
    var lon: Double
    /// m/s
    var speed: Double
    var activity: Activity
    /// Unbeantworteter Sturz-Hinweis: Zeitpunkt, s seit 1970. Fehlt im Normalfall.
    var fall: Double?

    init(time: Date, point: GeoPoint, speed: Double, activity: Activity, fall: Date? = nil) {
        self.fall = fall?.timeIntervalSince1970.rounded()
        t = time.timeIntervalSince1970.rounded()
        lat = (point.latitude * 1e5).rounded() / 1e5
        lon = (point.longitude * 1e5).rounded() / 1e5
        self.speed = (max(0, speed) * 10).rounded() / 10
        self.activity = activity
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        t = try c.decode(Double.self, forKey: .t)
        lat = try c.decode(Double.self, forKey: .lat)
        lon = try c.decode(Double.self, forKey: .lon)
        speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? 0
        activity = (try? c.decode(Activity.self, forKey: .activity)) ?? .idle
        fall = (try? c.decodeIfPresent(Double.self, forKey: .fall)) ?? nil
        guard (-90...90).contains(lat), (-180...180).contains(lon) else {
            throw DecodingError.dataCorruptedError(forKey: .lat, in: c, debugDescription: "Koordinate")
        }
    }

    var point: GeoPoint { GeoPoint(latitude: lat, longitude: lon) }
}

/// Ver- und Entschlüsseln: AES-256-GCM, Ergebnis `base64url(Nonce 12 | Text | Prüfsumme 16)`.
/// Crew, Mitglied und Art sind mit eingerechnet, der Server kann also nichts unbemerkt vertauschen.
nonisolated struct CrewSeal: Sendable {
    enum Kind: String, Sendable { case profile, position, ratings }

    private let key: SymmetricKey
    private let crewID: String

    init?(membership: CrewMembership) {
        guard let raw = Base64URL.decode(membership.key), raw.count == 32 else { return nil }
        key = SymmetricKey(data: raw)
        crewID = membership.crewID
    }

    private func context(_ kind: String, _ member: String) -> Data {
        Data("skitracker-crew-1|\(crewID)|\(member)|\(kind)".utf8)
    }

    /// Nonce, verschlüsselte Bytes, Prüfsumme.
    func sealData(_ data: Data, kind: String, member: String) throws -> Data {
        try AES.GCM.seal(data, using: key, authenticating: context(kind, member)).combined!   // mit Standard-Nonce immer vorhanden
    }

    func openData(_ data: Data, kind: String, member: String) -> Data? {
        guard let box = try? AES.GCM.SealedBox(combined: data) else { return nil }
        return try? AES.GCM.open(box, using: key, authenticating: context(kind, member))
    }

    func seal<T: Encodable>(_ value: T, kind: Kind, member: String) throws -> String {
        Base64URL.encode(try sealData(JSONEncoder().encode(value), kind: kind.rawValue, member: member))
    }

    func open<T: Decodable>(_ type: T.Type, _ blob: String, kind: Kind, member: String) -> T? {
        guard let data = Base64URL.decode(blob), let plain = openData(data, kind: kind.rawValue, member: member) else { return nil }
        return try? JSONDecoder().decode(type, from: plain)
    }
}

/// Ein Freund (oder du selbst), wie ihn die App anzeigt.
nonisolated struct CrewMember: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var color: String
    var position: CrewPosition?
    /// Wann die Position beim Server ankam (in der Uhr dieses iPhones).
    var updated: Date?
    var meet: CrewMeetingPoint?
    var stats: CrewStats?
    /// Gleich über alle Verbindungen zu dieser Person (`CrewProfile.pid`); nil bei älteren Versionen.
    var person: String?

    /// Bis zu diesem Alter gilt eine Position als live (gesendet wird mindestens jede Minute).
    static let liveAge: TimeInterval = 100
    static let maxAge: TimeInterval = 24 * 3600

    var initial: String { name.first.map { String($0).uppercased() } ?? "?" }

    func age(at now: Date) -> TimeInterval? { updated.map { max(0, now.timeIntervalSince($0)) } }
    func isLive(at now: Date) -> Bool { position != nil && (age(at: now) ?? .infinity) <= Self.liveAge }
    /// Sturz, auf dessen „Alles in Ordnung?“ niemand geantwortet hat; alte Meldungen zählen nicht mehr.
    func fallTime(at now: Date) -> Date? {
        guard let t = position?.fall, let age = age(at: now), age < 3600 else { return nil }
        return Date(timeIntervalSince1970: t)
    }
    /// Auch ohne Netz nie älter als einen Tag anzeigen.
    func shownPosition(at now: Date) -> CrewPosition? { (age(at: now) ?? .infinity) < Self.maxAge ? position : nil }
}

/// Wann gesendet und abgerufen wird. Selten, wenn niemand zuschaut (Akku, Gratis-Limit des Servers).
nonisolated struct CrewSyncPolicy: Sendable {
    /// Jemand hat die Karte offen (ich oder ein Freund).
    var liveInterval: TimeInterval = 15
    var quietInterval: TimeInterval = 60
    /// Einladung ist auf dem Bildschirm: neue Mitglieder sofort zeigen.
    var inviteInterval: TimeInterval = 4
    var maxInterval: TimeInterval = 300

    func interval(watching: Bool, watched: Bool, inviting: Bool, failures: Int) -> TimeInterval {
        let base = inviting ? inviteInterval : watching || watched ? liveInterval : quietInterval
        // Kein Netz am Berg: immer seltener versuchen, mit offener Karte aber höchstens eine Minute warten
        return min(base * pow(2, Double(min(failures, 6))), watching || inviting ? quietInterval : maxInterval)
    }
}

/// Netzwerk zum Server (im Test ersetzbar).
nonisolated protocol CrewTransport: Sendable {
    func send(_ method: String, _ path: String, authorization: String, body: Data?) async throws -> (status: Int, data: Data)
}
