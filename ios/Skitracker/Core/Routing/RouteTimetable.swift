import Foundation

/// Wann man auf einer Route wo ist, und welcher Lift bis dahin schon zu sein könnte. Reine Fahrzeit, ohne Anstehen.
nonisolated struct RouteTimetable: Equatable, Sendable {
    struct Tuning: Sendable {
        /// Für die Warnung (nicht für die Ankunft) dauert alles außer Liftfahrten so viel länger: Pausen, Stürze, Suchen.
        var timeFactor = 1.3
        /// So viel früher muss man am Lift sein, s.
        var margin: TimeInterval = 5 * 60
    }

    /// Ein Lift der Route, der bis dahin zu oder fast zu ist. Zeiten in Sekunden ab Mitternacht.
    struct Risk: Equatable, Sendable, Identifiable {
        var key: String
        var title: String
        var closes: TimeInterval
        /// Voraussichtlich dort, ohne Reserve.
        var reached: TimeInterval
        var id: String { key }
        /// Auch ohne Reserve zu spät.
        var isTooLate: Bool { reached > closes }
    }

    /// Ankunft am Ziel, Sekunden ab Mitternacht.
    let arrival: TimeInterval
    /// Der erste Lift, der knapp wird; danach stimmt die Route ohnehin nicht mehr.
    let risk: Risk?

    /// `along`: schon gefahrene Strecke der Route, m. `now`: Sekunden ab Mitternacht. `closing`: Betriebsschluss je Lift in Minuten ab
    /// Mitternacht; 0 (heute zu) und fehlende Lifte bleiben außen vor, darum kümmert sich die Planung. `goalKey`: Ziel der Route; ist es ein
    /// Lift, endet sie an seiner Talstation, und er muss dann noch fahren.
    init(route: SkiRoute, along: Double = 0, goalKey: String? = nil, now: TimeInterval, closing: [String: Int], tuning: Tuning = Tuning()) {
        var time = now, careful = now
        var risk: Risk?
        func check(_ key: String?, _ title: String) {
            guard risk == nil, let key, let minutes = closing[key], minutes > 0, careful + tuning.margin > Double(minutes) * 60 else { return }
            risk = Risk(key: key, title: title, closes: Double(minutes) * 60, reached: time)
        }
        for step in route.steps {
            let done = step.distance > 0 ? min(max((along - step.offset) / step.distance, 0), 1) : (along > step.offset ? 1 : 0)
            guard done < 1 else { continue }
            // Wer schon im Lift sitzt, kommt auch oben an.
            if step.kind == .lift, done < 0.05 { check(step.key, step.title) }
            let left = step.time * (1 - done)
            time += left
            careful += step.kind == .lift ? left : left * tuning.timeFactor
        }
        check(goalKey, route.goalTitle)
        arrival = time
        self.risk = risk
    }
}

nonisolated extension RouteTimetable {
    /// 7 bis 17 Uhr.
    static let skiingHours: Range<TimeInterval> = 7 * 3600 ..< 17 * 3600

    /// Uhrzeit wie „14:05“, auf 5 Minuten gerundet, weil die Fahrzeit nur geschätzt ist.
    static func clock(_ seconds: TimeInterval, exact: Bool = false) -> String {
        let minutes = exact ? Int(seconds / 60) : Int((seconds / 300).rounded()) * 5
        return String(format: "%d:%02d", minutes / 60 % 24, minutes % 60)
    }

    var riskText: String? {
        risk.map { r in
            let closes = Self.clock(r.closes, exact: true), reached = Self.clock(r.reached)
            return r.isTooLate ? String(localized: "\(r.title) schließt um \(closes). Du wärst erst gegen \(reached) dort.")
                : String(localized: "Knapp: \(r.title) schließt um \(closes), du bist gegen \(reached) dort, ohne Anstehen.")
        }
    }
}
