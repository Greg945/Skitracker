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
        return CrewRider(id: id, name: "Alex", color: "#7A5CFF", stats: s, isDemo: true)
    }
}
