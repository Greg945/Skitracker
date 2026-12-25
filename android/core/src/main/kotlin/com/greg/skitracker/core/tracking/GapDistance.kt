package com.greg.skitracker.core.tracking

/**
 * Strecke zwischen zwei GPS-Punkten, zwischen denen länger nichts kam (Funkloch, gedrosseltes GPS; wie iOS 4.44). Tempo mal Zeit
 * stimmt nur, wenn man dazwischen gleichmäßig weiterfuhr. Die Luftlinie ist dagegen immer eine Untergrenze.
 */
object GapDistance {
    /** Kürzere Schritte rechnen mit dem Tempo, das ist dort genauer als die Orte, s. */
    const val SHORT_STEP = 10.0
    /** So viel länger als die Luftlinie kann der Weg im Loch höchstens gewesen sein. */
    const val MAX_DETOUR = 1.5
    /** Nach sehr langen Löchern zählt die Luftlinie erst ab dieser Länge, sonst wäre es GPS-Zittern in einer Pause, m. */
    const val MIN_JUMP = 100.0
    /** Schneller (m/s) war es kein Skifahren, sondern ein falscher Ort. */
    const val MAX_SPEED = 40.0

    /** [driven]: Strecke aus dem Tempo an beiden Enden. */
    fun limited(driven: Double, straight: Double, duration: Double): Double =
        if (duration <= SHORT_STEP || straight / duration > MAX_SPEED) driven
        else minOf(maxOf(driven, straight), straight * MAX_DETOUR)

    /** Nach einem Loch, das für eine Rechnung mit dem Tempo zu lang ist. */
    fun afterLongGap(straight: Double, duration: Double): Double =
        if (straight >= MIN_JUMP && straight / duration <= MAX_SPEED) straight else 0.0

    /** Wie lange man im Loch wohl in Bewegung war: so lange, wie die Strecke im bisherigen Schnitt dauert. So bleibt „Ø in Bewegung“ stehen. */
    fun movingTime(way: Double, duration: Double, average: Double): Double =
        if (way > 0) minOf(duration, if (average > 0) way / average else duration) else 0.0
}
