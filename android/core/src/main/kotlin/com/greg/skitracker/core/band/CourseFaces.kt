package com.greg.skitracker.core.band

import com.greg.skitracker.core.learn.Drill
import com.greg.skitracker.core.learn.SnowboardCourse
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** Eine Animation fürs Band. [file]: Name der `.hwt`-Datei ohne Endung, zugleich der Name des Zifferblatts am Band (linker Fuß vorne). */
data class CoursePart(val file: String, val title: String) {
    /** Mit rechtem Fuß vorne (Goofy) gibt es jede Animation gespiegelt: „G01Rollern“ zu „01-Rollern“. */
    fun file(goofy: Boolean) = if (goofy) "G" + file.replaceFirst("-", "") else file
}

/** Welche Zifferblätter zu welcher Übung des Snowboard-Kurses gehören (Gregs Dateien vom 31.12.2026). */
object CourseFaces {
    private const val HEELS = "Auf den Fersen"
    private const val TOES = "Auf den Zehen"
    private fun one(file: String) = listOf(CoursePart(file, ""))
    private fun two(first: String, firstTitle: String, second: String, secondTitle: String) = listOf(CoursePart(first, firstTitle), CoursePart(second, secondTitle))

    /** Nach `Drill.id`. Hat die Übung in der App Fassungen, stehen die Teile in derselben Reihenfolge. */
    val parts: Map<String, List<CoursePart>> = mapOf(
        "skating" to one("01-Rollern"),
        "falling" to two("02-Sturz-hinten", "Nach hinten", "02-Sturz-vorne", "Nach vorne"),
        "edge-feel" to one("03-Kanten"),
        "gliding" to one("04-Gleiten"),
        "heel-slip" to one("05-Fersen-rutschen"),
        "toe-slip" to one("06-Zehen-rutschen"),
        "traverse" to two("07-Schraeg-Fersen", HEELS, "07-Schraeg-Zehen", TOES),
        "falling-leaf" to two("08-Blatt-Fersen", HEELS, "08-Blatt-Zehen", TOES),
        "garland" to two("09-Girlande-Fersen", HEELS, "09-Girlande-Zehen", TOES),
        "uphill-turn" to two("10-Berg-Fersen", HEELS, "10-Berg-Zehen", TOES),
        "first-turn" to two("11-Kurve-Zehen", "Auf die Zehen", "11-Kurve-Fersen", "Auf die Fersen"),
        "linked-turns" to two("12-Kurven-Zehen", "Auf die Zehen", "12-Kurven-Fersen", "Auf die Fersen"),
        "flex-turns" to two("13-Hochtief-Zehen", "Auf die Zehen", "13-Hochtief-Fersen", "Auf die Fersen"),
        "turn-sizes" to two("14-Kurven-gross", "Groß", "14-Kurven-klein", "Klein"),
        "quick-stop" to two("15-Stopp-Fersen", HEELS, "15-Stopp-Zehen", TOES),
        "cat-track" to one("16-Ziehweg"),
        "steep-turns" to two("17-Steil-Zehen", "Auf die Zehen", "17-Steil-Fersen", "Auf die Fersen"),
        "switch" to two("18-Switch-Fersen", "Auf die Fersen", "18-Switch-Zehen", "Auf die Zehen"),
        "carving" to two("19-Carven-Zehen", "Auf die Zehen", "19-Carven-Fersen", "Auf die Fersen"),
        "tail-press" to one("20-Tail-Press"),
        "ollie" to one("21-Ollie"),
        "half-spin" to one("22-Drehung-180"),
    )

    val files: Set<String> = parts.values.flatten().flatMap { listOf(it.file(false), it.file(true)) }.toSet()

    fun of(drill: Drill): List<CoursePart> = parts.getValue(drill.id)

    /** Was zu dieser Übung aufs Band gehört: beide Teile, bei einteiligen Übungen dazu schon die nächste. */
    fun wanted(drill: Drill, goofy: Boolean = false): List<String> {
        val own = of(drill)
        val next = SnowboardCourse.drills.getOrNull(SnowboardCourse.drills.indexOf(drill) + 1)
        return if (own.size > 1) own.map { it.file(goofy) } else listOfNotNull(own[0], next?.let { of(it)[0] }).map { it.file(goofy) }
    }
}

/** Ein Zifferblatt am Band, wie es Gadgetbridge IMU auflistet. */
data class BandFace(val id: String, val name: String, val active: Boolean = false, val factory: Boolean = false) {
    companion object {
        /** null, wenn der Text keine Liste ist. */
        fun parse(json: String?): List<BandFace>? = runCatching {
            Json.parseToJsonElement(json!!).jsonArray.map { e ->
                val o = e.jsonObject
                fun flag(key: String) = o[key]?.jsonPrimitive?.booleanOrNull ?: false
                BandFace(o.getValue("id").jsonPrimitive.content, o["name"]?.jsonPrimitive?.contentOrNull.orEmpty(), flag("active"), flag("factory"))
            }
        }.getOrNull()
    }
}

/**
 * Entscheidet aus der Liste des Bands den nächsten einzelnen Auftrag. Gelöscht werden nur Zifferblätter aus `own`, also solche,
 * die Skitracker selbst installiert hat, und solche, die der Nutzer ausdrücklich freigegeben hat.
 */
object FacePlanner {
    /** So viele Zifferblätter passen aufs Band 8, mit den beiden vom Werk (Angabe von Greg). */
    const val CAPACITY = 5

    sealed interface Step {
        data class Install(val file: String) : Step
        data class Activate(val id: String) : Step
        data class Delete(val id: String) : Step
        data object Done : Step
        data object NoSpace : Step
    }

    /** Das Zifferblatt für die normale Anzeige: „ski-kombi“, sonst das zuletzt benutzte fremde. Es wird nie gelöscht. */
    fun home(faces: List<BandFace>, own: Set<String>, last: String?): BandFace? {
        val others = faces.filter { it.id !in own }
        return others.firstOrNull { "kombi" in it.name.lowercase() } ?: others.firstOrNull { it.id == last } ?: others.firstOrNull { it.active }
            ?: others.firstOrNull { !it.factory } ?: others.firstOrNull()
    }

    /** Plätze für Animationen. */
    fun slots(faces: List<BandFace>, own: Set<String>, capacity: Int) = (capacity - faces.count { it.id !in own }).coerceAtLeast(0)

    /**
     * [own]: ID → Datei der selbst installierten. [show]: was zu sehen sein soll. [wanted]: was außerdem bereitliegen soll, Wichtiges zuerst.
     * [approved]: fremde IDs, deren Löschen der Nutzer bestätigt hat.
     */
    fun next(
        faces: List<BandFace>, own: Map<String, String>, show: String, wanted: List<String>, home: BandFace?,
        capacity: Int = CAPACITY, approved: Set<String> = emptySet(),
    ): Step {
        faces.firstOrNull { it.id in approved && !it.factory && it.id != home?.id }?.let { return if (!it.active) Step.Delete(it.id) else goHome(home) }
        val slots = slots(faces, own.keys, capacity)
        if (slots == 0) return Step.NoSpace
        val keep = (listOf(show) + wanted).distinct().take(slots)
        val mine = faces.filter { it.id in own }
        val kept = keep.mapNotNull { file -> mine.filter { own[it.id] == file }.let { same -> same.firstOrNull { it.active } ?: same.firstOrNull() } }
        val old = mine - kept.toSet()
        val shown = kept.firstOrNull { own[it.id] == show }
        if (shown != null) {
            if (!shown.active) return Step.Activate(shown.id)
            old.firstOrNull()?.let { return Step.Delete(it.id) }
            return keep.firstOrNull { file -> kept.none { own[it.id] == file } }?.let { Step.Install(it) } ?: Step.Done
        }
        // Ist noch ein Platz frei, kommt erst das neue und dann geht das alte. Zwei alte (beide Teile einer Übung) oder ein volles Band:
        // zur normalen Anzeige wechseln und alle alten löschen. Ist die schon zu sehen, stört das Löschen niemanden.
        val clearing = old.size >= 2 || faces.size >= capacity || mine.none { it.active }
        if (clearing && old.isNotEmpty()) return if (old.any { it.active }) goHome(home) else Step.Delete(old[0].id)
        return Step.Install(show)
    }

    private fun goHome(home: BandFace?): Step = home?.let { Step.Activate(it.id) } ?: Step.NoSpace
}

/** Seite „Übung“ der Musik-Ansicht. [level]: Balken 0–100, wie weit man im Kurs ist. */
data class CoursePage(val title: String, val subtitle: String, val level: Int)

/** Was eine Taste am Band im Kurs auslöst. */
enum class CourseInput { NEXT, PREVIOUS, PART }

/**
 * Musik-Ansicht im Kurs: Lauter = nächste Übung, Leiser = vorige, Play/Pause = anderer Teil. Lauter und Leiser meldet das Band nur
 * als neuen Stand des Balkens, die Richtung ergibt sich aus dem Vergleich mit dem letzten.
 */
class CourseRemote {
    private var level: Int? = null

    fun music(page: CoursePage): Map<String, Any> {
        level = page.level
        return mapOf("title" to BandDisplay.clean(page.title), "subtitle" to BandDisplay.clean(page.subtitle), "state" to 3, "volume" to page.level, "volumeMax" to 100)
    }

    /** [alone]: Es gibt nur diese Seite, dann wechseln auch Vor und Zurück die Übung. */
    fun input(event: String, value: String?, alone: Boolean = false): CourseInput? = when (event) {
        "volume" -> value?.toIntOrNull()?.let { new ->
            val old = level
            level = new
            if (old == null || new == old) null else if (new > old) CourseInput.NEXT else CourseInput.PREVIOUS
        }
        "button" -> when (value) {
            "play", "pause" -> CourseInput.PART
            "next" -> CourseInput.NEXT.takeIf { alone }
            "previous" -> CourseInput.PREVIOUS.takeIf { alone }
            else -> null
        }
        else -> null
    }
}
