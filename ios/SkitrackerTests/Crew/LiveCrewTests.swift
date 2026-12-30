import Foundation
import Testing
@testable import Skitracker

/// Freunde: Link, Verschlüsselung, Sendeplan und Ablauf gegen einen Server im Arbeitsspeicher.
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
        #expect(CrewInvite(text: "Werde mein Freund: \(link.absoluteString)\nBis morgen!") == invite)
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
        try await Task.sleep(for: .milliseconds(100))   // nach dem Annehmen gleicht Anna von selbst noch einmal ab
        anna.currentPosition = { [spot] in spot }
        await anna.sync()
        await greg.sync()
        #expect(greg.friends.map(\.name) == ["Anna"])
        #expect(greg.friends.first?.position == spot)
        #expect(anna.friends.map(\.name) == ["Greg"])
        #expect(anna.friends.first?.position == nil)
        // Der Server bekommt weder Namen noch Koordinaten noch den Schlüssel
        let seen = await server.log
        for secret in ["Anna", "Greg", "46.98", greg.connections[0].membership.key] { #expect(!seen.contains(secret)) }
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
        let id = try #require(anna.connections.first?.membership.memberID)
        await greg.sync()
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

    /// Ohne Netz bewertet: Der nächste Abgleich bringt es nach. Mit der Freundschaft verschwinden sie.
    @Test func ratingsSurviveNoNetworkAndLeaveWithTheFriend() async throws {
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
        await greg.sync()
        await greg.syncRatings()
        #expect(greg.friendRatings.count == 1)
        try await greg.remove(#require(greg.friends.first))
        #expect(greg.friendRatings.isEmpty)
    }

    /// Der Server nimmt höchstens 32.000 Zeichen (`RATINGS_BLOB` in server/src/index.ts).
    @Test func longestRatingsFitTheServer() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg")
        try await service(server, "Anna").join(greg.makeInvite())
        await greg.sync()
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
        try await Task.sleep(for: .milliseconds(100))   // nach dem Annehmen gleicht Anna von selbst noch einmal ab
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
        #expect(!anna.hasFriends)
        try await anna.join(invite)
        #expect(anna.friends.map(\.name) == ["Greg"])
        await #expect(throws: CrewLiveService.Failure.inviteExpired) { try await service(server, "Eve").join(invite) }
    }

    @Test func removedFriendIsGoneForBoth() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg"), anna = service(server, "Anna")
        try await anna.join(greg.makeInvite())
        await greg.sync()
        try await greg.remove(try #require(greg.friends.first))
        #expect(greg.connections.isEmpty)
        await anna.sync()
        #expect(anna.connections.isEmpty && !anna.hasFriends)
    }

    @Test func unknownAnswersNeverEndAFriendship() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg")
        try await service(server, "Anna").join(greg.makeInvite())
        await greg.sync()
        await server.answerEverything(with: (403, Data("<html>WLAN-Anmeldung</html>".utf8)))
        await greg.sync()
        await greg.sync()
        #expect(greg.hasFriends && greg.isOffline)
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

    @Test func keepsFriendsAfterRestart() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let server = MemoryCrewServer()
        let greg = service(server, "Greg", directory: dir)
        try await service(server, "Anna").join(greg.makeInvite())
        await greg.sync()
        greg.setHidden(true)
        let again = service(server, "Greg", directory: dir)
        #expect(again.connections == greg.connections && again.person == greg.person)
        #expect(again.isHidden && again.friends.map(\.name) == ["Anna"])
    }

    // MARK: Freunde statt Crew

    private func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: UUID().uuidString) }

    @Test func everyFriendshipStandsAlone() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg"), anna = service(server, "Anna"), ben = service(server, "Ben")
        try await anna.join(greg.makeInvite()); await greg.sync()
        try await ben.join(greg.makeInvite()); await greg.sync()
        await anna.sync(); await ben.sync()
        #expect(greg.friends.map(\.name) == ["Anna", "Ben"])
        // Freunde von Greg kennen sich deshalb noch lange nicht
        #expect(anna.friends.map(\.name) == ["Greg"] && ben.friends.map(\.name) == ["Greg"])
        try await greg.remove(#require(greg.friends.first { $0.name == "Anna" }))
        await anna.sync(); await ben.sync()
        #expect(!anna.hasFriends && ben.friends.map(\.name) == ["Greg"] && greg.friends.map(\.name) == ["Ben"])
    }

    /// Gregs Wunsch vom 30.12.2026: Den gleichen Freund gibt es nicht zweimal.
    @Test func nobodyIsAddedTwice() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg"), anna = service(server, "Anna")
        try await anna.join(greg.makeInvite()); await greg.sync()
        let second = try await greg.makeInvite()
        await #expect(throws: CrewLiveService.Failure.alreadyFriends) { try await anna.join(second) }
        #expect(anna.connections.count == 1)
        await greg.sync()
        #expect(greg.friends.map(\.name) == ["Anna"])
        // Der Code ist verbraucht, die Ansicht zeigt einen neuen
        #expect(!greg.openCodes.contains(second.code))
        #expect(try await greg.makeInvite().code != second.code)
        // In die andere Richtung auch nicht
        let back = try await anna.makeInvite()
        await #expect(throws: CrewLiveService.Failure.alreadyFriends) { try await greg.join(back) }
        // Die eigene Einladung ist keine
        let own = try await greg.makeInvite()
        await #expect(throws: CrewLiveService.Failure.ownInvite) { try await greg.join(own) }
        #expect(greg.open(own.link().absoluteString) && greg.pendingInvite == nil && greg.notice != nil)
    }

    /// Beide scannen gleichzeitig den Code des anderen: zwei Verbindungen, aber jeder sieht den anderen einmal.
    @Test func crossedInvitesShowOneFriend() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg"), anna = service(server, "Anna")
        let a = try await greg.makeInvite(), b = try await anna.makeInvite()
        await server.blockSync(true)
        try await anna.join(a); try await greg.join(b)
        await server.blockSync(false)
        await greg.sync(); await anna.sync()
        #expect(greg.friends.map(\.name) == ["Anna"] && anna.friends.map(\.name) == ["Greg"])
        try await greg.remove(#require(greg.friends.first))
        await anna.sync()
        #expect(!greg.hasFriends && !anna.hasFriends)
    }

    /// Hat die andere Seite die Freundschaft beendet und das hier noch niemand gemerkt, klappt ein Neuanfang trotzdem.
    @Test func removedFriendCanComeBack() async throws {
        let server = MemoryCrewServer()
        let greg = service(server, "Greg"), anna = service(server, "Anna")
        try await anna.join(greg.makeInvite()); await greg.sync()
        try await greg.remove(#require(greg.friends.first))
        try await anna.join(greg.makeInvite())
        await greg.sync()
        #expect(anna.connections.count == 1 && anna.friends.map(\.name) == ["Greg"] && greg.friends.map(\.name) == ["Anna"])
    }

    /// Datei, wie sie Versionen mit Crew geschrieben haben.
    private func oldFile(_ dir: URL, _ all: [(CrewMembership, String)]) throws -> URL {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let m = all[0].0
        let members = all.map { ##"{"id":"\##($0.memberID)","name":"\##($1)","color":"#0E9F73","isOwner":false}"## }.joined(separator: ",")
        try Data(#"{"membership":{"crewID":"\#(m.crewID)","key":"\#(m.key)","memberID":"\#(m.memberID)","secret":"\#(m.secret)"},"members":[\#(members)],"isHidden":false}"#.utf8)
            .write(to: dir.appending(path: "crew-live.json"))
        return dir
    }

    @Test func oldCrewBecomesFriends() async throws {
        let root = folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let server = MemoryCrewServer()
        let g = CrewMembership.founding()
        let a = CrewMembership.joining(CrewInvite(crewID: g.crewID, key: g.key, code: "x")), b = CrewMembership.joining(CrewInvite(crewID: g.crewID, key: g.key, code: "y"))
        try await server.oldCrew([g, a, b])
        let greg = service(server, "Greg", directory: try oldFile(root.appending(path: "g"), [(g, "Greg"), (a, "Anna"), (b, "Ben")]))
        let anna = service(server, "Anna", directory: try oldFile(root.appending(path: "a"), [(a, "Anna"), (g, "Greg"), (b, "Ben")]))
        let ben = service(server, "Ben", directory: try oldFile(root.appending(path: "b"), [(b, "Ben"), (g, "Greg"), (a, "Anna")]))
        // Sofort da, auch ohne Netz
        #expect(greg.friends.map(\.name) == ["Anna", "Ben"])
        for _ in 0..<2 { await greg.sync(); await anna.sync(); await ben.sync() }
        #expect(anna.friends.map(\.name) == ["Greg", "Ben"])
        // Wer schon über die alte Crew befreundet ist, kommt nicht noch einmal dazu
        let invite = try await greg.makeInvite()
        await #expect(throws: CrewLiveService.Failure.alreadyFriends) { try await anna.join(invite) }
        // Jeder darf eine Freundschaft beenden, nicht nur wer die Crew gegründet hat
        try await anna.remove(#require(anna.friends.first { $0.name == "Ben" }))
        await greg.sync(); await anna.sync(); await ben.sync()
        #expect(anna.friends.map(\.name) == ["Greg"] && ben.friends.map(\.name) == ["Greg"] && greg.friends.map(\.name) == ["Anna", "Ben"])
        // Neustart mit der neuen Datei
        #expect(service(server, "Anna", directory: root.appending(path: "a")).friends.map(\.name) == ["Greg"])
    }

    /// Ein nur gezeigter Code bleibt, ein verschickter gehört jemandem; nach einem Tag ist die Einladung weg.
    @Test func invitesAreReusedUntilSharedAndExpire() async throws {
        let server = MemoryCrewServer(), clock = TestClock()
        let greg = service(server, "Greg", clock: clock)
        greg.currentPosition = { [spot] in spot }
        let first = try await greg.makeInvite()
        #expect(try await greg.makeInvite() == first)
        greg.inviteShared(first.code)
        #expect(try await greg.makeInvite() != first)
        #expect(greg.connections.count == 2)
        await greg.sync()
        #expect(await !server.log.contains("position"))   // noch niemand da
        clock.now += 25 * 3600
        await greg.sync()
        #expect(greg.connections.isEmpty)
    }

    @Test func photosTravelEncryptedAndOnlyOnce() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let server = MemoryCrewServer()
        let greg = service(server, "Greg"), anna = service(server, "Anna", directory: dir)
        let jpeg = Data((0..<SharedPhoto.maxBytes).map { UInt8($0 % 251) })
        var photo: SharedPhoto? = SharedPhoto(jpeg: jpeg)
        greg.ownPhoto = { photo }
        func settle(_ s: CrewLiveService) async throws { await s.sync(); try await Task.sleep(for: .milliseconds(150)) }
        try await anna.join(greg.makeInvite())
        try await settle(greg); try await settle(greg)
        #expect(await server.photoUploads == 1)
        #expect(await server.longestPhoto <= 81_000)
        anna.isWatching = true
        try await settle(anna)
        let id = try #require(anna.friends.first?.id), file = try #require(anna.photoFile(id))
        #expect(try Data(contentsOf: file) == jpeg)
        #expect(anna.photoVersion(id) != nil)
        try await settle(anna)
        #expect(await server.photoDownloads == 1)
        photo = nil
        try await settle(greg); try await settle(anna)
        #expect(anna.photoVersion(id) == nil && !FileManager.default.fileExists(atPath: file.path))
        #expect(anna.photoFile("../crew-live") == nil)
        anna.isWatching = false
    }

    @Test func statusShowsAgeWhenOld() {
        let now = Date.now
        func text(_ age: Double, _ activity: CrewPosition.Activity = .run) -> String {
            let p = CrewPosition(time: now, point: GeoPoint(latitude: 47, longitude: 10), speed: 10, activity: activity)
            return CrewMember(id: "a", name: "Anna", color: "#000000", position: p, updated: now - age).statusText(at: now)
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
    struct Member { var auth: String; var profile: String; var position: Any?; var ratings: String?; var version = 0; var photo: String?; var photoVersion = 0 }
    private var crews: [String: [(id: String, member: Member)]] = [:]
    /// Offene Codes mit ihrer Gruppe.
    private var codes: [String: String] = [:]
    private var pairs: Set<String> = []
    private var splits: Set<Set<String>> = []
    private var syncBlocked = false
    private(set) var photoUploads = 0
    private(set) var photoDownloads = 0
    private(set) var longestPhoto = 0
    private var dropAnswer = false
    private var fixed: (Int, Data)?
    private(set) var log = ""
    private(set) var syncs = 0
    private(set) var longestProfile = 0
    private(set) var ratingCalls = 0
    private(set) var ratingUploads = 0
    private(set) var longestRatings = 0

    func blockSync(_ on: Bool) { syncBlocked = on }
    func oldCrew(_ all: [CrewMembership]) throws {
        crews[all[0].crewID] = try all.map {
            ($0.memberID, Member(auth: $0.authorization, profile: try CrewSeal(membership: $0)!.seal(CrewProfile(name: "?", color: "#000000"), kind: .profile, member: $0.memberID)))
        }
    }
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
            if input["pair"] as? Bool == true { pairs.insert(crew) }
            crews[crew] = [(id, Member(auth: auth, profile: input["profile"] as! String))]
            return (201, [:])
        case "join":
            if index != nil { return (200, [:]) }
            guard codes.removeValue(forKey: input["code"] as! String) != nil else { return (410, ["error": "invite_expired"]) }
            if pairs.contains(crew), (crews[crew]?.count ?? 0) >= 2 { return (409, ["error": "crew_full"]) }
            crews[crew]?.append((id, Member(auth: auth, profile: input["profile"] as! String)))
            return (200, [:])
        default: break
        }
        guard let index else { return (403, ["error": "not_a_member"]) }
        switch action {
        case "invites":
            let code = Base64URL.random(bytes: 16)
            codes[code] = crew
            return (201, ["code": code, "expiresIn": 86_400])
        case "members":
            crews[crew]?.removeAll { $0.id == parts[4] }
            return (200, [:])
        case "friends":
            splits.insert([id, parts[4]])
            return (200, [:])
        case "photos" where method == "GET":
            photoDownloads += 1
            guard let m = crews[crew]?.first(where: { $0.id == parts[4] })?.member, let photo = m.photo else { return (404, ["error": "no_photo"]) }
            return (200, ["photo": photo, "version": m.photoVersion])
        case "photos":
            photoUploads += 1
            crews[crew]![index].member.photo = input["photo"] as? String
            crews[crew]![index].member.photoVersion += 1
            longestPhoto = max(longestPhoto, (input["photo"] as? String)?.count ?? 0)
            return (200, [:])
        case "sync":
            if syncBlocked { return (500, [:]) }
            syncs += 1
            if let p = input["profile"] as? String { crews[crew]![index].member.profile = p }
            if let p = input["position"] { crews[crew]![index].member.position = p is NSNull ? nil : p }
            return (200, ["watched": false, "invites": codes.values.count { $0 == crew },
                          "members": crews[crew]!.filter { !splits.contains([id, $0.id]) }.enumerated().map { i, m in
                ["id": m.id, "owner": i == 0, "profile": m.member.profile, "position": m.member.position ?? NSNull(),
                 "age": m.member.position == nil ? NSNull() : 0, "ratings": m.member.ratings == nil ? NSNull() : m.member.version,
                 "photo": m.member.photo == nil ? NSNull() : m.member.photoVersion] as [String: Any]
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
