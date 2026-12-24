import Foundation

/// Kurze Ansage im Lift über die Abfahrt davor. Nur Text und Regel, sprechen tut der Dienst.
nonisolated struct RunAnnouncement: Hashable, Sendable {
    struct Tuning: Sendable {
        /// So lange (s) nach dem Erkennen des Lifts: Dann steht das Ende der Abfahrt fest.
        var delay: TimeInterval = 20
        /// So oft nachsehen, bis die Erkennung den Lift bestätigt (in den Replays rund 75 s nach dem Einsteigen).
        var tries = 6
        /// Kürzere Rutscher (Höhenmeter) sind keine Ansage wert.
        var minDescent = 30.0
        /// So viel schneller (m/s) als alle Abfahrten davor heißt „deine schnellste heute“.
        var fasterBy = 0.3
    }

    /// Beginn der Abfahrt, damit jede nur einmal angesagt wird.
    var start: Date
    var text: String

    /// Die letzte Abfahrt, wenn man danach in einen Lift gestiegen ist.
    static func latest(in segments: [Segment], tuning: Tuning = Tuning()) -> RunAnnouncement? {
        guard let ride = segments.last, ride.kind == .lift, !ride.isDownhillRide else { return nil }
        let runs = segments.filter { $0.kind == .run }
        // Nur, was seit dem vorigen Lift gefahren wurde: Beim Umsteigen von Lift zu Lift gibt es nichts zu sagen.
        let before = segments.dropLast().last { $0.kind == .lift }?.end ?? .distantPast
        guard let run = runs.last, run.end > before, run.descent >= tuning.minDescent else { return nil }
        return RunAnnouncement(start: run.start, text: text(for: runs, tuning: tuning))
    }

    /// Die letzte fertige Abfahrt, wenn jemand danach fragt. Wer gerade fährt, meint die davor.
    static func lastFinished(in segments: [Segment], tuning: Tuning = Tuning()) -> String? {
        let done = segments.last?.kind == .run ? segments.dropLast() : segments[...]
        let runs = done.filter { $0.kind == .run }
        return runs.isEmpty ? nil : text(for: runs, tuning: tuning)
    }

    /// Text zur letzten dieser Abfahrten.
    private static func text(for runs: [Segment], tuning: Tuning) -> String {
        guard let run = runs.last else { return "" }
        var text = String(localized: "Abfahrt \(runs.count): \(distance(run.distance)), \(Int((run.descent / 10).rounded()) * 10) Höhenmeter, Spitze \(Int((run.maxSpeed * 3.6).rounded())) Kilometer pro Stunde.")
        if isFastest(runs, tuning: tuning) { text += " " + String(localized: "Deine schnellste heute.") }
        return text
    }

    /// Ob die letzte dieser Abfahrten schneller war als alle davor (bei der ersten nie).
    static func isFastest(_ runs: [Segment], tuning: Tuning = Tuning()) -> Bool {
        guard let last = runs.last, let before = runs.dropLast().map(\.maxSpeed).max() else { return false }
        return last.maxSpeed > before + tuning.fasterBy
    }

    private static func distance(_ meters: Double) -> String {
        if meters < 950 { return String(localized: "\(Int((meters / 50).rounded()) * 50) Meter") }
        let km = (meters / 1000).formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "de_AT")))
        return km == "1" ? String(localized: "ein Kilometer") : String(localized: "\(km) Kilometer")
    }
}
