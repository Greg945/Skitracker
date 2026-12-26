package com.greg.skitracker.core.learn

import com.greg.skitracker.core.domain.PisteVideo

/** Häufiger Fehler und was dagegen hilft. */
data class Mistake(val problem: String, val fix: String)

/** Eine Fassung der Animation zum Umschalten, z. B. Sturz nach hinten oder nach vorne. */
data class MotionVariant(val title: String, val motion: RiderMotion)

/** Eine Übung mit eigener Animation und, wenn es ein passendes gibt, einem echten Video. */
data class Drill(
    /** Bleibt für immer gleich: Damit wird gespeichert, was der Nutzer schon kann. */
    val id: String,
    val title: String,
    /** Wozu die Übung gut ist, ein Satz. */
    val goal: String,
    /** Wo man sie übt. */
    val terrain: String,
    val steps: List<String>,
    val mistakes: List<Mistake>,
    /** Woran man merkt, dass es sitzt. */
    val mastered: String,
    val motion: RiderMotion,
    val video: PisteVideo? = null,
    /** Sprache des Videos, falls nicht Deutsch. */
    val videoLanguage: String? = null,
    /** Nur bei mehreren Fassungen gefüllt; die erste ist [motion]. */
    val variants: List<MotionVariant> = emptyList(),
) {
    val motions: List<RiderMotion> get() = if (variants.isEmpty()) listOf(motion) else variants.map { it.motion }
}

data class Stage(val title: String, val place: String, val drills: List<Drill>)

/** Kapitel zum Nachlesen vor der ersten Übung. */
data class Chapter(val title: String, val points: List<Pair<String, String>>)

/**
 * Snowboard-Kurs für Leute, die noch nie gefahren sind. Reihenfolge nach dem Lehrplan des Deutschen Skilehrerverbands
 * (Lernebenen Grün und Blau): Gewöhnen, Fallen, Gleiten, Rutschen, Schrägfahren, Kurven.
 */
object SnowboardCourse {
    private fun video(id: String, title: String, channel: String, start: Int = 0, end: Int? = null) =
        PisteVideo("", id, start, end, PisteVideo.Coverage.FULL, title, channel)

    /** Kapitelmarken aus der Videobeschreibung (geprüft am 26.12.2026). */
    private fun beginners(start: Int, end: Int) =
        video("lpx2kH96L_A", "How to Snowboard with Real Beginners", "Malcolm Moore", start, end)

    private const val ENGLISH = "Englisch"
    private const val KNOWBOARD = "GER Knowboard"

    val chapters = listOf(
        Chapter(
            "Ausrüstung", listOf(
                "Helm und Handgelenkschützer" to "Anfänger fallen oft auf die Hände. Schützer am Handgelenk sind deshalb am Anfang fast so wichtig wie der Helm.",
                "Boots" to "Fest, aber ohne Druckstellen. Die Ferse darf beim In-die-Knie-Gehen nicht hochrutschen.",
                "Board" to "Leih dir ein weiches Anfängerboard. Stehend reicht es ungefähr bis zwischen Kinn und Nase.",
                "Gepolsterte Hose" to "Eine Schutzhose unter der Skihose macht die ersten Stunden viel angenehmer.",
            ),
        ),
        Chapter(
            "Wichtige Wörter", listOf(
                "Nose und Tail" to "Die Spitze vorne und das Ende hinten am Board.",
                "Fersenkante und Zehenkante" to "Die beiden langen Kanten. Mit ihnen bremst und lenkst du. Auf Englisch Heelside und Toeside.",
                "Falllinie" to "Der direkte Weg den Hang hinunter, so wie ein Ball rollen würde.",
                "Verkanten" to "Die Kante auf der Talseite bleibt im Schnee hängen und du fällst sofort. Deshalb gilt: belastet ist die Kante auf der Bergseite.",
            ),
        ),
        Chapter(
            "Sicher am Hang", listOf(
                "Der richtige Hang" to "Übungswiese oder sehr flache blaue Piste mit flachem Auslauf. Nicht auf einer vollen Piste anfangen.",
                "Vorrang" to "Wer von oben kommt, muss ausweichen. Vor dem Losfahren trotzdem immer nach oben schauen.",
                "Pause" to "Setz dich an den Rand, nie in die Mitte und nie hinter eine Kuppe.",
                "Fuß aus der Bindung" to "Halte das Board fest oder leg es mit der Bindung nach unten in den Schnee, sonst fährt es allein los.",
                "Skischule" to "Ein, zwei Stunden mit Lehrer bringen am Anfang am meisten. Diese Seite hilft beim Wiederholen, sie ersetzt keinen Kurs.",
            ),
        ),
        Chapter(
            "Lift fahren", listOf(
                "Vorbereiten" to "Nur der vordere Fuß ist in der Bindung. Übe zuerst das Rollern, das brauchst du beim Ein- und Aussteigen.",
                "Sessellift" to "Nose nach vorne, hinsetzen, Bügel zu. Beim Aussteigen das Board gerade stellen, den hinteren Fuß vor die hintere Bindung und gerade wegrutschen.",
                "Schlepplift" to "Den Bügel zwischen die Oberschenkel, stehen bleiben statt hinsetzen, Board flach in der Spur. Bei einem Sturz loslassen und die Spur sofort frei machen.",
                "Tipp" to "Beginne mit Förderband oder Sessellift. Der Schlepplift ist mit Snowboard am schwersten.",
            ),
        ),
    )

    val stages = listOf(
        Stage(
            "Ankommen", "Ebene Fläche", listOf(
                Drill(
                    "skating", "Rollern", "So kommst du in der Ebene und am Lift voran.", "Ganz flache Fläche",
                    listOf(
                        "Nur den vorderen Fuß in die Bindung schnallen.",
                        "Gewicht auf den vorderen Fuß, Knie leicht gebeugt.",
                        "Mit dem freien Fuß neben dem Board abstoßen, kleine Schritte. Auf welcher Seite, ist egal.",
                        "Wenn es rollt: freien Fuß vor die hintere Bindung stellen und gleiten.",
                    ),
                    listOf(
                        Mistake("Das Board rutscht seitlich weg", "Kleinere Schritte und mehr Gewicht nach vorne."),
                        Mistake("Du schaust auf deine Füße", "Such dir einen Punkt weit vorne und schau dorthin."),
                    ),
                    "Du gleitest 5 Meter mit beiden Füßen auf dem Board, ohne abzusetzen.",
                    SnowboardMotions.skating, beginners(65, 119), ENGLISH,
                ),
                Drill(
                    "falling", "Fallen und aufstehen", "Jeder fällt am Anfang oft. Richtig fallen schützt Handgelenke und Kopf.", "Flach, weicher Schnee",
                    listOf(
                        "Merkst du, dass du fällst: sofort klein machen.",
                        "Nach hinten: über den Po abrollen, Kinn zur Brust, Arme vor den Körper.",
                        "Nach vorne: auf Knie und Unterarme fallen, Hände zu Fäusten.",
                        "Zum Aufstehen das Board quer zum Hang legen, damit es nicht losrutscht.",
                        "Po nah ans Board, Fersenkante in den Schnee drücken und aufstehen. Leichter geht es oft vom Bauch aus über die Knie.",
                    ),
                    listOf(
                        Mistake("Du stützt dich mit ausgestreckten Händen ab", "Arme an den Körper. So brechen sich Anfänger am häufigsten das Handgelenk."),
                        Mistake("Beim Aufstehen rutscht das Board weg", "Es liegt nicht quer. Erst quer drehen, dann die Kante fest eindrücken."),
                    ),
                    "Du kommst auf beiden Seiten ohne Hilfe wieder hoch.",
                    SnowboardMotions.fallingBackward, video("pAuRz-QP5tM", "How to Fall Safely on a Snowboard", "SnowboardProCamp"), ENGLISH,
                    listOf(MotionVariant("Nach hinten", SnowboardMotions.fallingBackward), MotionVariant("Nach vorne", SnowboardMotions.fallingForward)),
                ),
                Drill(
                    "gliding", "Gerade gleiten", "Du lernst die Grundhaltung, die du immer brauchst.", "Sehr flach, mit langem flachen Auslauf",
                    listOf(
                        "Beide Füße einschnallen, Nose gerade nach unten.",
                        "Knie und Hüfte leicht gebeugt, Gewicht auf beiden Füßen.",
                        "Schultern über dem Board, Arme locker, Blick nach vorne.",
                        "Board flach laufen lassen und im Flachen ausrollen.",
                        "Beim nächsten Mal unterwegs tief gehen und wieder hochkommen.",
                    ),
                    listOf(
                        Mistake("Du lehnst dich nach hinten", "Klingt sicher, macht das Board aber unlenkbar. Vorderes Knie beugen, Brust über das Board."),
                        Mistake("Du bekommst Angst vor dem Tempo", "Weiter unten starten. Der Hang muss von selbst auslaufen."),
                    ),
                    "Du rollst dreimal ruhig aus, ohne zu fallen.",
                    SnowboardMotions.gliding, video("fmbRwTCoBsI", "Snowboard Kurs Teil 3: Erste Abfahrt in der Grundposition", KNOWBOARD),
                ),
            ),
        ),
        Stage(
            "Bremsen", "Flacher Übungshang", listOf(
                Drill(
                    "heel-slip", "Auf den Fersen rutschen", "Damit kommst du jeden Hang sicher hinunter und kannst immer anhalten.", "Etwas steiler als bisher, breit und frei",
                    listOf(
                        "Board quer zum Hang, Gesicht ins Tal.",
                        "Knie beugen wie auf einem Stuhl, Rücken gerade, Blick ins Tal.",
                        "Zehen ein bisschen senken: Das Board rutscht.",
                        "Zehen hochziehen: Das Board bremst.",
                        "Abwechseln: drei Meter rutschen, anhalten, drei Meter rutschen.",
                    ),
                    listOf(
                        Mistake("Du fällst nach vorne ins Tal", "Die Zehen waren zu tief und die Talkante hat gegriffen. Zehen nur wenig senken, nie ganz flach."),
                        Mistake("Das Board dreht sich weg", "Gewicht ist auf einem Fuß. Auf beide Füße gleich viel."),
                    ),
                    "Du hältst genau dort an, wo du es dir vorgenommen hast.",
                    SnowboardMotions.heelSlip, video("wE-D6gLTS8g", "Snowboardfahren lernen - Seitrutschen", "DieFamilienhotels"),
                ),
                Drill(
                    "toe-slip", "Auf den Zehen rutschen", "Dasselbe mit dem Gesicht zum Berg. Ohne diese Kante gibt es keine Kurven.", "Gleicher Hang",
                    listOf(
                        "Board quer zum Hang, Gesicht zum Berg.",
                        "Auf die Zehen stellen, Knie und Hüfte Richtung Berg schieben.",
                        "Fersen ein wenig senken: Das Board rutscht.",
                        "Fersen hochziehen: Das Board bremst.",
                        "Immer wieder über die Schulter ins Tal schauen, ob frei ist.",
                    ),
                    listOf(
                        Mistake("Du knickst in der Hüfte ein", "Hüfte nach vorne zum Berg, Oberkörper aufrecht."),
                        Mistake("Die Waden brennen", "Normal am Anfang. Drück das Schienbein gegen den Boot, statt nur auf den Zehen zu stehen."),
                    ),
                    "Du kannst auf den Zehen rutschen und anhalten wie auf den Fersen.",
                    SnowboardMotions.toeSlip, beginners(605, 944), ENGLISH,
                ),
            ),
        ),
        Stage(
            "Lenken", "Breite blaue Piste", listOf(
                Drill(
                    "traverse", "Schräg rutschen", "Du merkst, dass dein Gewicht die Richtung bestimmt.", "Breiter, leichter Hang",
                    listOf(
                        "Auf der Fersenkante quer zum Hang stehen.",
                        "Gewicht langsam auf den vorderen Fuß schieben: Du fährst schräg nach vorne.",
                        "Dorthin schauen, wo du hinwillst.",
                        "Gewicht zurück auf beide Füße und Zehen hoch: Stopp.",
                        "Das Gleiche auf der Zehenkante üben.",
                    ),
                    listOf(
                        Mistake("Du wirst zu schnell", "Weniger Gewicht nach vorne und die Kante stärker einsetzen."),
                        Mistake("Du fährst nicht dorthin, wo du willst", "Meist schaust du auf das Board. Kopf hoch, Blick zum Ziel."),
                    ),
                    "Du triffst auf beiden Kanten einen Punkt am Pistenrand.",
                    SnowboardMotions.traverse, beginners(944, 1139), ENGLISH,
                ),
                Drill(
                    "falling-leaf", "Fallendes Blatt", "Du pendelst den Hang hinunter und lenkst nur mit den Füßen.", "Breiter, leichter Hang",
                    listOf(
                        "Auf der Fersenkante schräg nach vorne fahren.",
                        "Abbremsen, Gewicht auf beide Füße.",
                        "Gewicht auf den hinteren Fuß: Du fährst schräg zurück.",
                        "Immer abwechseln, ohne die Kante zu wechseln.",
                        "Danach dasselbe auf der Zehenkante.",
                    ),
                    listOf(
                        Mistake("Du drehst den ganzen Körper", "Die Schultern bleiben über dem Board. Nur Gewicht und Blick wechseln."),
                        Mistake("Beim Wechsel fällst du", "Zuerst ganz abbremsen, dann erst das Gewicht verlagern."),
                    ),
                    "Du pendelst sechsmal hin und her, ohne zu fallen, auf beiden Kanten.",
                    SnowboardMotions.fallingLeaf, beginners(1139, 1291), ENGLISH,
                ),
                Drill(
                    "garland", "Girlande", "Eine halbe Kurve: Nose ins Tal und wieder zurück. Damit verlierst du die Angst vor der Falllinie.", "Breiter, leichter Hang",
                    listOf(
                        "Schräg auf der Fersenkante anfahren.",
                        "Gewicht nach vorne und das Board flacher stellen: Die Nose dreht ins Tal.",
                        "Kurz laufen lassen, dann Zehen hoch und das Board wieder quer stellen.",
                        "Gleich noch einmal, bis zum Pistenrand.",
                        "Zurück geht es auf der Zehenkante.",
                    ),
                    listOf(
                        Mistake("Die Nose dreht nicht ins Tal", "Mehr Gewicht nach vorne. Zurücklehnen verhindert das Drehen."),
                        Mistake("Du bremst zu spät", "Am Anfang die Nose nur ein kleines Stück drehen lassen."),
                    ),
                    "Du schaffst drei Girlanden hintereinander auf jeder Kante.",
                    SnowboardMotions.garland,
                ),
            ),
        ),
        Stage(
            "Kurven", "Leichte blaue Piste", listOf(
                Drill(
                    "first-turn", "Erste Kurve", "Du wechselst zum ersten Mal von einer Kante auf die andere.", "Leichter, breiter Hang mit wenig Leuten",
                    listOf(
                        "Langsam schräg auf der Fersenkante anfahren.",
                        "Gewicht auf den vorderen Fuß, Board flach stellen.",
                        "Warten: Das Board dreht von selbst in die Falllinie.",
                        "Erst wenn die Nose ins Tal zeigt, auf die Zehen gehen.",
                        "Dorthin schauen, wo die Kurve enden soll, quer stellen und anhalten.",
                        "Danach die andere Kurve üben: von den Zehen auf die Fersen.",
                    ),
                    listOf(
                        Mistake("Du verkantest und fällst hart", "Du bist zu früh auf die neue Kante gegangen. Warte, bis die Nose ins Tal zeigt."),
                        Mistake("Du reißt das Board mit dem hinteren Fuß herum", "Die Kurve beginnt vorne: vorderes Knie in die neue Richtung drücken."),
                        Mistake("In der Falllinie lehnst du dich zurück", "Genau dort muss das Gewicht vorne bleiben, sonst lenkt das Board nicht."),
                    ),
                    "Du schaffst beide Kurven einzeln und hältst danach an.",
                    SnowboardMotions.firstTurn, video("_qm3c8qNX24", "Snowboard Kurs Teil 6: Vom bremsen zum Kurven fahren", KNOWBOARD),
                ),
                Drill(
                    "linked-turns", "Kurven verbinden", "Jetzt fährst du wirklich Snowboard.", "Leichte blaue Piste",
                    listOf(
                        "Eine Kurve fahren, aber am Ende nicht anhalten.",
                        "Kurve zu Ende fahren, bis du langsamer wirst. So kontrollierst du das Tempo.",
                        "Board flach, Gewicht nach vorne, nächste Kurve.",
                        "Zwischen den Kurven hoch, in der Kurve tief in die Knie.",
                        "Einen Rhythmus finden und mitzählen.",
                    ),
                    listOf(
                        Mistake("Du wirst mit jeder Kurve schneller", "Fahr die Kurve weiter aus, fast ein bisschen bergauf, bevor du die nächste beginnst."),
                        Mistake("Eine Seite klappt schlechter", "Normal. Übe genau diese Kurve einzeln, mit Anhalten danach."),
                    ),
                    "Du fährst zehn Kurven hintereinander in ruhigem Tempo.",
                    SnowboardMotions.linkedTurns, video("WdkXCEX1AQM", "Snowboard Kurs Teil 7: Kurvenfahren verbessern", KNOWBOARD),
                ),
            ),
        ),
    )

    val drills: List<Drill> = stages.flatMap { it.drills }

    fun drill(id: String): Drill? = drills.firstOrNull { it.id == id }

    /** Die erste Übung, die noch nicht sitzt; null, wenn alles geschafft ist. */
    fun next(done: Set<String>): Drill? = drills.firstOrNull { it.id !in done }
}
