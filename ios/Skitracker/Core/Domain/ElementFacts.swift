import Foundation

/// Daten einer ganzen Piste bzw. Bahn (alle OSM-Wege mit demselben `groupKey`), nicht nur
/// des angetippten Teilstücks.
nonisolated struct ElementFacts: Hashable, Sendable {
    /// Anzahl der Teilstücke bzw. Sektionen.
    var sections: Int
    /// Lifte: alle Sektionen zusammen. Pisten: längste durchgehende Abfahrt (Pistenflächen zählen nicht mit), m.
    var length: Double
    var top: Double?
    var bottom: Double?
    /// Fahrzeit laut Daten (nur Lifte, nur wenn alle Sektionen eine haben), s.
    var duration: TimeInterval?
    /// Personen pro Stunde (kleinste Sektion begrenzt, nur Lifte).
    var capacity: Double?

    var drop: Double? {
        guard let top, let bottom else { return nil }
        return top - bottom
    }

    /// Durchschnittliches Gefälle bzw. Steigung in Prozent.
    var gradient: Double? {
        guard let drop, length > 0 else { return nil }
        return drop / length * 100
    }

    /// Lifte: Durchschnittsgeschwindigkeit, m/s.
    var speed: Double? {
        guard let duration, duration > 0, length > 0 else { return nil }
        return length / duration
    }

    /// Typisches Tempo eines Durchschnitts-Skifahrers auf der Piste (inkl. Schwüngen), m/s.
    static let typicalRunSpeed = 25 / 3.6

    /// Geschätzte Fahrzeit für die ganze Piste bei `typicalRunSpeed`, s.
    var estimatedRunTime: TimeInterval? {
        length > 0 ? length / Self.typicalRunSpeed : nil
    }
}

nonisolated extension Resort {
    /// Eckdaten der längsten durchgehenden Abfahrt, nicht die Summe aller Varianten. `profile`: das längste aus `PisteProfile.all`;
    /// ohne Profil (oder solange es noch rechnet) zählt der längste einzelne Weg.
    func facts(forPisteGroup key: String, profile: PisteProfile? = nil) -> ElementFacts {
        let ways = pistes.filter { $0.groupKey == key }
        let lines = ways.filter { !$0.isArea }
        let longest = lines.max { $0.length < $1.length }
        let heights = longest.map { [$0] } ?? ways   // nur Flächen: deren Höhen, ohne Länge
        return ElementFacts(sections: max(lines.count, ways.isEmpty ? 0 : 1),
                            length: profile?.length ?? longest?.length ?? 0,
                            top: profile?.top ?? heights.compactMap(\.maxElevation).max(),
                            bottom: profile?.bottom ?? heights.compactMap(\.minElevation).min())
    }

    func facts(forLiftGroup key: String) -> ElementFacts {
        let sections = lifts.filter { $0.groupKey == key }
        let durations = sections.compactMap(\.duration)
        return ElementFacts(sections: sections.count,
                            length: sections.map(\.length).reduce(0, +),
                            top: sections.compactMap(\.topElevation).max(),
                            bottom: sections.compactMap(\.bottomElevation).min(),
                            duration: durations.count == sections.count && !durations.isEmpty
                                ? durations.reduce(0, +) : nil,
                            capacity: sections.compactMap(\.capacity).min())
    }
}
