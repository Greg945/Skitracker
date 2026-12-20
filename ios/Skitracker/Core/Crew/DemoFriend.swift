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
    /// Gefahrene Pisten der Runde (für die Crew-Karte).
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

    /// Crew-Karte des Beispielfreunds: Werte so gewählt, dass er knapp vor dir liegt (Wettkampf!).
    static func card(resort: Resort, collection: PisteCollection?, me: CrewCard, loopPistes: [String]) -> CrewCard {
        var card = CrewCard(id: UUID(uuidString: "A1E0A1E0-0000-4000-8000-00000000A1E0")!, name: "Alex",
                            color: "#7A5CFF", updated: .now, resortID: resort.id)
        card.isDemo = true
        let all = collection?.items.map(\.key) ?? []
        card.pisteTotal = all.count
        // Etwa 35 % der Pisten oder 3 mehr als du, je nachdem was größer ist.
        let target = min(all.count, max(Int(Double(all.count) * 0.35), me.pistes.count + 3))
        var keys = loopPistes.filter { all.contains($0) }
        for key in all where keys.count < target && !keys.contains(key) {
            // Fester, gestreuter Teil der Liste (jede dritte Piste), damit es nach echtem Fahren aussieht.
            if abs(key.hashValueStable) % 3 == 0 { keys.append(key) }
        }
        for key in all where keys.count < target && !keys.contains(key) { keys.append(key) }
        card.pistes = keys
        card.days = max(4, me.days + 1)
        card.runs = max(42, me.runs + 5)
        card.descent = max(18_400, me.descent * 0.9)
        card.distance = max(96_000, me.distance * 0.95)
        card.topSpeed = 77.1 / 3.6
        card.longestAirtime = 1.2
        card.maxLean = 48
        card.maxG = 1.31
        return card
    }
}

private extension String {
    /// Stabiler Hash (Swift-`hashValue` ändert sich je Start).
    nonisolated var hashValueStable: Int {
        var h = 5381
        for b in utf8 { h = (h &* 33) &+ Int(b) }
        return h
    }
}
