import Foundation

/// Welche Pisten man gleich nach der Abfahrt bewerten kann. Nur die Regeln, gefragt wird im `RatingPromptService`.
nonisolated struct RatingPrompt: Hashable, Sendable {
    struct Tuning: Sendable {
        /// Kürzere Rutscher (Höhenmeter) sind keine Frage wert.
        var minDescent = 30.0
        /// Steht man nur kurz auf der Piste, geht die Abfahrt weiter. Erst nach so langer Pause (s) gilt sie als zu Ende.
        var minPause: TimeInterval = 180
        /// So viel einer Piste muss man gefahren sein, m oder Anteil an der Abfahrt.
        var minDistance = 300.0
        var minShare = 0.3
        /// Mehr Fragen auf einmal nerven.
        var maxPistes = 2
        /// So lange nach der Abfahrt wird höchstens gefragt, s.
        var validFor: TimeInterval = 30 * 60
    }

    /// Beginn der Abfahrt, damit jede nur einmal gefragt wird.
    var run: Date
    /// `Piste.groupKey`, die längste zuerst.
    var keys: [String]

    /// Die letzte Abfahrt, sobald sie sicher zu Ende ist: Man steht an, sitzt im Lift oder macht länger Pause.
    static func finishedRun(in segments: [Segment], tuning: Tuning = Tuning()) -> Int? {
        guard let index = segments.lastIndex(where: { $0.kind == .run }), segments[index].descent >= tuning.minDescent else { return nil }
        let after = segments[(index + 1)...]
        let boarded = after.contains { $0.kind == .lift || $0.kind == .queue }
        let rested = after.filter { $0.kind == .pause }.reduce(0) { $0 + $1.duration } >= tuning.minPause
        return boarded || rested ? index : nil
    }

    /// Pisten mit Nummer, auf denen man wirklich gefahren ist und die noch keine Sterne haben.
    static func pistes(of matches: [ElementMatch], numbered: Set<String>, rated: Set<String>, tuning: Tuning = Tuning()) -> [String] {
        let total = matches.reduce(0) { $0 + $1.distance }
        var distance: [String: Double] = [:]
        for m in matches { if let key = m.key, numbered.contains(key) { distance[key, default: 0] += m.distance } }
        return distance.filter { !rated.contains($0.key) && ($0.value >= tuning.minDistance || $0.value >= total * tuning.minShare) }
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .prefix(tuning.maxPistes).map(\.key)
    }
}
