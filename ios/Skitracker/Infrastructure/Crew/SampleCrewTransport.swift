import Foundation

/// Crew-Server im Arbeitsspeicher für UI-Tests (`-crewSample`) und Vorschauen: zwei Freunde in Ischgl,
/// nach jeder neuen Einladung kommt eine dritte Person dazu.
actor SampleCrewTransport: CrewTransport {
    private struct Friend { var id: String; var name: String; var color: String; var position: CrewPosition?; var age: Double; var stats: CrewStats? }

    private let membership: CrewMembership
    private let seal: CrewSeal
    private var friends: [Friend]
    private var ownProfile: String
    private var ownRatings: String?
    private var ownVersion = 0

    private init(membership: CrewMembership) {
        self.membership = membership
        seal = CrewSeal(membership: membership)!
        ownProfile = try! seal.seal(CrewProfile(name: "Ich", color: "#3A5BF0"), kind: .profile, member: membership.memberID)
        friends = [
            Friend(id: Base64URL.random(bytes: 16), name: "Mia", color: "#E0459B",
                   position: CrewPosition(time: .now, point: GeoPoint(latitude: 46.9790, longitude: 10.3170), speed: 13.2, activity: .run), age: 8, stats: Self.stats),
            Friend(id: Base64URL.random(bytes: 16), name: "Jonas", color: "#0E9F73",
                   position: CrewPosition(time: .now, point: GeoPoint(latitude: 46.9870, longitude: 10.3080), speed: 0, activity: .idle), age: 400),
        ]
    }

    /// Mias Winter; Jonas hat noch eine ältere Version und schickt nichts.
    private static var stats: CrewStats {
        var s = CrewStats(winter: SkiSeason(containing: .now).startYear)
        (s.days, s.runs, s.descent, s.distance, s.topSpeed) = (7, 88, 41_300, 212_000, 22.4)
        (s.pistes, s.pisteTotal, s.longestAirtime, s.maxLean) = (31, 77, 0.9, 52)
        s.today = .init(date: .now, runs: 9, descent: 4_120, topSpeed: 20.1)
        return s
    }

    /// Bewertungen von Mia (Platz 0) und Jonas (Platz 1).
    private static func ratings(_ friend: Int) -> RatingBook? {
        let day = 24 * 3600.0
        var book = RatingBook()
        switch friend {
        case 0:
            book.ratings = ["piste:1": PisteRating(stars: 5, tags: [.view, .wide], note: "Früh am Morgen ein Traum", at: .now - day),
                            "piste:13": PisteRating(stars: 4, tags: [.carving], at: .now - 2 * day),
                            "piste:4": PisteRating(stars: 2, tags: [.crowded, .flat], note: "Ab Mittag überall Leute", at: .now - 3 * day),
                            "piste:20": PisteRating(stars: 5, tags: [.varied, .view], at: .now - 4 * day)]
            book.reports = ["piste:1": PisteReport(.groomed, at: .now)]
        case 1:
            book.ratings = ["piste:1": PisteRating(stars: 4, tags: [.view], at: .now - 3 * day),
                            "piste:20": PisteRating(stars: 4, tags: [.varied, .bumpy], at: .now - day)]
        default: return nil
        }
        return book
    }

    @MainActor static func service() -> CrewLiveService {
        let m = CrewMembership.founding()
        return CrewLiveService(directory: nil, membership: m, transport: SampleCrewTransport(membership: m))
    }

    func send(_ method: String, _ path: String, authorization: String, body: Data?) async throws -> (status: Int, data: Data) {
        let input = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        if let p = input["profile"] as? String { ownProfile = p }
        var reply: [String: Any] = [:]
        if path.hasSuffix("/invites") {
            reply = ["code": Base64URL.random(bytes: 16), "expiresIn": 86_400]
            if friends.count == 2 {
                friends.append(Friend(id: Base64URL.random(bytes: 16), name: "Lena", color: "#7A5CFF", position: nil, age: 0))
            }
        } else if path.hasSuffix("/ratings") {
            if let new = input["ratings"] { ownRatings = new as? String; ownVersion += 1 }
            var members: [[String: Any]] = try friends.enumerated().compactMap { i, f in
                try Self.ratings(i).map { ["id": f.id, "ratings": try seal.seal($0, kind: .ratings, member: f.id), "version": 1] }
            }
            if let ownRatings { members.append(["id": membership.memberID, "ratings": ownRatings, "version": ownVersion]) }
            reply = ["members": members]
        } else if path.hasSuffix("/sync") {
            let own: [String: Any] = ["id": membership.memberID, "owner": true, "profile": ownProfile,
                                      "position": NSNull(), "age": NSNull(), "ratings": ownRatings == nil ? NSNull() : ownVersion]
            reply = ["watched": false, "members": try [own] + friends.enumerated().map { i, f in
                ["id": f.id, "ratings": Self.ratings(i) == nil ? NSNull() : 1, "owner": false,
                 "profile": try seal.seal(CrewProfile(name: f.name, color: f.color, stats: f.stats), kind: .profile, member: f.id),
                 "position": try f.position.map { try seal.seal($0, kind: .position, member: f.id) } ?? NSNull(),
                 "age": f.position == nil ? NSNull() : f.age] as [String: Any]
            }]
        } else if method == "DELETE" {
            friends.removeAll { path.hasSuffix($0.id) }
        }
        return (200, try JSONSerialization.data(withJSONObject: reply))
    }
}
