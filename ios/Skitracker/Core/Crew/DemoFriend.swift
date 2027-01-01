import Foundation

/// Beispielfreund „Alex“, der in Ischgl über echte Pisten und Lifte fährt (Gregs Wunsch vom 20.12.2026).
/// Die Runde wird mit dem `SkiNetwork` geplant (Lifte hoch, Pisten runter) und endlos wiederholt.
/// Die Position hängt nur von der Uhrzeit ab: gleiche Zeit = gleicher Ort, ohne Speicher und Netz.
nonisolated struct DemoFriend: Sendable {
    struct Position: Sendable, Equatable {
        var point: GeoPoint
        /// Auf der Piste oder im Lift.
        var onLift: Bool
        /// Titel der Piste bzw. des Lifts.
        var title: String
        /// m/s
        var speed: Double
    }

    /// Stationen der Runde (Talstationen). Fehlt eine Station im Paket, wird sie übersprungen.
    static let loopGoals = ["lift:B3", "lift:B4", "lift:A3", "lift:B5", "lift:B2", "lift:B3"]

    private var times: [Double] = []
    private var points: [GeoPoint] = []
    private var stepIndex: [Int] = []
    private var steps: [SkiRoute.Step] = []
    /// Dauer einer Runde, s.
    private(set) var cycle: Double = 0
    /// Gefahrene Pisten der Runde.
    private(set) var pisteKeys: [String] = []

    var isEmpty: Bool { points.count < 2 }

    init(network: SkiNetwork, resort: Resort, ability: SkiNetwork.Ability = .intermediate) {
        // Start an der Bergstation des ersten erreichbaren Lifts.
        guard let firstGoal = Self.loopGoals.first(where: { !(network.liftTops[$0] ?? []).isEmpty }),
              let startNode = network.liftTops[firstGoal]?.first else { return }
        var position = network.nodes[startNode].point
        var route: [SkiRoute.Step] = []
        for goal in Self.loopGoals.dropFirst() + [firstGoal] {
            guard let hops = network.route(from: position, to: network.goalNodes(forGroup: goal), ability: ability)
            else { continue }
            let r = SkiRoute(hops: hops, resort: resort, goalTitle: goal)
            route += r.steps
            // Lift dieser Station fahren
            if let bottom = network.liftBottoms[goal]?.first, let top = network.liftTops[goal]?.first,
               let lift = resort.lift(forGroup: goal) {
                let line = lift.line
                let length = GeoMath.length(of: line)
                route.append(SkiRoute.Step(index: 0, kind: .lift, key: goal, title: lift.title, distance: length,
                                           time: lift.duration ?? length / 5, turn: .straight, line: line, offset: 0))
                _ = bottom
                position = network.nodes[top].point
            }
        }
        steps = route
        var t = 0.0
        for (i, step) in route.enumerated() {
            let len = max(GeoMath.length(of: step.line), 1)
            var along = 0.0
            for (k, p) in step.line.enumerated() {
                if k > 0 { along += GeoMath.distance(step.line[k - 1], p) }
                times.append(t + step.time * along / len)
                points.append(p)
                stepIndex.append(i)
            }
            t += step.time
            if case .piste = step.kind, let key = step.key, !pisteKeys.contains(key) { pisteKeys.append(key) }
        }
        cycle = t
    }

    /// Wo Alex zum Zeitpunkt `date` ist.
    func position(at date: Date) -> Position? {
        guard points.count >= 2, cycle > 0 else { return nil }
        let t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle)
        // Binärsuche nach dem Abschnitt
        var lo = 0, hi = times.count - 1
        while lo < hi - 1 {
            let mid = (lo + hi) / 2
            if times[mid] <= t { lo = mid } else { hi = mid }
        }
        let t0 = times[lo], t1 = max(times[hi], t0 + 0.001)
        let f = min(max((t - t0) / (t1 - t0), 0), 1)
        let a = points[lo], b = points[hi]
        let p = GeoPoint(latitude: a.latitude + (b.latitude - a.latitude) * f,
                         longitude: a.longitude + (b.longitude - a.longitude) * f)
        let step = steps[stepIndex[lo]]
        let speed = GeoMath.distance(a, b) / (t1 - t0)
        return Position(point: p, onLift: step.kind == .lift, title: step.title, speed: speed)
    }

    static let id = "demo"

    /// Werte des Beispielfreunds, so gewählt, dass er knapp vor dir liegt (Wettkampf!).
    static func rider(me: CrewStats?, pisteTotal: Int) -> CrewRider {
        let mine = me ?? CrewStats(winter: SkiSeason(containing: .now).startYear)
        var s = CrewStats(winter: mine.winter)
        s.pisteTotal = pisteTotal
        // Etwa 35 % der Pisten oder 3 mehr als du, je nachdem was größer ist.
        s.pistes = min(pisteTotal, max(Int(Double(pisteTotal) * 0.35), mine.pistes + 3))
        s.days = max(4, mine.days + 1)
        s.runs = max(42, mine.runs + 5)
        s.descent = max(18_400, (mine.descent * 0.9).rounded())
        s.distance = max(96_000, (mine.distance * 0.95).rounded())
        s.topSpeed = 77.1 / 3.6
        s.longestAirtime = 1.2
        s.maxLean = 48
        s.today = .init(date: .now, runs: 6, descent: 2_900, topSpeed: 19.2)
        return CrewRider(id: id, name: name, color: color, stats: s, isDemo: true)
    }

    static let name = "Alex"
    static let color = "#7A5CFF"

    /// Beispiel-Bewertungen (Gregs Wunsch vom 25.12.2026): Meinungen einer erfundenen Person. Bewusst ohne „Zustand heute“,
    /// denn danach richtet man sich vielleicht wirklich.
    static func ratings(at now: Date = .now) -> RatingBook {
        let today = Calendar.current.startOfDay(for: now)
        func r(_ stars: Int, _ tags: [PisteRating.Tag], _ note: String? = nil, daysAgo: Double) -> PisteRating {
            PisteRating(stars: stars, tags: tags, note: note, at: today.addingTimeInterval(-daysAgo * 24 * 3600))
        }
        var book = RatingBook()
        book.ratings = [
            "piste:1": r(4, [.varied], "Zum Schluss des Tages immer schön", daysAgo: 1),
            "piste:2": r(3, [.easygoing, .crowded], daysAgo: 1),
            "piste:5": r(4, [.carving, .wide], daysAgo: 2),
            "piste:7": r(5, [.carving], "Mein Favorit für die erste Abfahrt", daysAgo: 2),
            "piste:8": r(3, [.easygoing, .flat], daysAgo: 3),
            "piste:11": r(5, [.view, .varied], "Unbedingt einmal fahren!", daysAgo: 3),
            "piste:13": r(2, [.bumpy, .narrow], "Nicht mein Fall", daysAgo: 4),
            "piste:24": r(4, [.carving], daysAgo: 4),
            "piste:36": r(4, [.view], daysAgo: 5),
            "piste:40": r(5, [.wide, .carving], "Da könnte ich den ganzen Tag bleiben", daysAgo: 6),
            "piste:62": r(3, [.easygoing], daysAgo: 7),
            "piste:80": r(5, [.view, .varied], "Lange Abfahrt, macht richtig Laune", daysAgo: 7),
        ]
        return book
    }

    /// Zeiten von Alex auf den bewerteten Pisten, oben flott und unten gemütlich.
    static func times(course: inout PisteTime.Course, at now: Date = .now) -> [String: PisteTime] {
        let ratings = ratings(at: now).ratings
        var out: [String: PisteTime] = [:]
        for (n, key) in ratings.keys.sorted().enumerated() {
            guard let length = course.line(key)?.length, let rating = ratings[key] else { continue }
            let pace = length / Double(PisteTime.stations) / (8.5 + Double(n % 4))   // s je Abschnitt bei 31 bis 41 km/h
            var t = 0.0, splits = [0]
            for i in 1..<PisteTime.stations {
                t += pace * (0.85 + 0.035 * Double(i))
                splits.append(Int((t * 10).rounded()))
            }
            out[key] = PisteTime(t: Int(rating.t), topSpeed: 52 + 3 * (n % 4), length: Int(length.rounded()), first: 0, splits: splits)
        }
        return out
    }
}
