import Foundation

/// Was die Navigation sagt: kurz und mit dem, was man auf der Piste braucht. Nur Text, sprechen tut der Dienst.
nonisolated enum NavigationVoice {
    enum Moment: Sendable {
        case start, ahead(meters: Double), now, reroute, arrived
        /// Auf der Route hat etwas zugemacht: neue Route bzw. kein anderer Weg.
        case detour([String]), blocked([String])
        /// Ein Lift der Route schließt, bevor oder kurz nachdem man dort ist.
        case closing(RouteTimetable.Risk)
    }

    static func text(_ moment: Moment, step: SkiRoute.Step?, goal: String) -> String {
        switch moment {
        case .arrived: return String(localized: "Du bist da: \(spoken(goal)).")
        case .reroute: return String(localized: "Neue Route.")
        case .detour(let titles): return String(localized: "\(closed(titles)). Neue Route.")
        case .blocked(let titles): return String(localized: "Achtung, \(closed(titles)). Ich finde keinen anderen Weg.")
        case .closing(let risk):
            let lift = spoken(risk.title), time = RouteTimetable.clock(risk.closes, exact: true)
            return risk.isTooLate ? String(localized: "Achtung, \(lift) schließt um \(time) Uhr. Das geht sich nicht aus.")
                : String(localized: "Achtung, \(lift) schließt um \(time) Uhr. Das wird knapp.")
        case .start:
            guard let step else { return String(localized: "Los geht's nach \(spoken(goal)).") }
            return String(localized: "Los geht's nach \(spoken(goal)). \(action(step)).")
        case .ahead(let meters):
            guard let step else { return "" }
            let rounded = max(10, Int((meters / 10).rounded()) * 10)
            return String(localized: "In \(rounded) Metern: \(action(step)).")
        case .now:
            guard let step else { return "" }
            return action(step) + "."
        }
    }

    /// „Idjochbahn ist zu“
    private static func closed(_ titles: [String]) -> String {
        let names = titles.map(spoken).joined(separator: String(localized: " und "))
        return titles.count == 1 ? String(localized: "\(names) ist zu") : String(localized: "\(names) sind zu")
    }

    static func action(_ step: SkiRoute.Step) -> String {
        let name = spoken(step.title)
        switch step.kind {
        case .lift: return String(localized: "Nimm den Lift \(name)")
        case .walk: return String(localized: "Ein Stück schieben")
        case .piste:
            switch step.turn {
            case .left: return String(localized: "Links auf \(name)")
            case .right: return String(localized: "Rechts auf \(name)")
            case .straight: return String(localized: "Geradeaus auf \(name)")
            }
        }
    }

    /// „14a Idjochabfahrt“ → „Piste 14 a, Idjochabfahrt“, damit die Stimme Nummern richtig liest.
    static func spoken(_ title: String) -> String {
        if let m = title.wholeMatch(of: /(?:Piste )?(\d{1,3})([a-z]?)(?: (.+))?/) {
            var out = "Piste \(m.1)"
            if !m.2.isEmpty { out += " \(m.2)" }
            if let name = m.3 { out += ", \(name)" }
            return out
        }
        // „Links auf den Skiweg“ statt „Links auf Skiweg“
        if title == "Skiweg" { return String(localized: "den Skiweg") }
        if title == "Piste ohne Namen" { return String(localized: "die Piste ohne Nummer") }
        // Lift „B3 Idjochbahn“: Der Name reicht, die Nummer steht am Lift.
        if let m = title.wholeMatch(of: /[A-Z]\d{1,2} (.+)/) { return String(m.1) }
        return title
    }
}
