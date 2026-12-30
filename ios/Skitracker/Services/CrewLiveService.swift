import CryptoKit
import Foundation
import Observation

/// Eigenes Profilbild, wie es zu den Freunden geht: kleines JPEG und eine Kennung seines Inhalts.
nonisolated struct SharedPhoto: Equatable, Sendable {
    /// So groß darf das JPEG höchstens sein (`PHOTO_BLOB` in server/src/index.ts).
    static let maxBytes = 60_000
    static let side = 256
    let jpeg: Data
    let stamp: String

    init(jpeg: Data) {
        self.jpeg = jpeg
        stamp = Base64URL.encode(Data(SHA256.hash(data: jpeg).prefix(12)))
    }
}

/// Deine Freunde: einladen, annehmen, entfernen, eigene Position senden und ihre holen.
/// Gesendet wird nur, während ein Skitag läuft oder eine Ansicht mit Freunden offen ist (`tick`).
///
/// Jede Freundschaft ist auf dem Server eine eigene kleine Gruppe („crew“) mit eigenem Schlüssel. Aus der Zeit der Crews kann es
/// noch eine Gruppe mit mehreren geben: Darin sind alle miteinander befreundet, bis jemand eine Freundschaft beendet.
@Observable
final class CrewLiveService {
    enum Failure: LocalizedError, Equatable {
        case offline, inviteExpired, inviteFull, alreadyFriends, ownInvite, tooMany, gone, server

        var errorDescription: String? {
            switch self {
            case .offline: String(localized: "Kein Netz. Versuch es gleich noch einmal.")
            case .inviteExpired: String(localized: "Die Einladung ist abgelaufen oder wurde schon benutzt. Lass dir eine neue schicken.")
            case .inviteFull: String(localized: "Diese Einladung hat schon jemand anderes angenommen. Lass dir eine neue schicken.")
            case .alreadyFriends: String(localized: "Ihr seid schon befreundet.")
            case .ownInvite: String(localized: "Das ist deine eigene Einladung. Schick sie einem Freund.")
            case .tooMany: String(localized: "Mehr als \(CrewLiveService.maxFriends) Freunde gehen nicht. Entferne zuerst jemanden.")
            case .gone: String(localized: "Diese Verbindung gibt es nicht mehr.")
            case .server: String(localized: "Der Server antwortet gerade nicht richtig. Versuch es später noch einmal.")
            }
        }
    }

    nonisolated static let maxFriends = 20
    /// Eine Einladung gilt 24 Stunden (`INVITE_TTL` in server/src/crew.ts).
    nonisolated static let inviteTTL: TimeInterval = 24 * 3600
    /// So viele Einladungen dürfen gleichzeitig offen sein.
    nonisolated static let maxOpen = 8

    /// Einladung, die noch niemand angenommen hat.
    nonisolated struct OpenInvite: Codable, Equatable {
        /// nil = Gruppe von früher oder gerade angenommen: Den Code kennt diese App nicht.
        var code: String?
        var expires: Date
        /// Der Link ist schon bei jemandem; die nächste Person braucht einen eigenen.
        var shared = false
    }

    /// Verbindung zu einem Freund (oder zu mehreren aus einer früheren Crew).
    nonisolated struct Connection: Codable, Equatable {
        var membership: CrewMembership
        /// Alle darin, auch du selbst.
        var members: [CrewMember] = []
        var open: OpenInvite?
        /// Kennung des Profilbilds, das hier zuletzt hochgeladen wurde.
        var sentPhoto: String?
        /// Geladene Profilbilder: Stand je Mitglied.
        var photos: [String: Int] = [:]

        var others: [CrewMember] { members.filter { $0.id != membership.memberID } }
    }

    private(set) var connections: [Connection] = [] {
        didSet {
            var seen = Set<String>()
            let new = connections.flatMap(\.others).filter { seen.insert($0.person ?? $0.id).inserted }
            if new != friends {
                let had = hasFriends
                friends = new
                if had != hasFriends { onStateChanged?() }
            }
        }
    }
    /// Alle Freunde, jeder nur einmal, auch wenn ihr über zwei Wege verbunden seid.
    private(set) var friends: [CrewMember] = []
    var hasFriends: Bool { !friends.isEmpty }
    /// Bleibt auf diesem iPhone immer gleich und steht im verschlüsselten Profil. Daran erkennen Freunde, dass sie dich schon haben.
    @ObservationIgnored private(set) var person = ""
    /// Unsichtbar: eigene Position wird nicht gesendet und auf dem Server gelöscht.
    private(set) var isHidden = false { didSet { if isHidden != oldValue { onStateChanged?() } } }
    /// Die letzten Versuche sind gescheitert (Funkloch).
    private(set) var isOffline = false
    /// Pisten-Bewertungen der Freunde, je Mitglied.
    private(set) var friendRatings: [String: RatingBook] = [:]
    /// Zuletzt von dir gesetzter (oder aufgehobener) Treffpunkt.
    private(set) var myMeet: CrewMeetingPoint?
    /// Ein Freund hat auf den Sturz-Hinweis nicht geantwortet (einmal je Sturz).
    @ObservationIgnored var onFriendFall: ((CrewMember, Date) -> Void)?
    /// Nach jedem gelungenen Abgleich, mit der Zahl der wartenden Clips.
    @ObservationIgnored var onSynced: ((Int) -> Void)?
    @ObservationIgnored private var knownFalls: Set<String> = []
    /// Hinweis, der stehen bleibt (z. B. ihr seid schon befreundet).
    var notice: String?
    /// Aus einem Link geöffnete Einladung; die Ansicht fragt nach, bevor etwas geteilt wird.
    var pendingInvite: CrewInvite?
    /// Uhr für „vor 3 min“, läuft mit jedem Versuch weiter.
    private(set) var clock = Date.now

    /// Einladung ist auf dem Bildschirm.
    @ObservationIgnored var isInviting = false { didSet { if isInviting { tick() } } }
    /// Eine Ansicht mit Freunden ist offen und die App sichtbar.
    @ObservationIgnored var isWatching = false {
        didSet {
            guard isWatching != oldValue else { return }
            clock = now()
            if isWatching { startTicker() } else { ticker?.cancel(); ticker = nil }
        }
    }
    /// Erster Freund, keiner mehr oder (un)sichtbar geworden.
    @ObservationIgnored var onStateChanged: (() -> Void)?
    @ObservationIgnored var isRecording: () -> Bool = { false }
    @ObservationIgnored var profile: () -> CrewProfile = { CrewProfile(name: "?", color: "#3A5BF0") }
    /// Aktuelle Position oder nil, wenn es keine frische gibt. Nie aus einem Replay.
    @ObservationIgnored var currentPosition: () -> CrewPosition? = { nil }
    /// Eigene Bewertungen für die Freunde; nil = keine oder nicht geteilt.
    @ObservationIgnored var ownRatings: () -> RatingBook? = { nil }
    /// Eigenes Profilbild für die Freunde; nil = keins.
    @ObservationIgnored var ownPhoto: () -> SharedPhoto? = { nil }
    /// Zugang für eine neue Einladung (der Beispiel-Server gibt seine eigenen vor).
    @ObservationIgnored var found: () -> CrewMembership = { .founding() }

    @ObservationIgnored private let transport: any CrewTransport
    @ObservationIgnored private let file: URL?
    /// Bewertungen in eigener Datei: Sie ändern sich selten, der Rest mit jeder Position.
    @ObservationIgnored private let ratingsFile: URL?
    @ObservationIgnored private let photoFolder: URL?
    @ObservationIgnored private var ratingStates: [String: RatingState] = [:]
    @ObservationIgnored private var lastRatingsSync = Date.distantPast
    @ObservationIgnored private var ratingsUpload: Task<Void, Never>?
    @ObservationIgnored private let policy: CrewSyncPolicy
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var runs: [String: Run] = [:]
    /// Gründung oder Beitritt, dessen Antwort verloren ging: Der nächste Versuch nimmt dieselbe Kennung.
    @ObservationIgnored private var foundAttempt: CrewMembership?
    @ObservationIgnored private var joinAttempt: (code: String, membership: CrewMembership)?

    /// Was sich die App je Verbindung nur bis zum Beenden merkt.
    private final class Run {
        var lastAttempt = Date.distantPast
        var failures = 0
        var watched = false
        var syncing = false
        var syncAgain = false
        var sentProfile: CrewProfile?
        var syncingRatings = false
        /// Nach einem Fehler erst dann wieder von selbst versuchen.
        var retryRatingsAt = Date.distantPast
        var syncingPhotos = false
        var retryPhotosAt = Date.distantPast
    }

    private func run(_ m: CrewMembership) -> Run {
        if let r = runs[m.crewID] { return r }
        let r = Run()
        runs[m.crewID] = r
        return r
    }

    private struct Stored: Codable {
        var connections: [Connection]?
        var person: String?
        var isHidden: Bool
        var myMeet: CrewMeetingPoint?
        /// Bis 5.01 (Build 150): die eine Crew.
        var membership: CrewMembership?
        var members: [CrewMember]?
    }

    private struct RatingState: Codable {
        /// Zu dieser Verbindung gehört der Stand.
        var crewID: String?
        /// Stand je Mitglied beim letzten Abruf (auch der eigene).
        var versions: [String: Int] = [:]
        var friends: [String: RatingBook] = [:]
        /// Was zuletzt hochgeladen wurde.
        var sent: RatingBook?
        /// Nur ganz außen: die Stände aller Verbindungen. Fehlt in Dateien aus der Zeit der einen Crew.
        var all: [RatingState]?
    }

    init(directory: URL?, membership: CrewMembership? = nil, transport: any CrewTransport = HTTPCrewTransport(), policy: CrewSyncPolicy = .init(),
         now: @escaping () -> Date = { .now }) {
        file = directory?.appendingPathComponent("crew-live.json")
        ratingsFile = directory?.appendingPathComponent("crew-ratings.json")
        photoFolder = directory?.appendingPathComponent("friend-photos")
        self.transport = transport
        self.policy = policy
        self.now = now
        var stored = Stored(isHidden: false)
        if let file, let data = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(Stored.self, from: data) { stored = s }
        var loaded = stored.connections ?? []
        if let m = stored.membership ?? membership, !loaded.contains(where: { $0.membership == m }) {
            // Die frühere Crew: Wer darin war, ist ab jetzt ein Freund. War noch niemand da, bleibt sie einen Tag für verschickte Einladungen offen.
            let members = stored.members ?? []
            let alone = !members.contains { $0.id != m.memberID }
            loaded.insert(Connection(membership: m, members: members, open: alone ? OpenInvite(expires: now().addingTimeInterval(Self.inviteTTL)) : nil), at: 0)
        }
        var seen = Set<String>()
        connections = loaded
        friends = loaded.flatMap(\.others).filter { seen.insert($0.person ?? $0.id).inserted }
        person = stored.person ?? Base64URL.random(bytes: 16)
        isHidden = stored.isHidden
        myMeet = stored.myMeet
        if let ratingsFile, let data = try? Data(contentsOf: ratingsFile), let s = try? JSONDecoder().decode(RatingState.self, from: data) {
            for x in s.all ?? [s] {
                if let id = x.crewID, loaded.contains(where: { $0.membership.crewID == id }) { ratingStates[id] = x }
            }
            friendRatings = Self.merged(ratingStates)
        }
        if stored.person == nil || stored.membership != nil { save() }
    }

    /// Codes, die noch niemand benutzt hat.
    var openCodes: Set<String> { Set(connections.compactMap { $0.open?.code }) }

    private func connection(_ m: CrewMembership) -> Connection? { connections.first { $0.membership == m } }
    func membership(of friendID: String) -> CrewMembership? { connections.first { $0.others.contains { $0.id == friendID } }?.membership }
    /// Auch zu Mitgliedern, die in `friends` nur über eine andere Verbindung stehen.
    func name(of friendID: String) -> String? { connections.flatMap(\.others).first { $0.id == friendID }?.name }
    func photoVersion(_ friendID: String) -> Int? { connections.compactMap { $0.photos[friendID] }.first }

    // MARK: Treffpunkt

    /// Der gültige Treffpunkt, von dir oder einem Freund.
    var meetingPoint: CrewMeetingPoint? {
        hasFriends ? CrewMeetingPoint.current(mine: myMeet, friends: friends.compactMap(\.meet), now: clock) : nil
    }

    /// Wer den gültigen Treffpunkt gesetzt hat; nil = du.
    var meetingHost: CrewMember? {
        guard let m = meetingPoint, m != myMeet else { return nil }
        return friends.first { $0.meet == m }
    }

    func setMeetingPoint(_ point: GeoPoint, title: String, at time: Date?) {
        myMeet = CrewMeetingPoint(set: nextMeetStamp, point: point, title: title, at: time)
        save()
        syncNow()
    }

    /// Eigener Treffpunkt: für alle Freunde aufgehoben. Der eines Freunds verschwindet nur bei dir.
    func clearMeetingPoint() {
        myMeet = CrewMeetingPoint(set: nextMeetStamp, point: nil, title: "")
        save()
        syncNow()
    }

    /// Immer neuer als alle bekannten, auch wenn die Uhr eines Freundes vorgeht.
    private var nextMeetStamp: Date {
        let newest = friends.compactMap(\.meet?.t).max() ?? 0
        return Date(timeIntervalSince1970: max(now().timeIntervalSince1970, newest + 1))
    }

    // MARK: Freunde

    /// Einladung für genau eine Person. Ein Code, den noch niemand bekommen hat, wird wieder gezeigt.
    func makeInvite() async throws -> CrewInvite {
        for c in connections where c.others.isEmpty {
            if let open = c.open, let code = open.code, !open.shared, open.expires.timeIntervalSince(now()) > Self.inviteTTL / 2 {
                return CrewInvite(crewID: c.membership.crewID, key: c.membership.key, code: code)
            }
        }
        guard friends.count < Self.maxFriends else { throw Failure.tooMany }
        let m = foundAttempt ?? found()
        foundAttempt = m
        _ = try await request("PUT", "", m, body: ["profile": try sealedProfile(m), "pair": true])
        struct Reply: Decodable { var code: String }
        let reply = try decode(Reply.self, try await request("POST", "/invites", m, body: [:]))
        foundAttempt = nil
        connections.append(Connection(membership: m, open: OpenInvite(code: reply.code, expires: now().addingTimeInterval(Self.inviteTTL))))
        notice = nil
        save()
        // Viele nie angenommene Einladungen: die ältesten zurückziehen
        for c in connections.filter({ $0.open != nil && $0.others.isEmpty }).dropLast(Self.maxOpen) { Task { await quietlyLeave(c.membership) } }
        return CrewInvite(crewID: m.crewID, key: m.key, code: reply.code)
    }

    /// Der Link wurde verschickt: Beim nächsten Mal gibt es einen neuen.
    func inviteShared(_ code: String) {
        guard let i = connections.firstIndex(where: { $0.open?.code == code }) else { return }
        connections[i].open?.shared = true
        save()
    }

    /// Einladung annehmen. Ist die Person schon ein Freund, bleibt alles, wie es war.
    func join(_ invite: CrewInvite) async throws {
        if let known = knownInvite(invite) { throw known }
        guard friends.count < Self.maxFriends else { throw Failure.tooMany }
        let m = joinAttempt?.code == invite.code ? joinAttempt!.membership : .joining(invite)
        joinAttempt = (invite.code, m)
        _ = try await request("POST", "/join", m, body: ["code": invite.code, "profile": try sealedProfile(m)])
        joinAttempt = nil
        if connection(m) == nil { connections.append(Connection(membership: m, open: OpenInvite(expires: now().addingTimeInterval(Self.inviteTTL)))) }
        notice = nil
        save()
        await sync(m)
        let people = Set(connection(m)?.others.compactMap(\.person) ?? [])
        func knows(_ c: Connection?) -> Bool { c?.others.contains { $0.person.map(people.contains) ?? false } ?? false }
        let before = connections.filter { $0.membership != m && knows($0) }.map(\.membership)
        guard !before.isEmpty else { return }
        // Vielleicht hat die andere Seite die alte Freundschaft gerade beendet: erst nachsehen
        for old in before { await sync(old) }
        if before.contains(where: { knows(connection($0)) }) {
            await quietlyLeave(m)
            throw Failure.alreadyFriends
        }
    }

    /// Freundschaft beenden, für beide Seiten.
    func remove(_ friend: CrewMember) async throws {
        func isFriend(_ x: CrewMember) -> Bool { x.id == friend.id || (x.person != nil && x.person == friend.person) }
        for c in connections {
            let gone = c.others.filter { isFriend($0) }, m = c.membership
            guard !gone.isEmpty else { continue }
            let all = gone.count == c.others.count
            do {
                if all {
                    _ = try await request("DELETE", "/members/\(m.memberID)", m, body: nil)
                } else {
                    for f in gone { _ = try await request("DELETE", "/friends/\(f.id)", m, body: nil) }
                }
            } catch Failure.gone {}
            if all { forget(m) } else { change(m) { $0.members.removeAll { $0.id != m.memberID && isFriend($0) } } }
        }
        dropStale()
        save()
    }

    func setHidden(_ hidden: Bool) {
        isHidden = hidden
        save()
        syncNow()
    }

    /// Name, Farbe, Bild oder eigene Werte geändert.
    func profileChanged() { if isWatching { syncNow() } }

    /// Link aus einer Nachricht, dem Browser oder von der Kamera.
    @discardableResult
    func open(_ text: String) -> Bool {
        guard let invite = CrewInvite(text: text) else { return false }
        if let known = knownInvite(invite) {
            notice = known.errorDescription
        } else {
            notice = nil
            pendingInvite = invite
        }
        return true
    }

    private func knownInvite(_ invite: CrewInvite) -> Failure? {
        guard let c = connections.first(where: { $0.membership.crewID == invite.crewID }) else { return nil }
        return c.others.isEmpty ? .ownInvite : .alreadyFriends
    }

    // MARK: Abgleich

    /// Bei jedem Standort der Aufzeichnung und, solange eine Karte offen ist, alle paar Sekunden: gleicht ab, wenn es Zeit ist.
    func tick() {
        guard !connections.isEmpty, isWatching || isInviting || isRecording() else { return }
        let time = now()
        func late(_ c: Connection) -> Double {
            let r = run(c.membership)
            // Offene Einladungen eilen nur, solange sie auf dem Bildschirm sind
            let waiting = c.others.isEmpty
            return time.timeIntervalSince(r.lastAttempt)
                / policy.interval(watching: isWatching && !waiting, watched: r.watched && !waiting, inviting: isInviting && waiting, failures: r.failures)
        }
        let idle = connections.filter { !run($0.membership).syncing }
        guard idle.contains(where: { late($0) >= 1 }) else { return }
        // Was bald dran ist, gleich mit: Ein Funkkontakt für alle spart Akku
        for c in idle where late(c) >= 0.75 { Task { await sync(c.membership) } }
    }

    private func startTicker() {
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func syncNow() {
        for c in connections {
            let r = run(c.membership)
            if r.syncing { r.syncAgain = true } else { Task { await sync(c.membership) } }
        }
    }

    /// Gleicht mit allen Freunden ab.
    func sync() async {
        let tasks = connections.map { c in Task { await sync(c.membership) } }
        for t in tasks { await t.value }
    }

    private func sync(_ m: CrewMembership) async {
        guard let start = connection(m), let seal = CrewSeal(membership: m) else { return }
        let r = run(m)
        guard !r.syncing else { return }
        if let open = start.open, start.others.isEmpty, now() > open.expires { return await quietlyLeave(m) }   // nie angenommen
        r.syncing = true
        r.lastAttempt = now()
        defer {
            r.syncing = false
            clock = now()
            isOffline = !connections.isEmpty && connections.allSatisfy { run($0.membership).failures >= 2 }
            if r.syncAgain { r.syncAgain = false; Task { await sync(m) } }
        }
        do {
            var body: [String: Any] = ["watching": isWatching]
            if isHidden {
                body["position"] = NSNull()
            } else if !start.others.isEmpty, let p = currentPosition() {   // solange niemand da ist, braucht auch niemand die Position
                body["position"] = try seal.seal(p, kind: .position, member: m.memberID)
            }
            let profile = ownProfile(meet: myMeet)
            if profile != r.sentProfile { body["profile"] = try seal.seal(profile, kind: .profile, member: m.memberID) }

            let data = try await request("POST", "/sync", m, body: body)
            guard let old = connection(m) else { return }   // inzwischen beendet
            let reply = try decode(SyncReply.self, data)
            r.sentProfile = profile
            r.watched = reply.watched
            r.failures = 0
            var new = old
            new.members = reply.members.map { $0.member(seal: seal, now: now(), old: old.members) }
            let alone = new.others.isEmpty
            if alone, old.open == nil || (old.open?.code != nil && reply.invites == 0) {
                // Die andere Seite hat die Freundschaft beendet, oder jemand hat den Code benutzt und war schon ein Freund
                return await quietlyLeave(m)
            }
            if !alone, old.others.isEmpty { r.syncAgain = true }   // neuer Freund: gleich die Position hinterher
            if !alone { new.open = nil }
            if new != old { change(m) { $0 = new }; dropStale(); save() }
            reportFalls()
            onSynced?(reply.clips ?? 0)
            guard !alone else { return }
            // Bewertungen und Bilder nur holen, wenn sich etwas geändert hat und jemand hinschaut; eigene gehen auch aus der Tasche weg.
            let rated = ratingStates[m.crewID]
            let versions = Dictionary(reply.members.compactMap { x in x.ratings.map { (x.id, $0) } }) { $1 }
            if (isWatching && versions != rated?.versions ?? [:]) || ownRatings() != rated?.sent, now() >= r.retryRatingsAt {
                Task { await syncRatings(m) }
            }
            let photos = Dictionary(reply.members.filter { $0.id != m.memberID }.compactMap { x in x.photo.map { (x.id, $0) } }) { $1 }
            if (isWatching && photos != new.photos) || ownPhoto()?.stamp != new.sentPhoto, now() >= r.retryPhotosAt {
                Task { await syncPhotos(m, wanted: photos) }
            }
        } catch Failure.gone {
            forget(m)
            save()
        } catch {
            r.failures += 1
        }
    }

    private func reportFalls() {
        for f in friends {
            guard let t = f.fallTime(at: now()) else { continue }
            if knownFalls.insert("\(f.person ?? f.id)|\(t.timeIntervalSince1970)").inserted { onFriendFall?(f, t) }
        }
    }

    private struct SyncReply: Decodable {
        struct Member: Decodable {
            var id: String
            var profile: String
            var position: String?
            var age: Double?
            /// Stand der Bewertungen; fehlt bei keinen.
            var ratings: Int?
            /// Stand des Profilbilds; fehlt bei keinem.
            var photo: Int?

            func member(seal: CrewSeal, now: Date, old: [CrewMember]) -> CrewMember {
                let p = seal.open(CrewProfile.self, profile, kind: .profile, member: id)
                let known = old.first { $0.id == id }
                let position = position.flatMap { seal.open(CrewPosition.self, $0, kind: .position, member: id) }
                // Gleiche Position: Zeitpunkt behalten, sonst zittert er mit jeder Rundung
                let same = position != nil && position == known?.position
                return CrewMember(id: id, name: p?.name ?? known?.name ?? "?", color: p?.color ?? known?.color ?? "#7A5CFF",
                                  position: position,
                                  updated: position == nil ? nil : same ? known?.updated : age.map { now.addingTimeInterval(-$0) },
                                  meet: p == nil ? known?.meet : p?.meet, stats: p == nil ? known?.stats : p?.stats,
                                  person: p?.pid ?? known?.person)
            }
        }
        var watched: Bool
        var members: [Member]
        /// So viele Clips warten auf dieses iPhone; fehlt beim alten Server.
        var clips: Int?
        /// Offene Einladungen; fehlt beim alten Server.
        var invites: Int?
    }

    // MARK: Bewertungen

    /// Eigene Bewertung geändert: gleich hochladen, aber mehrere Tipps hintereinander zusammen.
    func ratingsChanged() {
        guard hasFriends else { return }
        ratingsUpload?.cancel()
        ratingsUpload = Task {
            try? await Task.sleep(for: .seconds(1.5))
            // Eigener Auftrag: Der nächste Tipp darf eine laufende Anfrage nicht abbrechen
            if !Task.isCancelled { Task { await syncRatings() } }
        }
    }

    /// Eine Ansicht zeigt Bewertungen: höchstens jede Minute nachsehen. Schickt keine Position.
    func refreshRatings() async {
        guard now().timeIntervalSince(lastRatingsSync) >= 60 else { return }
        await syncRatings(onlyDue: true)
    }

    /// Schickt die eigenen Bewertungen, wenn sie sich geändert haben, und holt die der anderen.
    func syncRatings(onlyDue: Bool = false) async {
        lastRatingsSync = now()
        let tasks = connections.filter { !$0.others.isEmpty && (!onlyDue || now() >= run($0.membership).retryRatingsAt) }
            .map { c in Task { await syncRatings(c.membership) } }
        for t in tasks { await t.value }
    }

    private func syncRatings(_ m: CrewMembership) async {
        let r = run(m)
        guard !r.syncingRatings, let seal = CrewSeal(membership: m) else { return }
        r.syncingRatings = true
        defer { r.syncingRatings = false }
        do {
            var own: RatingBook?
            repeat {   // Während der Anfrage kann noch eine Bewertung dazugekommen sein
                own = ownRatings()
                var body: [String: Any] = [:]
                if own != ratingStates[m.crewID]?.sent { body["ratings"] = try own.map { try seal.seal($0, kind: .ratings, member: m.memberID) } ?? NSNull() }
                let data = try await request("POST", "/ratings", m, body: body)
                guard connection(m) != nil else { return }
                let reply = try decode(RatingsReply.self, data)
                var state = RatingState(crewID: m.crewID)
                for x in reply.members {
                    state.versions[x.id] = x.version
                    if x.id != m.memberID { state.friends[x.id] = seal.open(RatingBook.self, x.ratings, kind: .ratings, member: x.id) }
                }
                // Kennt der Server die eigenen nicht (mehr), gehen sie beim nächsten Mal neu hin
                state.sent = state.versions[m.memberID] == nil ? nil : own
                ratingStates[m.crewID] = state
                publishRatings()
            } while ownRatings() != own
            r.retryRatingsAt = .distantPast
        } catch {
            // Eine beendete Freundschaft merkt der normale Abgleich; hier später noch einmal versuchen.
            r.retryRatingsAt = now().addingTimeInterval(60)
        }
    }

    private struct RatingsReply: Decodable {
        struct Member: Decodable {
            var id: String
            var ratings: String
            var version: Int
        }
        var members: [Member]
    }

    private static func merged(_ states: [String: RatingState]) -> [String: RatingBook] {
        states.values.reduce(into: [:]) { $0.merge($1.friends) { $1 } }
    }

    private func publishRatings() {
        let new = Self.merged(ratingStates)
        if new != friendRatings { friendRatings = new }
        if let ratingsFile { write(RatingState(all: Array(ratingStates.values)), to: ratingsFile) }
    }

    // MARK: Profilbilder

    /// Geladenes Profilbild eines Freunds.
    func photoFile(_ friendID: String) -> URL? {
        guard friendID.wholeMatch(of: /[A-Za-z0-9_-]{22}/) != nil else { return nil }
        return photoFolder?.appendingPathComponent("\(friendID).jpg")
    }

    /// `wanted`: Stand der Bilder auf dem Server.
    private func syncPhotos(_ m: CrewMembership, wanted: [String: Int]) async {
        let r = run(m)
        guard !r.syncingPhotos, let seal = CrewSeal(membership: m) else { return }
        r.syncingPhotos = true
        defer { r.syncingPhotos = false; save() }
        do {
            let own = ownPhoto()
            if own?.stamp != connection(m)?.sentPhoto {
                let blob = try own.map { Base64URL.encode(try seal.sealData($0.jpeg, kind: "photo", member: m.memberID)) }
                _ = try await request("POST", "/photos", m, body: ["photo": blob as Any? ?? NSNull()])
                change(m) { $0.sentPhoto = own?.stamp }
            }
            guard isWatching, let have = connection(m)?.photos else { return }
            for id in have.keys where wanted[id] == nil {
                if let file = photoFile(id) { try? FileManager.default.removeItem(at: file) }
                change(m) { $0.photos[id] = nil }
            }
            struct Reply: Decodable { var photo: String }
            for (id, version) in wanted where have[id] != version {
                guard let file = photoFile(id) else { continue }
                let reply = try decode(Reply.self, try await request("GET", "/photos/\(id)", m, body: nil))
                if let jpeg = Base64URL.decode(reply.photo).flatMap({ seal.openData($0, kind: "photo", member: id) }) { writeData(jpeg, to: file) }
                // Auch ein unlesbares Bild merken, sonst käme es alle 15 s wieder
                change(m) { $0.photos[id] = version }
            }
        } catch {
            r.retryPhotosAt = now().addingTimeInterval(120)
        }
    }

    // MARK: Intern

    private func ownProfile(meet: CrewMeetingPoint? = nil) -> CrewProfile {
        var p = profile()
        p.pid = person
        p.meet = meet
        return p
    }

    private func sealedProfile(_ m: CrewMembership) throws -> String {
        guard let seal = CrewSeal(membership: m) else { throw Failure.server }
        return try seal.seal(ownProfile(), kind: .profile, member: m.memberID)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw Failure.server }
    }

    private func request(_ method: String, _ path: String, _ m: CrewMembership, body: [String: Any]?) async throws -> Data {
        let data = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        let reply: (status: Int, data: Data)
        do {
            reply = try await transport.send(method, "v1/crews/\(m.crewID)\(path)", authorization: m.authorization, body: data)
        } catch {
            throw Failure.offline
        }
        if (200..<300).contains(reply.status) { return reply.data }
        struct Problem: Decodable { var error: String }
        // Nur eindeutige Antworten des eigenen Servers zählen, nicht z. B. die Anmeldeseite eines Hotel-WLANs
        switch (try? JSONDecoder().decode(Problem.self, from: reply.data))?.error {
        case "not_a_member", "crew_not_found": throw Failure.gone
        case "invite_expired": throw Failure.inviteExpired
        case "crew_full": throw Failure.inviteFull
        default: throw Failure.server
        }
    }

    private func change(_ m: CrewMembership, _ body: (inout Connection) -> Void) {
        guard let i = connections.firstIndex(where: { $0.membership == m }) else { return }
        body(&connections[i])
    }

    /// Hier vergessen und auf dem Server austragen. Klappt das nicht, räumt er nach einem Jahr selbst auf.
    private func quietlyLeave(_ m: CrewMembership) async {
        forget(m)
        save()
        _ = try? await request("DELETE", "/members/\(m.memberID)", m, body: nil)
    }

    private func forget(_ m: CrewMembership) {
        connections.removeAll { $0.membership == m }
        runs[m.crewID] = nil
        dropStale()
    }

    /// Bewertungen und Bilder von Leuten, die keine Freunde mehr sind.
    private func dropStale() {
        let ids = Set(connections.flatMap(\.others).map(\.id)), crews = Set(connections.map(\.membership.crewID))
        if ratingStates.contains(where: { id, s in !crews.contains(id) || s.friends.keys.contains { !ids.contains($0) } }) {
            ratingStates = ratingStates.filter { crews.contains($0.key) }.mapValues {
                var s = $0
                s.friends = s.friends.filter { ids.contains($0.key) }
                s.versions = s.versions.filter { ids.contains($0.key) }
                return s
            }
            publishRatings()
        }
        guard let photoFolder else { return }
        for file in (try? FileManager.default.contentsOfDirectory(at: photoFolder, includingPropertiesForKeys: nil)) ?? []
        where !ids.contains(file.deletingPathExtension().lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func save() {
        guard let file else { return }
        write(Stored(connections: connections, person: person, isHidden: isHidden, myMeet: myMeet), to: file)
    }

    private func write(_ value: some Encodable, to file: URL) {
        if let data = try? JSONEncoder().encode(value) { writeData(data, to: file) }
    }

    private func writeData(_ data: Data, to file: URL) {
        var file = file
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Lesbar ab dem ersten Entsperren: Im Hintergrund ist das iPhone meist gesperrt.
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        // Der Zugang gehört zu diesem iPhone, nicht in ein iCloud- oder Computer-Backup
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? file.setResourceValues(values)
    }
}
