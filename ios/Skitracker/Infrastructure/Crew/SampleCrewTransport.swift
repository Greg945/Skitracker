import Foundation

/// Server im Arbeitsspeicher für UI-Tests (`-crewSample`) und Vorschauen: zwei Freunde in Ischgl aus einer früheren Crew,
/// die erste Einladung nimmt gleich eine dritte Person an.
actor SampleCrewTransport: CrewTransport {
    private struct Friend { var id: String; var name: String; var color: String; var position: CrewPosition?; var age: Double; var stats: CrewStats? }

    private struct Group { var membership: CrewMembership; var friends: [Friend]; var invites = 0 }

    private var groups: [String: Group] = [:]
    private var invited = false
    private var ownProfiles: [String: String] = [:]
    private var ownRatings: String?
    private var ownVersion = 0

    /// `spare`: Zugänge für neue Einladungen. Der Server darf sie hier kennen, weil er auch die Freunde spielt.
    private init(first membership: CrewMembership, spare: [CrewMembership]) {
        for m in spare { groups[m.crewID] = Group(membership: m, friends: []) }
        groups[membership.crewID] = Group(membership: membership, friends: [
            Friend(id: Base64URL.random(bytes: 16), name: "Mia", color: "#E0459B",
                   position: CrewPosition(time: .now, point: GeoPoint(latitude: 46.9790, longitude: 10.3170), speed: 13.2, activity: .run), age: 8, stats: Self.stats),
            Friend(id: Base64URL.random(bytes: 16), name: "Jonas", color: "#0E9F73",
                   position: CrewPosition(time: .now, point: GeoPoint(latitude: 46.9870, longitude: 10.3080), speed: 0, activity: .idle), age: 400),
        ])
    }

    /// Mias Winter; Jonas hat noch eine ältere Version und schickt nichts.
    private static var stats: CrewStats {
        var s = CrewStats(winter: SkiSeason(containing: .now).startYear)
        (s.days, s.runs, s.descent, s.distance, s.topSpeed) = (7, 88, 41_300, 212_000, 22.4)
        (s.pistes, s.pisteTotal, s.longestAirtime, s.maxLean) = (31, 77, 0.9, 52)
        s.today = .init(date: .now, runs: 9, descent: 4_120, topSpeed: 20.1)
        return s
    }

    private static func ratings(_ friend: String) -> RatingBook? {
        let day = 24 * 3600.0
        var book = RatingBook()
        switch friend {
        case "Mia":
            book.ratings = ["piste:1": PisteRating(stars: 5, tags: [.view, .wide], note: "Früh am Morgen ein Traum", at: .now - day),
                            "piste:13": PisteRating(stars: 4, tags: [.carving], at: .now - 2 * day),
                            "piste:4": PisteRating(stars: 2, tags: [.crowded, .flat], note: "Ab Mittag überall Leute", at: .now - 3 * day),
                            "piste:20": PisteRating(stars: 5, tags: [.varied, .view], at: .now - 4 * day)]
            book.reports = ["piste:1": PisteReport(.groomed, at: .now)]
        case "Jonas":
            book.ratings = ["piste:1": PisteRating(stars: 4, tags: [.view], at: .now - 3 * day),
                            "piste:20": PisteRating(stars: 4, tags: [.varied, .bumpy], at: .now - day)]
        default: return nil
        }
        return book
    }

    @MainActor static func service() -> CrewLiveService {
        let first = CrewMembership.founding()
        var spare = (0..<8).map { _ in CrewMembership.founding() }
        let service = CrewLiveService(directory: nil, membership: first, transport: SampleCrewTransport(first: first, spare: spare))
        service.found = { spare.popLast() ?? .founding() }
        return service
    }

    func send(_ method: String, _ path: String, authorization: String, body: Data?) async throws -> (status: Int, data: Data) {
        let parts = path.split(separator: "/").map(String.init), id = parts[2], action = parts.dropFirst(3).first ?? ""
        let input = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        guard var group = groups[id], let seal = CrewSeal(membership: group.membership) else {
            return (410, Data(#"{"error":"invite_expired"}"#.utf8))   // Einladung von anderswo
        }
        if let p = input["profile"] as? String { ownProfiles[id] = p }
        let me = group.membership.memberID
        var reply: [String: Any] = [:]
        switch action {
        case "invites":
            reply = ["code": Base64URL.random(bytes: 16), "expiresIn": 86_400]
            if invited {
                group.invites = 1
            } else {
                invited = true
                group.friends.append(Friend(id: Base64URL.random(bytes: 16), name: "Lena", color: "#7A5CFF", position: nil, age: 0))
            }
        case "ratings":
            if let new = input["ratings"] { ownRatings = new as? String; ownVersion += 1 }
            var members: [[String: Any]] = try group.friends.compactMap { f in
                try Self.ratings(f.name).map { ["id": f.id, "ratings": try seal.seal($0, kind: .ratings, member: f.id), "version": 1] }
            }
            if let ownRatings { members.append(["id": me, "ratings": ownRatings, "version": ownVersion]) }
            reply = ["members": members]
        case "sync":
            let own: [String: Any] = ["id": me, "profile": ownProfiles[id] ?? "", "position": NSNull(), "age": NSNull(),
                                      "ratings": ownRatings == nil ? NSNull() : ownVersion]
            reply = ["watched": false, "invites": group.invites, "members": try [own] + group.friends.map { f in
                ["id": f.id, "ratings": Self.ratings(f.name) == nil ? NSNull() : 1,
                 "profile": try seal.seal(CrewProfile(name: f.name, color: f.color, stats: f.stats), kind: .profile, member: f.id),
                 "position": try f.position.map { try seal.seal($0, kind: .position, member: f.id) } ?? NSNull(),
                 "age": f.position == nil ? NSNull() : f.age] as [String: Any]
            }]
        case "friends":
            group.friends.removeAll { $0.id == parts.last }
        default: break
        }
        groups[id] = group
        return (200, try JSONSerialization.data(withJSONObject: reply))
    }
}
