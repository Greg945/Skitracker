import Foundation
import Observation

/// Live-Positionen deiner Crew: gründen, einladen, beitreten, eigene Position senden und die der anderen holen.
/// Gesendet wird nur, während ein Skitag läuft oder eine Ansicht mit Freunden offen ist (`tick`).
@Observable
final class CrewLiveService {
    enum Failure: LocalizedError, Equatable {
        case offline, inviteExpired, crewFull, notMember, server

        var errorDescription: String? {
            switch self {
            case .offline: String(localized: "Kein Netz. Versuch es gleich noch einmal.")
            case .inviteExpired: String(localized: "Die Einladung ist abgelaufen oder wurde schon benutzt. Lass dir eine neue schicken.")
            case .crewFull: String(localized: "Diese Crew ist voll.")
            case .notMember: String(localized: "Du bist nicht mehr in dieser Crew.")
            case .server: String(localized: "Der Crew-Server antwortet gerade nicht richtig. Versuch es später noch einmal.")
            }
        }
    }

    private(set) var membership: CrewMembership? { didSet { if membership != oldValue { onStateChanged?() } } }
    /// Alle Mitglieder, auch du selbst, in der Reihenfolge des Beitritts.
    private(set) var members: [CrewMember] = []
    /// Unsichtbar: eigene Position wird nicht gesendet und auf dem Server gelöscht.
    private(set) var isHidden = false { didSet { if isHidden != oldValue { onStateChanged?() } } }
    /// Letzter erfolgreicher Abgleich.
    private(set) var lastSync: Date?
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
    /// Hinweis, der stehen bleibt (z. B. aus der Crew entfernt).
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
    /// Beigetreten, verlassen oder (un)sichtbar geworden.
    @ObservationIgnored var onStateChanged: (() -> Void)?
    @ObservationIgnored var isRecording: () -> Bool = { false }
    @ObservationIgnored var profile: () -> CrewProfile = { CrewProfile(name: "?", color: "#3A5BF0") }
    /// Aktuelle Position oder nil, wenn es keine frische gibt. Nie aus einem Replay.
    @ObservationIgnored var currentPosition: () -> CrewPosition? = { nil }

    /// Eigene Bewertungen für die Crew; nil = keine oder nicht geteilt.
    @ObservationIgnored var ownRatings: () -> RatingBook? = { nil }

    @ObservationIgnored private let transport: any CrewTransport
    @ObservationIgnored private let file: URL?
    /// Bewertungen in eigener Datei: Sie ändern sich selten, der Rest mit jeder Position.
    @ObservationIgnored private let ratingsFile: URL?
    @ObservationIgnored private var ratingState = RatingState()
    @ObservationIgnored private var syncingRatings = false
    @ObservationIgnored private var lastRatingsSync = Date.distantPast
    /// Nach einem Fehler erst dann wieder von selbst versuchen.
    @ObservationIgnored private var retryRatingsAt = Date.distantPast
    @ObservationIgnored private var ratingsUpload: Task<Void, Never>?
    @ObservationIgnored private let policy: CrewSyncPolicy
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var lastAttempt = Date.distantPast
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var watched = false
    @ObservationIgnored private var syncing = false
    @ObservationIgnored private var syncAgain = false
    @ObservationIgnored private var sentProfile: CrewProfile?
    /// Beitritt, dessen Antwort verloren ging: Der nächste Versuch nimmt dieselbe Kennung.
    @ObservationIgnored private var joinAttempt: (code: String, membership: CrewMembership)?

    private struct Stored: Codable {
        var membership: CrewMembership?
        var members: [CrewMember]
        var isHidden: Bool
        var myMeet: CrewMeetingPoint?
    }

    private struct RatingState: Codable {
        /// Zu dieser Crew gehört der Stand.
        var crewID: String?
        /// Stand je Mitglied beim letzten Abruf (auch der eigene).
        var versions: [String: Int] = [:]
        var friends: [String: RatingBook] = [:]
        /// Was zuletzt hochgeladen wurde.
        var sent: RatingBook?
    }

    init(directory: URL?, membership: CrewMembership? = nil, transport: any CrewTransport = HTTPCrewTransport(), policy: CrewSyncPolicy = .init(),
         now: @escaping () -> Date = { .now }) {
        file = directory?.appendingPathComponent("crew-live.json")
        ratingsFile = directory?.appendingPathComponent("crew-ratings.json")
        self.transport = transport
        self.policy = policy
        self.now = now
        if let file, let data = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(Stored.self, from: data) {
            self.membership = s.membership
            members = s.members
            isHidden = s.isHidden
            myMeet = s.myMeet
        } else {
            self.membership = membership
        }
        if let ratingsFile, let data = try? Data(contentsOf: ratingsFile), let s = try? JSONDecoder().decode(RatingState.self, from: data),
           s.crewID == self.membership?.crewID {
            ratingState = s
            friendRatings = s.friends
        }
    }

    var isMember: Bool { membership != nil }
    /// Alle außer dir.
    var friends: [CrewMember] { members.filter { $0.id != membership?.memberID } }
    var isOwner: Bool { members.first { $0.id == membership?.memberID }?.isOwner ?? false }

    // MARK: Treffpunkt

    /// Der gültige Treffpunkt der Crew, egal wer ihn gesetzt hat.
    var meetingPoint: CrewMeetingPoint? {
        guard isMember else { return nil }
        return CrewMeetingPoint.current(friends.compactMap(\.meet) + [myMeet].compactMap { $0 }, now: clock)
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

    /// Hebt den Treffpunkt für alle auf (ein neuerer, leerer Eintrag).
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

    // MARK: Crew

    /// Neue Einladung; gründet beim ersten Mal die Crew.
    func makeInvite() async throws -> CrewInvite {
        let m: CrewMembership
        if let membership {
            m = membership
        } else {
            m = .founding()
            _ = try await request("PUT", "", m, body: ["profile": try sealedProfile(m)])
            adopt(m)
        }
        struct Reply: Decodable { var code: String }
        let data = try await request("POST", "/invites", m, body: [:])
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw Failure.server }
        return CrewInvite(crewID: m.crewID, key: m.key, code: reply.code)
    }

    func join(_ invite: CrewInvite) async throws {
        guard invite.crewID != membership?.crewID else { return }
        let m = joinAttempt?.code == invite.code ? joinAttempt!.membership : .joining(invite)
        joinAttempt = (invite.code, m)
        _ = try await request("POST", "/join", m, body: ["code": invite.code, "profile": try sealedProfile(m)])
        joinAttempt = nil
        let old = membership
        adopt(m)
        // Erst wenn der Beitritt geklappt hat, die alte Crew verlassen
        if let old { _ = try? await request("DELETE", "/members/\(old.memberID)", old, body: nil) }
        await sync()
    }

    func leave() async throws {
        guard let m = membership else { return }
        do {
            _ = try await request("DELETE", "/members/\(m.memberID)", m, body: nil)
        } catch Failure.notMember {}
        forget(m)
    }

    /// Nur für die Person, die die Crew gegründet hat.
    func remove(_ member: CrewMember) async throws {
        guard let m = membership else { return }
        _ = try await request("DELETE", "/members/\(member.id)", m, body: nil)
        members.removeAll { $0.id == member.id }
        friendRatings[member.id] = nil
        ratingState.friends[member.id] = nil
        ratingState.versions[member.id] = nil
        save()
        saveRatings()
    }

    func setHidden(_ hidden: Bool) {
        isHidden = hidden
        save()
        syncNow()
    }

    /// Name, Farbe oder eigene Werte geändert.
    func profileChanged() { if isMember, isWatching { syncNow() } }

    /// Link aus einer Nachricht, dem Browser oder von der Kamera.
    @discardableResult
    func open(_ text: String) -> Bool {
        guard let invite = CrewInvite(text: text) else { return false }
        if invite.crewID == membership?.crewID {
            notice = String(localized: "In dieser Crew bist du schon.")
        } else {
            pendingInvite = invite
        }
        return true
    }

    // MARK: Abgleich

    /// Bei jedem Standort der Aufzeichnung und, solange eine Karte offen ist, alle paar Sekunden: gleicht ab, wenn es Zeit ist.
    func tick() {
        guard isMember, !syncing, isWatching || isInviting || isRecording() else { return }
        let interval = policy.interval(watching: isWatching, watched: watched, inviting: isInviting, failures: failures)
        guard now().timeIntervalSince(lastAttempt) >= interval else { return }
        Task { await sync() }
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
        guard isMember else { return }
        if syncing { syncAgain = true } else { Task { await sync() } }
    }

    func sync() async {
        guard !syncing, let m = membership, let seal = CrewSeal(membership: m) else { return }
        syncing = true
        lastAttempt = now()
        defer {
            syncing = false
            clock = now()
            if syncAgain { syncAgain = false; syncNow() }
        }
        do {
            var body: [String: Any] = ["watching": isWatching]
            if isHidden {
                body["position"] = NSNull()
            } else if let p = currentPosition() {
                body["position"] = try seal.seal(p, kind: .position, member: m.memberID)
            }
            var profile = profile()
            profile.meet = myMeet
            if profile != sentProfile { body["profile"] = try seal.seal(profile, kind: .profile, member: m.memberID) }

            let data = try await request("POST", "/sync", m, body: body)
            guard membership == m else { return }   // inzwischen verlassen oder gewechselt
            let reply = try JSONDecoder().decode(SyncReply.self, from: data)
            sentProfile = profile
            watched = reply.watched
            failures = 0
            isOffline = false
            lastSync = now()
            let updated = reply.members.map { $0.member(seal: seal, now: now(), old: members) }
            if updated != members { members = updated; save() }
            reportFalls()
            onSynced?(reply.clips ?? 0)
            // Bewertungen nur holen, wenn sich etwas geändert hat und jemand hinschaut; eigene gehen auch aus der Tasche weg.
            let versions = Dictionary(reply.members.compactMap { r in r.ratings.map { (r.id, $0) } }) { $1 }
            if (isWatching && versions != ratingState.versions) || ownRatings() != ratingState.sent, now() >= retryRatingsAt {
                Task { await syncRatings() }
            }
        } catch Failure.notMember {
            guard membership == m else { return }
            forget(m)
            notice = Failure.notMember.errorDescription
        } catch {
            failures += 1
            isOffline = failures >= 2
        }
    }

    // MARK: Bewertungen

    /// Eigene Bewertung geändert: gleich hochladen, aber mehrere Tipps hintereinander zusammen.
    func ratingsChanged() {
        guard isMember else { return }
        ratingsUpload?.cancel()
        ratingsUpload = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { await syncRatings() }
        }
    }

    /// Eine Ansicht zeigt Bewertungen: höchstens jede Minute nachsehen. Schickt keine Position.
    func refreshRatings() async {
        guard now().timeIntervalSince(lastRatingsSync) >= 60, now() >= retryRatingsAt else { return }
        await syncRatings()
    }

    /// Schickt die eigenen Bewertungen, wenn sie sich geändert haben, und holt die der anderen.
    func syncRatings() async {
        guard !syncingRatings, let m = membership, let seal = CrewSeal(membership: m) else { return }
        syncingRatings = true
        defer { syncingRatings = false }
        do {
            var own: RatingBook?
            repeat {   // Während der Anfrage kann noch eine Bewertung dazugekommen sein
                own = ownRatings()
                var body: [String: Any] = [:]
                if own != ratingState.sent { body["ratings"] = try own.map { try seal.seal($0, kind: .ratings, member: m.memberID) } ?? NSNull() }
                let data = try await request("POST", "/ratings", m, body: body)
                guard membership == m else { return }
                let reply = try JSONDecoder().decode(RatingsReply.self, from: data)
                var state = RatingState(crewID: m.crewID)
                for r in reply.members {
                    state.versions[r.id] = r.version
                    if r.id != m.memberID { state.friends[r.id] = seal.open(RatingBook.self, r.ratings, kind: .ratings, member: r.id) }
                }
                // Kennt der Server die eigenen nicht (mehr), gehen sie beim nächsten Mal neu hin
                state.sent = state.versions[m.memberID] == nil ? nil : own
                ratingState = state
                if state.friends != friendRatings { friendRatings = state.friends }
                saveRatings()
            } while ownRatings() != own
            lastRatingsSync = now()
            retryRatingsAt = .distantPast
        } catch {
            // Aus der Crew entfernt meldet der normale Abgleich; hier später noch einmal versuchen.
            retryRatingsAt = now().addingTimeInterval(60)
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

    private func saveRatings() {
        guard let ratingsFile else { return }
        write(ratingState, to: ratingsFile)
    }

    private func reportFalls() {
        for f in friends {
            guard let t = f.fallTime(at: now()) else { continue }
            if knownFalls.insert("\(f.id)|\(t.timeIntervalSince1970)").inserted { onFriendFall?(f, t) }
        }
    }

    private struct SyncReply: Decodable {
        struct Member: Decodable {
            var id: String
            var owner: Bool
            var profile: String
            var position: String?
            var age: Double?
            /// Stand der Bewertungen; fehlt bei keinen.
            var ratings: Int?

            func member(seal: CrewSeal, now: Date, old: [CrewMember]) -> CrewMember {
                let p = seal.open(CrewProfile.self, profile, kind: .profile, member: id)
                let known = old.first { $0.id == id }
                let position = position.flatMap { seal.open(CrewPosition.self, $0, kind: .position, member: id) }
                // Gleiche Position: Zeitpunkt behalten, sonst zittert er mit jeder Rundung
                let same = position != nil && position == known?.position
                return CrewMember(id: id, name: p?.name ?? known?.name ?? "?", color: p?.color ?? known?.color ?? "#7A5CFF",
                                  isOwner: owner, position: position,
                                  updated: position == nil ? nil : same ? known?.updated : age.map { now.addingTimeInterval(-$0) },
                                  meet: p == nil ? known?.meet : p?.meet, stats: p == nil ? known?.stats : p?.stats)
            }
        }
        var watched: Bool
        var members: [Member]
        /// So viele Clips warten auf dieses iPhone; fehlt beim alten Server.
        var clips: Int?
    }

    // MARK: Intern

    private func sealedProfile(_ m: CrewMembership) throws -> String {
        guard let seal = CrewSeal(membership: m) else { throw Failure.server }
        return try seal.seal(profile(), kind: .profile, member: m.memberID)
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
        case "not_a_member", "crew_not_found": throw Failure.notMember
        case "invite_expired": throw Failure.inviteExpired
        case "crew_full": throw Failure.crewFull
        default: throw Failure.server
        }
    }

    private func adopt(_ m: CrewMembership) {
        membership = m
        myMeet = nil
        let p = profile()
        members = [CrewMember(id: m.memberID, name: p.name, color: p.color, isOwner: false, position: nil, updated: nil)]
        notice = nil
        sentProfile = nil
        watched = false
        failures = 0
        isOffline = false
        lastAttempt = .distantPast
        save()
        forgetRatings()
    }

    /// Andere Crew oder keine mehr: Die Bewertungen der alten gehören nicht hierher.
    private func forgetRatings() {
        ratingState = RatingState(crewID: membership?.crewID)
        friendRatings = [:]
        lastRatingsSync = .distantPast
        retryRatingsAt = .distantPast
        saveRatings()
    }

    private func forget(_ m: CrewMembership) {
        guard membership == m else { return }
        membership = nil
        myMeet = nil
        members = []
        lastSync = nil
        save()
        forgetRatings()
    }

    private func save() {
        guard let file else { return }
        write(Stored(membership: membership, members: members, isHidden: isHidden, myMeet: myMeet), to: file)
    }

    private func write(_ value: some Encodable, to file: URL) {
        var file = file
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Lesbar ab dem ersten Entsperren: Im Hintergrund ist das iPhone meist gesperrt.
        try? JSONEncoder().encode(value).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        // Der Zugang gehört zu diesem iPhone, nicht in ein iCloud- oder Computer-Backup
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? file.setResourceValues(values)
    }
}
