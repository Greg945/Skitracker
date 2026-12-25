package com.greg.skitracker.core.crew

import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.matching.ElementMatch
import com.greg.skitracker.core.tracking.DayAnalyzer
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** Welche Pisten man gleich nach der Abfahrt bewerten kann (wie `RatingPrompt.swift`). Gefragt wird im [RatingPromptService]. */
data class RatingPrompt(
    /** Beginn der Abfahrt, damit jede nur einmal gefragt wird. */
    val run: Double,
    /** `Piste.groupKey`, die längste zuerst. */
    val keys: List<String>,
) {
    data class Tuning(
        /** Kürzere Rutscher (Höhenmeter) sind keine Frage wert. */
        val minDescent: Double = 30.0,
        /** Steht man nur kurz auf der Piste, geht die Abfahrt weiter. Erst nach so langer Pause (s) gilt sie als zu Ende. */
        val minPause: Double = 180.0,
        /** So viel einer Piste muss man gefahren sein, m oder Anteil an der Abfahrt. */
        val minDistance: Double = 300.0,
        val minShare: Double = 0.3,
        /** Mehr Fragen auf einmal nerven. */
        val maxPistes: Int = 2,
        /** So lange nach der Abfahrt wird höchstens gefragt, s. */
        val validFor: Double = 30 * 60.0,
    )

    companion object {
        /** Die letzte Abfahrt, sobald sie sicher zu Ende ist: Man steht an, sitzt im Lift oder macht länger Pause. */
        fun finishedRun(segments: List<Segment>, tuning: Tuning = Tuning()): Int? {
            val index = segments.indexOfLast { it.kind == SegmentKind.RUN }
            if (index < 0 || segments[index].descent < tuning.minDescent) return null
            val after = segments.drop(index + 1)
            val boarded = after.any { it.kind == SegmentKind.LIFT || it.kind == SegmentKind.QUEUE }
            val rested = after.filter { it.kind == SegmentKind.PAUSE }.sumOf { it.duration } >= tuning.minPause
            return index.takeIf { boarded || rested }
        }

        /** Pisten mit Nummer, auf denen man wirklich gefahren ist und die noch keine Sterne haben. */
        fun pistes(matches: List<ElementMatch>, numbered: Set<String>, rated: Set<String>, tuning: Tuning = Tuning()): List<String> {
            val total = matches.sumOf { it.distance }
            val distance = mutableMapOf<String, Double>()
            for (m in matches) m.key?.takeIf { it in numbered }?.let { distance[it] = (distance[it] ?: 0.0) + m.distance }
            return distance.entries
                .filter { it.key !in rated && (it.value >= tuning.minDistance || it.value >= total * tuning.minShare) }
                .sortedWith(compareByDescending<Map.Entry<String, Double>> { it.value }.thenBy { it.key })
                .take(tuning.maxPistes).map { it.key }
        }
    }
}

/**
 * Fragt gleich nach der Abfahrt nach Sternen für die Piste: auf der Tafel und, wenn die App nicht offen ist, mit einer
 * Mitteilung. Jede Abfahrt nur einmal, und nur Pisten ohne Sterne.
 */
class RatingPromptService(
    initialReminds: Boolean = true,
    private val saveReminds: (Boolean) -> Unit = {},
    private val now: () -> Double = { System.currentTimeMillis() / 1000.0 },
) {
    private val _current = MutableStateFlow<RatingPrompt?>(null)
    val current: StateFlow<RatingPrompt?> = _current.asStateFlow()

    private val _reminds = MutableStateFlow(initialReminds)
    /** Mitteilung; auf der Tafel stehen die Sterne immer. */
    val reminds: StateFlow<Boolean> = _reminds.asStateFlow()

    /** Schon bewertete Pisten. */
    @Volatile var rated: () -> Set<String> = { emptySet() }
    /** Mitteilung zu einer Piste zeigen (`groupKey`, ob es dieselbe Frage nach der ersten Antwort ist) bzw. zurücknehmen. */
    @Volatile var notify: (key: String, isFollowUp: Boolean) -> Unit = { _, _ -> }
    @Volatile var withdraw: () -> Unit = {}

    private var asked = Double.NEGATIVE_INFINITY
    private var askedAtDescent = 0.0
    private var lastRun: Double? = null

    fun setReminds(on: Boolean) {
        _reminds.value = on
        saveReminds(on)
        if (!on) withdraw()
    }

    /** [segments] beginnt mit der fertigen Abfahrt. [descent]: Höhenmeter des Tages bis jetzt. Rechnet, also nicht im Hauptthread. */
    fun runFinished(segments: List<Segment>, points: List<TrackPoint>, descent: Double, resort: Resort) {
        val run = segments.firstOrNull() ?: return
        synchronized(this) {
            if (run.start == lastRun) return
            lastRun = run.start
        }
        val matches = DayAnalyzer.matchFinishedRuns(segments, emptyMap(), points, resort)[run.start]?.matches ?: emptyList()
        val keys = RatingPrompt.pistes(matches, PisteCollection.numberedPistes(resort).keys, rated())
        synchronized(this) {
            if (lastRun != run.start) return   // inzwischen ist die nächste fertig oder der Tag vorbei
            withdraw()
            _current.value = if (keys.isEmpty()) null else RatingPrompt(run.start, keys)
            asked = now()
            askedAtDescent = descent
        }
        if (reminds.value) keys.firstOrNull()?.let { notify(it, false) }
    }

    /** Wer schon wieder unterwegs ist oder lange nicht geantwortet hat, wird nicht mehr nach der alten Piste gefragt. */
    fun update(descent: Double) = synchronized(this) {
        if (current.value == null) return@synchronized
        val tuning = RatingPrompt.Tuning()
        if (descent - askedAtDescent > tuning.minDescent || now() - asked > tuning.validFor) clear()
    }

    fun clear() = synchronized(this) {
        if (current.value == null) return@synchronized
        _current.value = null
        withdraw()
    }

    /** Beginn und Ende eines Skitags. */
    fun reset() = synchronized(this) {
        clear()
        lastRun = null
    }

    /** Alles beantwortet: Die Mitteilung hat ausgedient. Die Sterne auf der Tafel bleiben stehen, falls man sich vertippt hat. */
    fun ratingsChanged() {
        val prompt = current.value ?: return
        if (rated().containsAll(prompt.keys)) withdraw()
    }

    /** Sterne kamen aus der Mitteilung: nach der zweiten Piste der Abfahrt fragen, falls es eine gibt. */
    fun answeredInNotification() {
        nextKey?.let { notify(it, true) } ?: withdraw()
    }

    /** Die erste Piste ohne Sterne; null, wenn alles bewertet oder die Mitteilung ausgeschaltet ist. */
    val nextKey: String?
        get() {
            if (!reminds.value) return null
            val done = rated()
            return current.value?.keys?.firstOrNull { it !in done }
        }
}
