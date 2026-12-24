import Foundation

/// Strecke zwischen zwei GPS-Punkten, zwischen denen länger nichts kam (Funkloch, gedrosseltes GPS). Tempo mal Zeit stimmt nur, wenn
/// man dazwischen gleichmäßig weiterfuhr. Die Luftlinie ist dagegen immer eine Untergrenze.
nonisolated enum GapDistance {
    /// Kürzere Schritte rechnen mit dem Tempo, das ist dort genauer als die Orte, s.
    static let shortStep: TimeInterval = 10
    /// So viel länger als die Luftlinie kann der Weg im Loch höchstens gewesen sein.
    static let maxDetour = 1.5
    /// Nach sehr langen Löchern zählt die Luftlinie erst ab dieser Länge, sonst wäre es GPS-Zittern in einer Pause, m.
    static let minJump = 100.0
    /// Schneller (m/s) war es kein Skifahren, sondern ein falscher Ort.
    static let maxSpeed = 40.0

    /// `driven`: Strecke aus dem Tempo an beiden Enden.
    static func limited(driven: Double, straight: Double, duration: TimeInterval) -> Double {
        guard duration > shortStep, straight / duration <= maxSpeed else { return driven }
        return min(max(driven, straight), straight * maxDetour)
    }

    /// Nach einem Loch, das für eine Rechnung mit dem Tempo zu lang ist.
    static func afterLongGap(straight: Double, duration: TimeInterval) -> Double {
        straight >= minJump && straight / duration <= maxSpeed ? straight : 0
    }

    /// Wie lange man im Loch wohl in Bewegung war: so lange, wie die Strecke im bisherigen Schnitt dauert. So bleibt „Ø in Bewegung“ stehen.
    static func movingTime(for way: Double, duration: TimeInterval, average: Double) -> TimeInterval {
        way > 0 ? min(duration, average > 0 ? way / average : duration) : 0
    }
}
