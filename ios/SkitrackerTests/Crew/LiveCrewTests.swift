import Foundation
import Testing
@testable import Skitracker

/// Live-Crew: Link, Verschlüsselung, Sendeplan und Ablauf gegen einen Server im Arbeitsspeicher.
@MainActor
struct LiveCrewTests {
    // Gemeinsamer Datensatz mit Android (`LiveCrewTest.kt`) und docs/formats.md
    private let vector = CrewMembership(crewID: "AQEBAQEBAQEBAQEBAQEBAQ", key: "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8",
                                        memberID: "AgICAgICAgICAgICAgICAg", secret: Base64URL.random(bytes: 32))
    private let profileBlob = "ZGVmZ2hpamtsbW5vMzmwBxSMdKQcODArcUdG3yGtamX5TslQhObtfbjl42rp1V6X5HzS_fMLQr76hO7haQ"
    private let positionBlob = "ZGVmZ2hpamtsbW5vMzmqREPYYacJW2vY4lVa0WCuZ36pVsdEieiUecmQiWr4hi7idiOrKs7CTArLbui8az79gwJwcBvUxYD0juLR437lr3f0cRl3_gHPPvVXbOBpKjX6VKtiGfDTxQ8"

    // MARK: Format

    @Test func opensSharedTestVector() throws {
        let seal = try #require(CrewSeal(membership: vector))
        #expect(seal.open(CrewProfile.self, profileBlob, kind: .profile, member: vector.memberID) == CrewProfile(name: "Zoë", color: "#7A5CFF"))
        let p = try #require(seal.open(CrewPosition.self, positionBlob, kind: .position, member: vector.memberID))
        #expect(p.lat == 46.98123 && p.lon == 10.31456 && p.speed == 13.4 && p.activity == .run && p.t == 1_797_940_800)
    }

    @Test func sealIsBoundToMemberKindAndKey() throws {
        let seal = try #require(CrewSeal(membership: vector))
        let blob = try seal.seal(CrewProfile(name: "Greg", color: "#3A5BF0"), kind: .profile, member: "a")
        #expect(seal.open(CrewProfile.self, blob, kind: .profile, member: "a")?.name == "Greg")
        #expect(seal.open(CrewProfile.self, blob, kind: .profile, member: "b") == nil)
        #expect(seal.open(CrewProfile.self, blob, kind: .position, member: "a") == nil)
        #expect(CrewSeal(membership: .founding())?.open(CrewProfile.self, blob, kind: .profile, member: "a") == nil)
        #expect(try seal.seal(CrewProfile(name: "Greg", color: "#3A5BF0"), kind: .profile, member: "a") != blob)
    }

    @Test func inviteSurvivesLinkMessageAndScheme() throws {
        let m = CrewMembership.founding()
        let invite = CrewInvite(crewID: m.crewID, key: m.key, code: Base64URL.random(bytes: 16))
        let link = invite.link(server: URL(string: "https://crew.example")!)
        #expect(link.absoluteString.hasPrefix("https://crew.example/j#1."))
        #expect(CrewInvite(text: link.absoluteString) == invite)
        #expect(CrewInvite(text: "Komm in meine Crew: \(link.absoluteString)\nBis morgen!") == invite)
        #expect(CrewInvite(text: "skitracker://join#" + link.fragment()!) == invite)
        #expect(CrewInvite(text: String(link.absoluteString.dropLast())) == nil)
        #expect(CrewInvite(text: link.absoluteString + "x") == nil)
        #expect(CrewInvite(text: "") == nil)
    }

    @Test func sendsRarelyUnlessSomebodyWatches() {
        let p = CrewSyncPolicy()
        #expect(p.interval(watching: false, watched: false, inviting: false, failures: 0) == 60)
        #expect(p.interval(watching: false, watched: true, inviting: false, failures: 0) == 15)
        #expect(p.interval(watching: true, watched: false, inviting: false, failures: 0) == 15)
        #expect(p.interval(watching: false, watched: false, inviting: false, failures: 9) == 300)
        #expect(p.interval(watching: true, watched: false, inviting: false, failures: 9) == 60)
    }

    // MARK: Ablauf

    private func service(_ server: MemoryCrewServer, _ name: String, directory: URL? = nil, clock: TestClock = TestClock()) -> CrewLiveService {
        let s = CrewLiveService(directory: directory, transport: server, now: { clock.now })
        s.profile = { CrewProfile(name: name, color: "#0E9F73") }
        return s
    }

    private let spot = CrewPosition(time: .now, point: GeoPoint(latitude: 46.98, longitude: 10.31), speed: 12, activity: .run)

    @Test func friendsSeeEachOther() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg"), anna = service(server, "Anna")
        try await anna.join(greg.makeInvite())
        anna.currentPosition = { [spot] in spot }
        await anna.sync()
        await greg.sync()
        #expect(greg.friends.map(\.name) == ["Anna"])
        #expect(greg.friends.first?.position == spot)
        #expect(greg.isOwner && !anna.isOwner)
        #expect(anna.friends.map(\.name) == ["Greg"])
        #expect(anna.friends.first?.position == nil)
        // Der Server bekommt weder Namen noch Koordinaten noch den Schlüssel
        let seen = await server.log
        for secret in ["Anna", "Greg", "46.98", greg.membership!.key] { #expect(!seen.contains(secret)) }
    }

    @Test func friendsSeeStatsUntilTheyAreSwitchedOff() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg"), anna = service(server, "Anna")
        var stats: CrewStats? = CrewStats(winter: 2026)
        stats?.runs = 88
        anna.profile = { CrewProfile(name: "Anna", color: "#0E9F73", stats: stats) }
        try await anna.join(greg.makeInvite())
        await greg.sync()
        #expect(greg.friends.first?.stats?.runs == 88)
        stats?.runs = 89
        await anna.sync(); await greg.sync()
        #expect(greg.friends.first?.stats?.runs == 89)
        stats = nil
        await anna.sync(); await greg.sync()
        #expect(greg.friends.first?.stats == nil && greg.friends.first?.name == "Anna")
        #expect(await !server.log.contains("winter"))
    }

    /// Der Server nimmt höchstens 1400 Zeichen je Profil (`BLOB` in server/src/index.ts), auch wenn alles darin so lang wie möglich ist.
    @Test func longestProfileFitsTheServer() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg"), anna = service(server, "Anna")
        let long = String(repeating: "👨‍👩‍👧‍👦", count: 40)
        var stats = CrewStats(winter: 2026).adding(live: .now, runs: 999_999, descent: 99_999, distance: 99_999_999, topSpeed: 33.33)
        (stats.descent, stats.pistes, stats.pisteTotal, stats.longestAirtime, stats.maxLean) = (9_999_999, 999, 999, 12.3, 88)
        anna.profile = { CrewProfile(name: long, color: "#0E9F73", stats: stats) }
        try await anna.join(greg.makeInvite())
        anna.setMeetingPoint(spot.point, title: long, at: .now)
        try await Task.sleep(for: .milliseconds(100))
        await anna.sync()
        await greg.sync()
        let seen = try #require(greg.friends.first)
        #expect(!seen.name.isEmpty && long.hasPrefix(seen.name) && seen.stats == stats && seen.meet != nil)
        #expect(await server.longestProfile <= 1400)
    }

    // MARK: Bewertungen

    private func ratings(_ stars: Int, note: String? = nil) -> RatingBook {
        var b = RatingBook()
        b.ratings["piste:1"] = PisteRating(stars: stars, tags: [.view], note: note, at: .now)
        return b
    }

    @Test func friendsSeeRatingsUntilTheyAreSwitchedOff() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg"), anna = service(server, "Anna")
        var book: RatingBook? = ratings(5, note: "Traumhaft")
        anna.ownRatings = { book }
        try await anna.join(greg.makeInvite())
        let id = try #require(anna.membership?.memberID)
        await anna.syncRatings(); await greg.syncRatings()
        #expect(greg.friendRatings[id]?.ratings["piste:1"]?.note == "Traumhaft")
        #expect(anna.friendRatings.isEmpty)
        #expect(await !server.log.contains("Traumhaft"))
        #expect(await !server.log.contains("piste:1"))
        book = nil
        await anna.syncRatings(); await greg.syncRatings()
        #expect(greg.friendRatings.isEmpty)
    }

    /// Unverändertes geht nie doppelt hinaus, auch nicht nach einem Neustart; geholt wird nur, wenn sich etwas geändert hat.
    @Test func ratingsTravelOnlyWhenTheyChange() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let server = MemoryCrewServer()
        let greg = service(server, "Greg"), anna = service(server, "Anna", directory: dir)
        let book = ratings(4)
        anna.ownRatings = { book }
        try await anna.join(greg.makeInvite())
        await anna.syncRatings(); await anna.syncRatings()
        let again = service(server, "Anna", directory: dir)
        again.ownRatings = { book }
        await again.syncRatings()
        #expect(await server.ratingUploads == 1)

        greg.isWatching = true
        await greg.sync()
        try await Task.sleep(for: .milliseconds(150))
        #expect(greg.friendRatings.count == 1)
        let calls = await server.ratingCalls
        await greg.sync()
        try await Task.sleep(for: .milliseconds(150))
        #expect(await server.ratingCalls == calls)
        greg.isWatching = false
    }

    /// Ohne Netz bewertet: Der nächste Abgleich bringt es nach. Beim Verlassen der Crew verschwinden die der anderen.
    @Test func ratingsSurviveNoNetworkAndLeaveWithTheCrew() async throws {
        let server = MemoryCrewServer(), clock = TestClock()
        let greg = service(server, "Greg"), anna = service(server, "Anna", clock: clock)
        try await anna.join(greg.makeInvite())
        let book = ratings(3)
        anna.ownRatings = { book }
        await server.loseNextAnswer()
        await anna.syncRatings()
        clock.now += 61
        await anna.sync()
        try await Task.sleep(for: .milliseconds(150))
        await greg.syncRatings()
        #expect(greg.friendRatings.count == 1)
        try await greg.leave()
        #expect(greg.friendRatings.isEmpty)
    }

    /// Der Server nimmt höchstens 32.000 Zeichen (`RATINGS_BLOB` in server/src/index.ts).
    @Test func longestRatingsFitTheServer() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg")
        _ = try await greg.makeInvite()
        var big = RatingBook()
        for i in 0..<400 {
            big.ratings["piste:\(i)"] = PisteRating(stars: 5, tags: PisteRating.Tag.allCases, note: String(repeating: "👨‍👩‍👧‍👦", count: 100), at: .now + Double(i))
        }
        let shared = try #require(big.shared(at: .now))
        greg.ownRatings = { shared }
        await greg.syncRatings()
        let longest = await server.longestRatings
        #expect(longest > 20_000 && longest <= 32_000)
        #expect(shared.ratings["piste:399"] != nil)   // die neuesten bleiben
    }

    @Test func hidingDeletesThePosition() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg"), anna = service(server, "Anna")
        try await anna.join(greg.makeInvite())
        anna.currentPosition = { [spot] in spot }
        await anna.sync()
        anna.setHidden(true)
        try await Task.sleep(for: .milliseconds(100))
        await greg.sync()
        #expect(greg.friends.first?.position == nil)
    }

    @Test func lostAnswerDoesNotWasteTheInvite() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg"), anna = service(server, "Anna")
        let invite = try await greg.makeInvite()
        await server.loseNextAnswer()
        await #expect(throws: CrewLiveService.Failure.offline) { try await anna.join(invite) }
        #expect(!anna.isMember)
        try await anna.join(invite)
        #expect(anna.isMember)
        await #expect(throws: CrewLiveService.Failure.inviteExpired) { try await service(server, "Eve").join(invite) }
    }

    @Test func removedMemberForgetsTheCrew() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg"), anna = service(server, "Anna")
        try await anna.join(greg.makeInvite())
        await greg.sync()
        try await greg.remove(try #require(greg.friends.first))
        await anna.sync()
        #expect(!anna.isMember && anna.members.isEmpty && anna.notice != nil)
    }

    @Test func unknownAnswersNeverEndTheMembership() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg")
        _ = try await greg.makeInvite()
        await server.answerEverything(with: (403, Data("<html>WLAN-Anmeldung</html>".utf8)))
        await greg.sync()
        await greg.sync()
        #expect(greg.isMember && greg.isOffline)
    }

    @Test func ticksOnlyWhileRecordingOrWatching() async throws {
        let server = MemoryCrewServer(), clock = TestClock()
        let greg = service(server, "Greg", clock: clock)
        _ = try await greg.makeInvite()
        func syncsAfterTick() async throws -> Int {
            let before = await server.syncs
            greg.tick()
            try await Task.sleep(for: .milliseconds(50))
            return await server.syncs - before
        }
        #expect(try await syncsAfterTick() == 0)
        greg.isRecording = { true }
        #expect(try await syncsAfterTick() == 1)
        clock.now += 30
        #expect(try await syncsAfterTick() == 0)
        clock.now += 31
        #expect(try await syncsAfterTick() == 1)
    }

    @Test func staysMemberAfterRestart() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let server = MemoryCrewServer()
        let greg = service(server, "Greg", directory: dir)
        _ = try await greg.makeInvite()
        greg.setHidden(true)
        let again = service(server, "Greg", directory: dir)
        #expect(again.membership == greg.membership && again.membership != nil)
        #expect(again.isHidden)
    }

    @Test func statusShowsAgeWhenOld() {
        let now = Date.now
        func text(_ age: Double, _ activity: CrewPosition.Activity = .run) -> String {
            let p = CrewPosition(time: now, point: GeoPoint(latitude: 47, longitude: 10), speed: 10, activity: activity)
            return CrewMember(id: "a", name: "Anna", color: "#000000", isOwner: false, position: p, updated: now - age).statusText(at: now)
        }
        #expect(text(20) == "36 km/h")
        #expect(text(20, .lift) == "im Lift")
        #expect(text(400) == "vor 6 min")
        #expect(text(3 * 3600) == "vor 3 h")
        #expect(text(25 * 3600) == "kein Standort")
    }
}

final class TestClock { var now = Date.now }

private extension URL { func fragment() -> String? { URLComponents(url: self, resolvingAgainstBaseURL: false)?.percentEncodedFragment } }

/// Verhält sich wie `server/src/crew.ts`, so weit die App es braucht.
private actor MemoryCrewServer: CrewTransport {
    struct Member { var auth: String; var profile: String; var position: Any?; var ratings: String?; var version = 0 }
    private var crews: [String: [(id: String, member: Member)]] = [:]
    private var codes: Set<String> = []
    private var dropAnswer = false
    private var fixed: (Int, Data)?
    private(set) var log = ""
    private(set) var syncs = 0
    private(set) var longestProfile = 0
    private(set) var ratingCalls = 0
    private(set) var ratingUploads = 0
    private(set) var longestRatings = 0

    func loseNextAnswer() { dropAnswer = true }
    func answerEverything(with reply: (Int, Data)) { fixed = reply }

    func send(_ method: String, _ path: String, authorization: String, body: Data?) async throws -> (status: Int, data: Data) {
        log += path + (body.map { String(decoding: $0, as: UTF8.self) } ?? "")
        if let body, let input = try? JSONSerialization.jsonObject(with: body) as? [String: Any], let p = input["profile"] as? String {
            longestProfile = max(longestProfile, p.count)
        }
        if let fixed { return fixed }
        let (status, json) = answer(method, path, authorization, body)
        if dropAnswer { dropAnswer = false; throw URLError(.timedOut) }
        return (status, try JSONSerialization.data(withJSONObject: json))
    }

    private func answer(_ method: String, _ path: String, _ auth: String, _ body: Data?) -> (Int, [String: Any]) {
        let parts = path.split(separator: "/").map(String.init), crew = parts[2], action = parts.dropFirst(3).first ?? ""
        let input = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let id = String(auth.dropFirst(7).prefix(22))
        let index = crews[crew]?.firstIndex { $0.id == id && $0.member.auth == auth }
        switch action {
        case "" where method == "PUT":
            crews[crew] = [(id, Member(auth: auth, profile: input["profile"] as! String))]
            return (201, [:])
        case "join":
            if index != nil { return (200, [:]) }
            guard codes.remove(input["code"] as! String) != nil else { return (410, ["error": "invite_expired"]) }
            crews[crew]?.append((id, Member(auth: auth, profile: input["profile"] as! String)))
            return (200, [:])
        default: break
        }
        guard let index else { return (403, ["error": "not_a_member"]) }
        switch action {
        case "invites":
            let code = Base64URL.random(bytes: 16)
            codes.insert(code)
            return (201, ["code": code, "expiresIn": 86_400])
        case "members":
            crews[crew]?.removeAll { $0.id == parts[4] }
            return (200, [:])
        case "sync":
            syncs += 1
            if let p = input["profile"] as? String { crews[crew]![index].member.profile = p }
            if let p = input["position"] { crews[crew]![index].member.position = p is NSNull ? nil : p }
            return (200, ["watched": false, "members": crews[crew]!.enumerated().map { i, m in
                ["id": m.id, "owner": i == 0, "profile": m.member.profile, "position": m.member.position ?? NSNull(),
                 "age": m.member.position == nil ? NSNull() : 0, "ratings": m.member.ratings == nil ? NSNull() : m.member.version] as [String: Any]
            }])
        case "ratings":
            ratingCalls += 1
            if let new = input["ratings"] { crews[crew]![index].member.ratings = new as? String; crews[crew]![index].member.version += 1; ratingUploads += 1 }
            longestRatings = max(longestRatings, (input["ratings"] as? String)?.count ?? 0)
            return (200, ["members": crews[crew]!.compactMap { m in
                m.member.ratings.map { ["id": m.id, "ratings": $0, "version": m.member.version] as [String: Any] }
            }])
        default: return (404, ["error": "not_found"])
        }
    }
}
