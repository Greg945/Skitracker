import Foundation

/// Wann die Anzeige auf dem Sperrbildschirm einen neuen Wert bekommt. iOS drosselt Apps, die zu oft aktualisieren,
/// deshalb nur, wenn sich etwas ändert, das man sehen will: auf der Piste zügig, im Lift und in der Pause selten.
nonisolated struct LockScreenPace: Sendable {
    struct Value: Equatable, Sendable {
        /// Ganze km/h.
        var speed: Int
        var maxSpeed: Int
        var isRun: Bool
        /// Piste, Lift oder Pause.
        var activity: String
        /// Piste und Sterne der Frage nach der Abfahrt.
        var rating = ""
    }

    /// Etwas kürzer als der Herzschlag der Aufzeichnung (3 s), sonst fiele durch kleine Schwankungen jeder zweite Wert aus, s.
    var runInterval: TimeInterval = 2
    var restInterval: TimeInterval = 20
    /// Kleinere Unterschiede auf der Piste nicht melden, km/h.
    var minSpeedChange = 2
    /// Unverändert so oft auffrischen, damit der Wert nicht als alt gilt, s.
    var refreshInterval: TimeInterval = 45
    /// iOS beendet eine Anzeige nach 8 Stunden. Ist die App offen, vorher eine neue beginnen, s.
    var renewAfter: TimeInterval = 4 * 3600

    func shouldUpdate(from old: Value?, to new: Value, elapsed: TimeInterval) -> Bool {
        guard let old else { return true }
        guard elapsed >= runInterval else { return false }
        if elapsed >= refreshInterval { return true }
        // Wechsel, Bewertung, neuer Bestwert und Anhalten sofort.
        if new.activity != old.activity || new.rating != old.rating || new.maxSpeed != old.maxSpeed { return true }
        if new.speed == 0, old.speed != 0 { return new.isRun || elapsed >= restInterval }
        guard new.isRun else { return new.speed != old.speed && elapsed >= restInterval }
        return abs(new.speed - old.speed) >= minSpeedChange
    }

    func shouldRenew(age: TimeInterval) -> Bool { age >= renewAfter }
}
