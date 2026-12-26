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

data class Stage(val title: String, val place: String, val drills: List<Drill>, /** Für wen die Stufe ist. */ val intro: String? = null)

/** Kapitel zum Nachlesen vor der ersten Übung. */
data class Chapter(val title: String, val points: List<Pair<String, String>>)

/**
 * Snowboard-Kurs für Leute, die noch nie gefahren sind. Reihenfolge nach dem Lehrplan des Deutschen Skilehrerverbands
 * (Lernebenen Grün und Blau): Gewöhnen, Fallen, Gleiten, Rutschen, Schrägfahren, Kurven.
 * Danach Übungen zum Festigen und für alle, die weiterwollen.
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
                    "edge-feel", "Kanten fühlen", "Im Stand lernst du, wie das Board auf Zehen und Fersen reagiert.", "Ganz flache Fläche",
                    listOf(
                        "Beide Füße einschnallen und aufstehen, Board liegt flach.",
                        "Fersen heben, bis du auf der Zehenkante stehst. Zwei Sekunden halten.",
                        "Langsam zurück auf das flache Board.",
                        "Zehen heben und die Knie beugen wie auf einem Stuhl. Zwei Sekunden halten.",
                        "Wer sich sicher fühlt: ein paar kleine Hüpfer auf der Stelle.",
                    ),
                    listOf(
                        Mistake("Du kippst sofort um", "Kleiner anfangen: Die Kante muss nur ein paar Zentimeter hoch. Am Anfang hilft eine Hand zum Festhalten."),
                        Mistake("Du beugst dich nur in der Hüfte", "Die Bewegung kommt aus Füßen und Knien. Der Oberkörper bleibt ruhig."),
                    ),
                    "Du stehst auf jeder Kante fünf Sekunden ruhig.",
                    SnowboardMotions.edgeFeel,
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
                    variants = listOf(MotionVariant("Auf den Fersen", SnowboardMotions.traverse), MotionVariant("Auf den Zehen", SnowboardMotions.traverseToes)),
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
                    variants = listOf(MotionVariant("Auf den Fersen", SnowboardMotions.fallingLeaf), MotionVariant("Auf den Zehen", SnowboardMotions.fallingLeafToes)),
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
                    variants = listOf(MotionVariant("Auf den Fersen", SnowboardMotions.garland), MotionVariant("Auf den Zehen", SnowboardMotions.garlandToes)),
                ),
            ),
        ),
        Stage(
            "Kurven", "Leichte blaue Piste", listOf(
                Drill(
                    "uphill-turn", "Kurve zum Berg", "Die zweite Hälfte jeder Kurve, einzeln geübt. So wirst du immer langsamer statt schneller.", "Leichter Hang mit viel Platz zur Seite",
                    listOf(
                        "Gerade hinunter gleiten, Board flach.",
                        "Zur Seite schauen, Gewicht leicht nach vorne.",
                        "Zehen hoch: Das Board dreht aus der Falllinie.",
                        "Nicht bremsen, sondern weiterdrehen, bis du leicht bergauf stehen bleibst.",
                        "Dasselbe zur anderen Seite: Fersen hoch, auf der Zehenkante.",
                    ),
                    listOf(
                        Mistake("Das Board rutscht nur quer weg", "Weniger Kante auf einmal, mehr Geduld. Das Board soll fahren, nicht kratzen."),
                        Mistake("Du drehst nicht weit genug", "Schau weiter zur Seite, fast den Berg hinauf. Das Board folgt dem Blick."),
                    ),
                    "Du hältst auf beiden Kanten an, ohne hart zu bremsen.",
                    SnowboardMotions.uphillTurn, variants = listOf(MotionVariant("Auf den Fersen", SnowboardMotions.uphillTurn), MotionVariant("Auf den Zehen", SnowboardMotions.uphillTurnToes)),
                ),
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
                    variants = listOf(MotionVariant("Auf die Zehen", SnowboardMotions.firstTurn), MotionVariant("Auf die Fersen", SnowboardMotions.firstTurnToHeels)),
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
        Stage(
            "Sicher werden", "Blaue Pisten", listOf(
                Drill(
                    "flex-turns", "Hoch und tief", "Mit den Knien machst du das Board leicht. Dann dreht es fast von allein.", "Leichte blaue Piste",
                    listOf(
                        "Verbundene Kurven fahren wie bisher.",
                        "Vor jeder neuen Kurve groß werden: Beine fast strecken.",
                        "In der Kurve langsam tief gehen, bis ganz zum Ende.",
                        "Laut mitsprechen: hoch, tief, hoch, tief.",
                    ),
                    listOf(
                        Mistake("Du beugst den Rücken statt der Knie", "Brust aufrecht lassen. Der Po geht nach unten, nicht nach hinten hinaus."),
                        Mistake("Du wirst ruckartig groß", "Langsam strecken, über etwa eine Sekunde."),
                    ),
                    "Man sieht von unten deutlich, wie du in jeder Kurve hoch und tief gehst.",
                    SnowboardMotions.flexTurns, video("6ikOzwE9u_s", "Drift turn with up-unweighting", "bergfex"), ENGLISH,
                ),
                Drill(
                    "turn-sizes", "Große und kleine Kurven", "Du bestimmst, wo du fährst, nicht das Board.", "Breite blaue Piste",
                    listOf(
                        "Fünf große Kurven über die halbe Piste fahren.",
                        "Dann fünf kleine Kurven, als wäre die Piste nur drei Meter breit.",
                        "Bei kleinen Kurven ruhig bleiben: Nur Beine und Board drehen, die Schultern kaum.",
                        "Von groß nach klein und zurück wechseln, ohne anzuhalten.",
                    ),
                    listOf(
                        Mistake("In kleinen Kurven wirst du zu schnell", "Das Board nach jeder Kurve weiter quer stellen."),
                        Mistake("Große Kurven werden wackelig", "Blick weit nach vorne und die Kante ruhig halten, nicht nachkorrigieren."),
                    ),
                    "Du fährst fünf große und fünf kleine Kurven direkt hintereinander.",
                    SnowboardMotions.bigTurns, video("IBconmClJks", "How to make Short Turns on a Snowboard", "Malcolm Moore"), ENGLISH, variants = listOf(MotionVariant("Groß", SnowboardMotions.bigTurns), MotionVariant("Klein", SnowboardMotions.smallTurns)),
                ),
                Drill(
                    "quick-stop", "Schnell anhalten", "Wenn plötzlich jemand vor dir steht, musst du nicht nachdenken.", "Leere blaue Piste, vorher nach oben schauen",
                    listOf(
                        "Gerade hinunter fahren, erst langsam.",
                        "Kurz groß werden und das Board mit den Beinen quer drehen.",
                        "Kante fest einsetzen und tief in die Knie gehen.",
                        "Nach dem Anhalten nach oben schauen und zum Rand fahren.",
                        "Auf beiden Kanten üben, dann mit etwas mehr Tempo.",
                    ),
                    listOf(
                        Mistake("Du kippst beim Bremsen ins Tal", "Das Board war zu flach. Kante sofort einsetzen, sobald es quer steht."),
                        Mistake("Du rutschst noch weit", "Tiefer in die Knie und mehr Kante. Das Gewicht bleibt über dem Board."),
                    ),
                    "Du stehst auf jeder Kante nach drei Boardlängen.",
                    SnowboardMotions.quickStop, video("c2RN-0BxXsY", "How to Stop / Avoid Collisions on a Snowboard", "Malcolm Moore"), ENGLISH, variants = listOf(MotionVariant("Auf den Fersen", SnowboardMotions.quickStop), MotionVariant("Auf den Zehen", SnowboardMotions.quickStopToes)),
                ),
                Drill(
                    "cat-track", "Ziehwege fahren", "Auf flachen Wegen verkanten viele und bleiben stehen. So kommst du durch.", "Flacher, breiter Weg",
                    listOf(
                        "Schon vor dem Weg Tempo mitnehmen.",
                        "Das Board fast gerade laufen lassen, Nose nur ein wenig nach links und rechts.",
                        "Immer ganz leicht auf einer Kante bleiben, der Wechsel dazwischen ist kurz.",
                        "Knie locker, Blick weit voraus.",
                        "Wirst du zu langsam: hinteren Fuß ausschnallen und rollern.",
                    ),
                    listOf(
                        Mistake("Du verkantest ganz plötzlich", "Das Board lag völlig flach und hat hin und her geschwommen. Ein kleines bisschen Kante hält es ruhig."),
                        Mistake("Du bleibst stehen", "Weniger bremsen, Board gerader. Gewicht auf beide Füße, nicht nach hinten lehnen."),
                    ),
                    "Du kommst über einen Ziehweg, ohne anzuhalten oder zu stürzen.",
                    SnowboardMotions.catTrack, video("-MHxvejcdwE", "How To Snowboard on Flat", "Hunter Percent Snowboarding"), ENGLISH,
                ),
            ),
            "Zum Üben, sobald du Kurven verbinden kannst. Die Reihenfolge ist egal.",
        ),
        Stage(
            "Für danach", "Wenn alles sitzt", listOf(
                Drill(
                    "steep-turns", "Steilere Hänge", "Mit kurzen Kurven und viel Querstellen kommst du auch steil sicher hinunter.", "Steile blaue, dann rote Piste",
                    listOf(
                        "Oben anhalten und die ersten drei Kurven planen.",
                        "Zum Tal hin lehnen: Gewicht auf den vorderen Fuß, auch wenn es sich falsch anfühlt.",
                        "Zügig durch die Falllinie auf die neue Kante.",
                        "Board ganz quer stellen, bis du langsam bist. Erst dann die nächste Kurve.",
                        "Wird es zu viel: auf der Fersenkante hinunterrutschen.",
                    ),
                    listOf(
                        Mistake("Du lehnst dich zum Berg", "Dann greift die Kante schlecht und du rutschst weg. Brust über das Board."),
                        Mistake("Du traust dich nicht in die Kurve", "Eine einzelne Kurve fahren und anhalten. Danach die nächste."),
                    ),
                    "Du fährst eine rote Piste mit gleichmäßigem Tempo.",
                    SnowboardMotions.steepTurns, video("fnE81kBF7S8", "Snowboard Kurs Teil 10: Fahren im Steilen", KNOWBOARD),
                ),
                Drill(
                    "switch", "Rückwärts fahren (Switch)", "Mit dem anderen Fuß vorne. Macht dich viel sicherer und ist nötig für Tricks.", "Sehr flache, leere Piste",
                    listOf(
                        "Mit dem fallenden Blatt anfangen und die Rückwärtsfahrt immer länger machen.",
                        "Gewicht auf den Fuß, der jetzt vorne ist.",
                        "Kopf und Schultern in die neue Fahrtrichtung drehen.",
                        "Einzelne Kurven mit Anhalten, dann verbinden.",
                        "Es fühlt sich an wie am ersten Tag. Das ist normal.",
                    ),
                    listOf(
                        Mistake("Du schaust noch in die alte Richtung", "Kinn über die andere Schulter. Der Körper folgt dem Kopf."),
                        Mistake("Das Board dreht von selbst zurück", "Gewicht lag hinten. Mehr auf den Fuß, der ins Tal zeigt."),
                    ),
                    "Du verbindest fünf Kurven mit dem Tail voraus.",
                    SnowboardMotions.switchTurns, video("e7SKudIEvU0", "How To Ride Switch On A Snowboard", "Snowboard Addiction"), ENGLISH,
                ),
                Drill(
                    "carving", "Carven", "Das Board schneidet eine schmale Linie, statt zu rutschen.", "Breite, glatte und leere blaue Piste",
                    listOf(
                        "Mit etwas Tempo flach in die Kurve fahren.",
                        "Das Board weit aufkanten: Knie und Hüfte zur Innenseite.",
                        "Nicht mit den Füßen drehen, die Form des Boards macht die Kurve.",
                        "Kante langsam lösen und über das flache Board auf die andere kippen.",
                        "Anhalten und die Spur ansehen: ein dünner Strich ist gecarvt.",
                    ),
                    listOf(
                        Mistake("Die Spur ist breit und verwischt", "Du hast das Board gedreht. Mehr Geduld und mehr Kante."),
                        Mistake("Du greifst mit der Hand in den Schnee", "Die Kante kommt aus Knien und Hüfte, der Oberkörper bleibt aufrecht."),
                        Mistake("Du wirst zu schnell", "Kurven weiter ausfahren, bis es leicht bergauf geht."),
                    ),
                    "Du siehst nach vier Kurven eine dünne Linie im Schnee.",
                    SnowboardMotions.carving, video("IWPVbL9ZyCg", "Snowboarden lernen - Carving Turn", "bergfex"),
                ),
                Drill(
                    "tail-press", "Tail Press", "Dein erster Trick: Die Nose hebt ab, du balancierst auf dem Tail.", "Flache, glatte Piste, langsam",
                    listOf(
                        "Erst im Stand üben, dann ganz langsam fahren.",
                        "Hüfte über den hinteren Fuß schieben, hinteres Knie beugen.",
                        "Vorderes Bein hochziehen, bis die Nose abhebt.",
                        "Schultern gerade über dem Board lassen und kurz halten.",
                        "Sanft zurück auf beide Füße.",
                    ),
                    listOf(
                        Mistake("Du fällst nach hinten", "Hüfte nur bis über den hinteren Fuß, nicht weiter. Oberkörper bleibt aufrecht."),
                        Mistake("Das Board dreht weg", "Es muss ganz flach liegen, ohne Kante."),
                    ),
                    "Du hältst die Nose zwei Sekunden in der Luft.",
                    SnowboardMotions.tailPress, video("P72Q5XGMyDo", "How To Nose & Tail Press On A Snowboard", "Snowboard Addiction"), ENGLISH,
                ),
                Drill(
                    "ollie", "Ollie", "Der Sprung ohne Schanze, Grundlage für fast alle Tricks.", "Flache, glatte Piste",
                    listOf(
                        "Zuerst im Stand üben, bis der Ablauf sitzt.",
                        "Geradeaus fahren, Board flach, tief in die Knie.",
                        "Gewicht nach hinten, vorderes Knie hochziehen: Das Tail biegt sich wie eine Feder.",
                        "Vom Tail abspringen und beide Knie anziehen.",
                        "Mit beiden Füßen gleichzeitig landen und abfedern.",
                    ),
                    listOf(
                        Mistake("Du kommst kaum hoch", "Erst das Gewicht nach hinten, dann springen. Nicht mit beiden Füßen gleichzeitig abdrücken."),
                        Mistake("Du landest auf dem Tail", "In der Luft das hintere Knie nachziehen, bis das Board waagrecht ist."),
                    ),
                    "Du springst über einen kleinen Schneeball, ohne ihn zu berühren.",
                    SnowboardMotions.ollie, video("DPGtt5AAUaY", "How To Ollie On A Snowboard", "Snowboard Addiction"), ENGLISH,
                ),
                Drill(
                    "half-spin", "Halbe Drehung (180)", "Springen und mit dem Tail voraus weiterfahren.", "Flache, glatte Piste",
                    listOf(
                        "Vorher müssen Ollie und Switch sitzen.",
                        "Geradeaus fahren, Board flach, tief in die Knie.",
                        "Abspringen und die Schultern ins Tal öffnen, Brust zeigt nach unten.",
                        "Die Hüfte dreht hinterher, Knie anziehen.",
                        "Flach landen, abfedern und switch weiterfahren.",
                    ),
                    listOf(
                        Mistake("Du drehst nur halb und verkantest", "Mit den Schultern früher anfangen und wirklich hochspringen. Zuerst im Stand üben."),
                        Mistake("Du landest auf einer Kante", "Knie anziehen und das Board flach auf den Schnee stellen."),
                    ),
                    "Du landest dreimal hintereinander und fährst switch weiter.",
                    SnowboardMotions.halfSpin, video("GnYAlEt-s00", "Your First Frontside 180s On A Snowboard", "Snowboard Addiction"), ENGLISH,
                ),
            ),
            "Erst, wenn du blaue Pisten ruhig hinunterkommst. Tricks immer mit Helm und Platz nach unten.",
        ),
    )

    val drills: List<Drill> = stages.flatMap { it.drills }

    fun drill(id: String): Drill? = drills.firstOrNull { it.id == id }

    /** Die erste Übung, die noch nicht sitzt; null, wenn alles geschafft ist. */
    fun next(done: Set<String>): Drill? = drills.firstOrNull { it.id !in done }
}
