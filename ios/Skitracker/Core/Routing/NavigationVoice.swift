import Foundation

/// Was die Navigation sagt: kurz und mit dem, was man auf der Piste braucht. Nur Text, sprechen tut der Dienst.
nonisolated enum NavigationVoice {
    enum Moment: Sendable { case start, ahead(meters: Double), now, reroute, arrived }

    static func text(_ moment: Moment, step: SkiRoute.Step?, goal: String) -> String {
        switch moment {
        case .arrived: return String(localized: "Du bist da: \(spoken(goal)).")
        case .reroute: return String(localized: "Neue Route.")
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
        // Lift „B3 Idjochbahn“: Der Name reicht, die Nummer steht am Lift.
        if let m = title.wholeMatch(of: /[A-Z]\d{1,2} (.+)/) { return String(m.1) }
        return title
    }
}
