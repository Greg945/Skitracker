package com.greg.skitracker.core.learn

/**
 * Abläufe der Übungen. Zwei Regeln, die [SnowboardCourseTest] prüft, damit keine Animation etwas Falsches zeigt:
 * Belastet ist immer die Kante auf der Bergseite, und das Board rutscht nie gegen die belastete Kante (Verkanten).
 */
internal object SnowboardMotions {
    val skating = RiderMotion(
        duration = 5.6, slope = 1.5, viewWidth = 3.2, bestView = Viewpoint.SIDE,
        captions = listOf(
            0.0 to "Vorderer Fuß fest, hinterer Fuß frei: Gewicht nach vorne",
            0.7 to "Mit dem hinteren Fuß abstoßen, kleine Schritte",
            2.9 to "Hinteren Fuß vor die hintere Bindung stellen und gleiten",
            4.6 to "Auslaufen lassen, Blick bleibt vorne",
        ),
        yaw = Track.constant(0.0), heading = Track.constant(0.0),
        speed = Track(0.0 to 0.0, 0.7 to 0.0, 1.2 to 1.0, 1.7 to 0.7, 2.2 to 1.5, 2.8 to 1.4, 4.6 to 1.0, 5.6 to 0.2),
        edge = Track.constant(0.0),
        bend = Track(0.0 to 0.4, 0.7 to 0.6, 2.4 to 0.6, 3.0 to 0.4),
        weight = Track(0.0 to 0.8, 2.6 to 0.9, 3.2 to 0.2),
        foot = FootTrack(
            along = Track(0.0 to -0.05, 0.6 to 0.05, 1.2 to -0.45, 1.7 to 0.05, 2.2 to -0.45, 2.9 to -0.16),
            side = Track(0.0 to 0.40, 2.3 to 0.40, 2.9 to 0.0),
            height = Track(0.0 to 0.09, 0.6 to 0.09, 1.2 to 0.10, 1.45 to 0.24, 1.7 to 0.09, 2.2 to 0.10, 2.55 to 0.28, 2.9 to 0.12),
        ),
    )

    val fallingBackward = RiderMotion(
        duration = 9.0, slope = 9.0, viewWidth = 3.0, bestView = Viewpoint.SIDE,
        captions = listOf(
            0.0 to "Du verlierst das Gleichgewicht nach hinten",
            0.8 to "Klein machen: tief in die Knie, Arme vor die Brust",
            1.7 to "Über den Po abrollen, Kinn zur Brust, nicht mit den Händen abstützen",
            3.4 to "Aufsetzen, Board quer zum Hang stellen",
            4.8 to "Mit dem Po nah ans Board rutschen",
            6.0 to "Fersenkante in den Schnee drücken, Gewicht über das Board und aufstehen",
        ),
        yaw = Track.constant(90.0), heading = Track.constant(0.0), speed = Track.constant(0.0),
        edge = Track(0.0 to -14.0, 1.6 to -14.0, 2.4 to -38.0, 3.2 to -38.0, 4.2 to -20.0, 9.0 to -18.0),
        bend = Track(0.0 to 0.3, 0.8 to 0.35, 1.6 to 1.0, 2.2 to 1.0, 3.0 to 0.55, 4.0 to 0.35, 4.8 to 0.35, 5.8 to 1.0, 6.4 to 1.0, 8.0 to 0.35),
        look = Track.constant(20.0),
        sit = Track(1.3 to 0.0, 2.1 to 1.0, 6.0 to 1.0, 7.5 to 0.0),
        recline = Track(0.0 to 0.0, 0.7 to 0.18, 1.6 to 0.0, 2.6 to 1.0, 3.2 to 1.0, 4.2 to 0.0),
        tuck = Track(0.5 to 0.0, 1.3 to 1.0, 3.5 to 1.0, 4.6 to 0.0),
    )

    val fallingForward = RiderMotion(
        duration = 9.0, slope = 9.0, viewWidth = 3.0, bestView = Viewpoint.SIDE,
        captions = listOf(
            0.0 to "Du verlierst das Gleichgewicht nach vorne",
            0.8 to "Klein machen: in die Knie, Hände zu Fäusten",
            1.6 to "Auf Knie und Unterarme fallen, nicht auf die ausgestreckten Hände",
            3.4 to "Auf die Knie aufrichten, Board liegt quer hinter dir",
            5.0 to "Mit den Fäusten abstützen, Zehenkante in den Schnee drücken",
            6.4 to "Gewicht über die Zehen bringen und aufstehen",
        ),
        yaw = Track.constant(-90.0), heading = Track.constant(0.0), speed = Track.constant(0.0),
        edge = Track(0.0 to 12.0, 1.2 to 14.0, 2.1 to 74.0, 5.9 to 74.0, 7.2 to 22.0, 9.0 to 16.0),
        bend = Track(0.0 to 0.3, 0.8 to 0.4, 1.5 to 0.9, 6.0 to 1.0, 8.2 to 0.35),
        look = Track.constant(-170.0),
        // Unter 0 kippt der Oberkörper nach vorne: So sieht man den Sturz kommen.
        recline = Track(0.0 to -0.1, 0.8 to -0.6, 1.6 to -0.9, 2.3 to 0.0),
        tuck = Track(0.5 to 0.0, 1.3 to 1.0, 3.3 to 1.0, 4.3 to 0.0),
        kneel = Track(1.2 to 0.0, 2.1 to 1.0, 5.9 to 1.0, 7.4 to 0.0),
        prop = Track(1.5 to 0.0, 2.4 to 1.0, 3.3 to 1.0, 4.4 to 0.0, 4.9 to 0.0, 5.7 to 0.8, 6.0 to 0.8, 6.9 to 0.0),
    )

    val gliding = RiderMotion(
        duration = 6.4, slope = 7.0, viewWidth = 3.2, bestView = Viewpoint.SIDE,
        captions = listOf(
            0.0 to "Nose zeigt gerade hinunter, Board liegt flach",
            1.6 to "Knie locker, Gewicht auf beiden Füßen, Blick weit voraus",
            3.4 to "Einmal tief gehen und wieder hoch, Board bleibt flach",
            5.0 to "Im flachen Auslauf ausrollen lassen",
        ),
        yaw = Track.constant(0.0), heading = Track.constant(0.0),
        speed = Track(0.0 to 0.0, 2.0 to 1.8, 4.6 to 2.2, 6.4 to 0.1),
        edge = Track.constant(0.0),
        bend = Track(0.0 to 0.3, 3.2 to 0.35, 4.0 to 0.85, 4.8 to 0.3),
        weight = Track.constant(0.1),
    )

    val heelSlip = RiderMotion(
        duration = 7.2, slope = 15.0, viewWidth = 3.2,
        captions = listOf(
            0.0 to "Quer zum Hang auf der Fersenkante stehen, Blick ins Tal",
            1.0 to "Zehen etwas senken: Das Board rutscht langsam",
            3.0 to "Zehen hochziehen: Du bremst",
            4.2 to "Wieder etwas senken und rutschen",
            6.0 to "Zehen hoch und anhalten",
        ),
        yaw = Track.constant(90.0), heading = Track.constant(0.0),
        speed = Track(0.0 to 0.0, 1.1 to 0.0, 1.9 to 0.9, 3.0 to 0.9, 3.8 to 0.0, 4.2 to 0.0, 5.0 to 0.9, 6.0 to 0.9, 6.7 to 0.0),
        edge = Track(0.0 to -26.0, 1.0 to -26.0, 1.8 to -11.0, 3.0 to -11.0, 3.7 to -28.0, 4.2 to -28.0, 5.0 to -11.0, 6.0 to -11.0, 6.7 to -28.0),
        bend = Track(0.0 to 0.35, 3.0 to 0.35, 3.7 to 0.55, 4.6 to 0.35, 6.0 to 0.35, 6.7 to 0.55),
    )

    val toeSlip = RiderMotion(
        duration = 7.2, slope = 15.0, viewWidth = 3.2,
        captions = listOf(
            0.0 to "Quer zum Hang auf den Zehen stehen, Gesicht zum Berg",
            1.0 to "Fersen etwas senken: Das Board rutscht langsam",
            3.0 to "Knie Richtung Berg, Fersen hoch: Du bremst",
            4.2 to "Über die Schulter schauen und weiter rutschen",
            6.0 to "Fersen hoch und anhalten",
        ),
        yaw = Track.constant(-90.0), heading = Track.constant(0.0),
        speed = Track(0.0 to 0.0, 1.1 to 0.0, 1.9 to 0.8, 3.0 to 0.8, 3.8 to 0.0, 4.2 to 0.0, 5.0 to 0.8, 6.0 to 0.8, 6.7 to 0.0),
        edge = Track(0.0 to 26.0, 1.0 to 26.0, 1.8 to 11.0, 3.0 to 11.0, 3.7 to 28.0, 4.2 to 28.0, 5.0 to 11.0, 6.0 to 11.0, 6.7 to 28.0),
        bend = Track(0.0 to 0.35, 3.0 to 0.35, 3.7 to 0.5, 4.6 to 0.35, 6.0 to 0.35, 6.7 to 0.5),
        look = Track(0.0 to -140.0, 3.9 to -140.0, 4.6 to -60.0, 6.0 to -60.0, 6.8 to -140.0),
    )

    val traverse = RiderMotion(
        duration = 6.8, slope = 14.0, viewWidth = 3.9,
        captions = listOf(
            0.0 to "Auf der Fersenkante stehen",
            0.8 to "Gewicht auf den vorderen Fuß: Es geht schräg los",
            2.4 to "Blick dorthin, wo du hinwillst",
            4.6 to "Gewicht wieder auf beide Füße, Zehen hoch: Stopp",
        ),
        yaw = Track(0.0 to 90.0, 0.8 to 90.0, 1.8 to 76.0, 4.6 to 76.0, 5.6 to 90.0),
        heading = Track(0.0 to 40.0, 0.8 to 40.0, 1.8 to 58.0, 4.6 to 58.0, 5.6 to 40.0),
        speed = Track(0.0 to 0.0, 0.9 to 0.0, 2.2 to 1.2, 4.6 to 1.2, 5.7 to 0.0),
        edge = Track(0.0 to -24.0, 0.8 to -24.0, 1.7 to -13.0, 4.6 to -13.0, 5.5 to -28.0),
        weight = Track(0.0 to 0.0, 0.8 to 0.0, 1.6 to 0.7, 4.4 to 0.7, 5.3 to 0.0),
        look = Track.constant(60.0),
        bend = Track(0.0 to 0.35, 4.6 to 0.35, 5.5 to 0.55),
    )

    val fallingLeaf = RiderMotion(
        duration = 9.6, slope = 14.0, viewWidth = 3.9,
        captions = listOf(
            0.0 to "Gewicht auf den vorderen Fuß: schräg in die eine Richtung",
            2.6 to "Gewicht auf beide Füße, kurz bremsen",
            3.4 to "Gewicht auf den hinteren Fuß: schräg zurück",
            6.4 to "Wieder abbremsen, die Kante bleibt dieselbe",
            7.2 to "Und erneut nach vorne, wie ein Blatt im Wind",
        ),
        yaw = Track(0.0 to 90.0, 0.8 to 78.0, 2.4 to 78.0, 3.4 to 90.0, 4.2 to 102.0, 6.2 to 102.0, 7.2 to 90.0, 8.0 to 78.0, 9.6 to 78.0),
        heading = Track(0.0 to 52.0, 2.6 to 52.0, 3.4 to 0.0, 4.2 to -52.0, 6.3 to -52.0, 7.2 to 0.0, 8.0 to 52.0),
        speed = Track(0.0 to 0.0, 1.0 to 1.2, 2.4 to 1.2, 3.4 to 0.2, 4.4 to 1.2, 6.2 to 1.2, 7.2 to 0.2, 8.2 to 1.2, 9.6 to 1.0),
        edge = Track(0.0 to -22.0, 0.8 to -13.0, 2.4 to -13.0, 3.3 to -24.0, 4.2 to -13.0, 6.2 to -13.0, 7.1 to -24.0, 8.0 to -13.0),
        weight = Track(0.0 to 0.2, 0.8 to 0.7, 2.4 to 0.7, 3.4 to 0.0, 4.2 to -0.7, 6.2 to -0.7, 7.2 to 0.0, 8.0 to 0.7),
        look = Track(0.0 to 60.0, 2.6 to 60.0, 3.8 to -60.0, 6.4 to -60.0, 7.6 to 60.0),
    )

    val garland = RiderMotion(
        duration = 8.6, slope = 13.0, viewWidth = 4.2,
        captions = listOf(
            0.0 to "Schräg auf der Fersenkante fahren",
            1.2 to "Gewicht nach vorne, Board flacher: Die Nose dreht talwärts",
            2.4 to "Bevor es schnell wird: Zehen hoch, Board wieder quer",
            4.2 to "Weiter schräg fahren",
            5.0 to "Noch einmal: nach vorne, Nose ins Tal",
            6.2 to "Und wieder quer stellen und bremsen",
        ),
        yaw = Track(0.0 to 76.0, 1.2 to 76.0, 2.4 to 34.0, 3.6 to 82.0, 5.0 to 76.0, 6.2 to 30.0, 7.4 to 90.0),
        heading = Track(0.0 to 60.0, 1.2 to 60.0, 2.5 to 32.0, 3.9 to 58.0, 5.0 to 60.0, 6.3 to 28.0, 7.7 to 45.0),
        speed = Track(0.0 to 1.0, 1.2 to 1.1, 2.4 to 1.9, 3.7 to 1.0, 5.0 to 1.1, 6.2 to 1.9, 7.8 to 0.0),
        edge = Track(0.0 to -14.0, 1.2 to -14.0, 1.9 to -5.0, 2.5 to -5.0, 3.3 to -22.0, 4.2 to -14.0, 5.0 to -14.0, 5.7 to -5.0, 6.3 to -5.0, 7.2 to -28.0),
        weight = Track(0.0 to 0.2, 1.2 to 0.3, 1.8 to 0.8, 2.5 to 0.6, 3.4 to 0.0, 5.0 to 0.3, 5.6 to 0.8, 6.3 to 0.6, 7.2 to 0.0),
        bend = Track(0.0 to 0.35, 2.4 to 0.3, 3.3 to 0.6, 4.4 to 0.35, 6.2 to 0.3, 7.2 to 0.6),
        look = Track(0.0 to 60.0, 1.2 to 40.0, 2.4 to 60.0, 5.0 to 40.0, 6.2 to 65.0),
    )

    val firstTurn = RiderMotion(
        duration = 7.6, slope = 12.0, viewWidth = 4.2,
        captions = listOf(
            0.0 to "Schräg auf der Fersenkante anfahren",
            1.1 to "Gewicht auf den vorderen Fuß, Board flach stellen",
            2.3 to "Geduld: Das Board dreht von selbst in die Falllinie",
            3.3 to "Erst jetzt auf die Zehen, Blick aus der Kurve heraus",
            5.2 to "Gewicht auf beide Füße, quer stellen und anhalten",
        ),
        yaw = Track(0.0 to 76.0, 1.2 to 76.0, 3.2 to 0.0, 5.0 to -72.0, 6.4 to -88.0),
        heading = Track(0.0 to 62.0, 1.2 to 62.0, 3.4 to 6.0, 5.4 to -50.0, 6.6 to -52.0),
        speed = Track(0.0 to 1.1, 1.2 to 1.2, 3.2 to 2.2, 4.8 to 1.8, 6.8 to 0.0),
        edge = Track(0.0 to -14.0, 1.1 to -14.0, 1.8 to 0.0, 3.2 to 0.0, 4.4 to 18.0, 5.4 to 18.0, 6.4 to 27.0),
        weight = Track(0.0 to 0.2, 1.1 to 0.3, 1.7 to 0.9, 3.2 to 0.7, 4.6 to 0.0),
        bend = Track(0.0 to 0.35, 1.6 to 0.2, 3.2 to 0.3, 4.6 to 0.55),
        look = Track(0.0 to 60.0, 1.2 to 40.0, 2.4 to -10.0, 4.0 to -70.0),
    )

    val traverseToes = traverse.mirrored(
        listOf(
            0.0 to "Auf der Zehenkante stehen, Gesicht zum Berg",
            0.8 to "Gewicht auf den vorderen Fuß: Es geht schräg los",
            2.4 to "Über die Schulter dorthin schauen, wo du hinwillst",
            4.6 to "Gewicht wieder auf beide Füße, Fersen hoch: Stopp",
        ),
    )

    val fallingLeafToes = fallingLeaf.mirrored(
        listOf(
            0.0 to "Auf den Zehen: Gewicht auf den vorderen Fuß, schräg los",
            2.6 to "Gewicht auf beide Füße, kurz bremsen",
            3.4 to "Gewicht auf den hinteren Fuß: schräg zurück",
            6.4 to "Wieder abbremsen, du bleibst auf den Zehen",
            7.2 to "Und erneut nach vorne, wie ein Blatt im Wind",
        ),
    )

    val garlandToes = garland.mirrored(
        listOf(
            0.0 to "Schräg auf der Zehenkante fahren",
            1.2 to "Gewicht nach vorne, Board flacher: Die Nose dreht talwärts",
            2.4 to "Bevor es schnell wird: Fersen hoch, Board wieder quer",
            4.2 to "Weiter schräg fahren",
            5.0 to "Noch einmal: nach vorne, Nose ins Tal",
            6.2 to "Und wieder quer stellen und bremsen",
        ),
    )

    val firstTurnToHeels = firstTurn.mirrored(
        listOf(
            0.0 to "Schräg auf der Zehenkante anfahren",
            1.1 to "Gewicht auf den vorderen Fuß, Board flach stellen",
            2.3 to "Geduld: Das Board dreht von selbst in die Falllinie",
            3.3 to "Erst jetzt auf die Fersen, Blick aus der Kurve heraus",
            5.2 to "Gewicht auf beide Füße, quer stellen und anhalten",
        ),
    )

    val edgeFeel = RiderMotion(
        duration = 8.6, slope = 1.5, viewWidth = 3.0,
        captions = listOf(
            0.0 to "Im Flachen stehen, beide Füße fest, Board liegt flach",
            1.2 to "Fersen heben: Du stehst auf der Zehenkante",
            3.4 to "Fersen langsam wieder absenken",
            4.8 to "Zehen heben, Knie beugen: Du stehst auf der Fersenkante",
            7.0 to "Zehen langsam wieder absenken",
        ),
        yaw = Track.constant(0.0), heading = Track.constant(0.0), speed = Track.constant(0.0),
        edge = Track(0.0 to 0.0, 1.2 to 0.0, 2.2 to 18.0, 3.4 to 18.0, 4.4 to 0.0, 4.8 to 0.0, 5.8 to -18.0, 7.0 to -18.0, 8.0 to 0.0),
        bend = Track(0.0 to 0.3, 1.2 to 0.3, 2.2 to 0.4, 4.4 to 0.3, 5.8 to 0.6, 7.0 to 0.6, 8.0 to 0.3),
    )

    val uphillTurn = RiderMotion(
        duration = 5.8, slope = 9.0, viewWidth = 3.8,
        captions = listOf(
            0.0 to "Gerade hinunter gleiten, Board liegt flach",
            1.4 to "Zehen hoch, Blick zur Seite: Das Board dreht aus der Falllinie",
            3.4 to "Weiter drehen, bis du bergauf stehen bleibst",
        ),
        yaw = Track(0.0 to 0.0, 1.4 to 0.0, 3.6 to 98.0),
        heading = Track(0.0 to 0.0, 1.6 to 0.0, 4.0 to 76.0),
        speed = Track(0.0 to 0.8, 1.4 to 1.9, 2.8 to 1.7, 4.4 to 0.0),
        edge = Track(0.0 to 0.0, 1.5 to 0.0, 2.3 to -15.0, 4.2 to -24.0),
        weight = Track(0.0 to 0.2, 1.4 to 0.6, 3.4 to 0.1),
        bend = Track(0.0 to 0.3, 1.4 to 0.25, 3.0 to 0.55),
        look = Track(0.0 to 0.0, 1.2 to 0.0, 2.2 to 70.0),
    )

    val uphillTurnToes = uphillTurn.mirrored(
        listOf(
            0.0 to "Gerade hinunter gleiten, Board liegt flach",
            1.4 to "Fersen hoch, Blick zur Seite: Das Board dreht aus der Falllinie",
            3.4 to "Weiter drehen, bis du bergauf stehen bleibst",
        ),
    )

    val quickStop = RiderMotion(
        duration = 5.2, slope = 11.0, viewWidth = 3.8,
        captions = listOf(
            0.0 to "Gerade hinunter, etwas Tempo aufnehmen",
            1.3 to "Kurz groß machen und das Board schnell quer drehen",
            2.0 to "Zehen hoch, tief in die Knie: Die Fersenkante bremst",
            3.4 to "Stehen bleiben und nach oben schauen, wer kommt",
        ),
        yaw = Track(0.0 to 0.0, 1.6 to 0.0, 2.2 to 90.0),
        heading = Track.constant(0.0),
        speed = Track(0.0 to 1.8, 1.7 to 2.6, 3.2 to 0.0),
        edge = Track(0.0 to 0.0, 1.9 to 0.0, 2.7 to -34.0, 3.4 to -34.0, 4.4 to -26.0),
        weight = Track(0.0 to 0.2, 1.4 to 0.4, 2.2 to 0.0),
        bend = Track(0.0 to 0.4, 1.1 to 0.45, 1.6 to 0.05, 2.7 to 0.9, 3.4 to 0.8, 4.4 to 0.35),
        look = Track(0.0 to 0.0, 3.4 to 0.0, 4.4 to 120.0),
    )

    val quickStopToes = quickStop.mirrored(
        listOf(
            0.0 to "Gerade hinunter, etwas Tempo aufnehmen",
            1.3 to "Kurz groß machen und das Board schnell quer drehen",
            2.0 to "Fersen hoch, tief in die Knie: Die Zehenkante bremst",
            3.4 to "Stehen bleiben und nach oben schauen, wer kommt",
        ),
    )

    /**
     * Zwei verbundene Kurven, nahtlos als Schleife. Sie beginnen schräg auf der Fersenkante. Zeitpunkte der [captions]
     * zählen in Kurven: 0 bis 1 ist die Kurve auf die Zehen, 1 bis 2 die auf die Fersen.
     */
    private fun turns(
        seconds: Double, slope: Double, viewWidth: Double, slow: Double, fast: Double, captions: List<Pair<Double, String>>,
        /** Wie weit die Nose und die Fahrtrichtung aus der Falllinie drehen; der Unterschied ist das Rutschen. */
        nose: Double = 62.0, travel: Double = 54.0,
        grip: Double = 18.0, tall: Double = 0.2, deep: Double = 0.6,
    ): RiderMotion {
        fun track(vararg turn: Pair<Double, (Double) -> Double>) =
            Track(*listOf(0, 1).flatMap { k -> turn.map { (at, value) -> (k + at) * seconds to value(if (k == 0) 1.0 else -1.0) } }.toTypedArray())
        return RiderMotion(
            duration = 2 * seconds, slope = slope, viewWidth = viewWidth, captions = captions.map { (at, text) -> at * seconds to text },
            yaw = track(0.0 to { it * nose }, 0.41 to { 0.0 }, 0.82 to { -it * nose }),
            heading = track(0.04 to { it * travel }, 0.48 to { it * travel * 0.07 }, 0.91 to { -it * travel }),
            speed = track(0.0 to { slow }, 0.41 to { fast }, 0.86 to { slow }),
            edge = track(0.0 to { -it * grip }, 0.12 to { 0.0 }, 0.41 to { 0.0 }, 0.66 to { it * grip }),
            weight = track(0.0 to { 0.1 }, 0.1 to { 0.8 }, 0.41 to { 0.7 }, 0.68 to { 0.0 }),
            bend = track(0.0 to { deep }, 0.14 to { tall }, 0.41 to { tall + 0.1 }, 0.68 to { deep }),
            look = track(0.0 to { it * 55 }, 0.12 to { it * 20 }, 0.41 to { -it * 50 }, 0.86 to { -it * 60 }),
        )
    }

    val linkedTurns = turns(
        seconds = 4.6, slope = 12.0, viewWidth = 4.6, slow = 1.5, fast = 2.2,
        captions = listOf(
            0.0 to "Board flach, Gewicht nach vorne",
            0.36 to "Durch die Falllinie, dann auf die Zehen",
            0.76 to "Auf den Zehen zu Ende fahren, bis du langsamer wirst",
            1.0 to "Board flach, Gewicht nach vorne",
            1.36 to "Durch die Falllinie, dann auf die Fersen",
            1.76 to "Auf den Fersen zu Ende fahren, bis du langsamer wirst",
        ),
    )

    val flexTurns = turns(
        seconds = 4.6, slope = 12.0, viewWidth = 4.2, slow = 1.5, fast = 2.2, tall = 0.0, deep = 0.95,
        captions = listOf(
            0.0 to "Groß werden: Das Board wird leicht und dreht von selbst",
            0.4 to "Auf die Zehen und langsam tief gehen",
            0.76 to "Ganz tief, Druck auf der Kante halten",
            1.0 to "Wieder groß werden und das Board flach stellen",
            1.4 to "Auf die Fersen und langsam tief gehen",
            1.76 to "Ganz tief, Druck auf der Kante halten",
        ),
    )

    val bigTurns = turns(
        seconds = 6.6, slope = 12.0, viewWidth = 5.4, slow = 1.7, fast = 2.9, nose = 74.0, travel = 64.0,
        captions = listOf(
            0.0 to "Board flach und Zeit lassen",
            0.38 to "Langsam auf die Zehen, Blick weit nach vorne",
            0.74 to "Kurve ganz ausfahren, über die halbe Piste",
            1.0 to "Board flach und Zeit lassen",
            1.38 to "Langsam auf die Fersen, Blick weit nach vorne",
            1.74 to "Kurve ganz ausfahren, über die halbe Piste",
        ),
    )

    val smallTurns = turns(
        seconds = 2.6, slope = 12.0, viewWidth = 4.2, slow = 1.5, fast = 1.9, nose = 52.0, travel = 40.0, tall = 0.25,
        captions = listOf(
            0.0 to "Flach und gleich weiter",
            0.36 to "Kurz auf die Zehen",
            1.0 to "Flach und gleich weiter",
            1.36 to "Kurz auf die Fersen",
        ),
    )

    val catTrack = turns(
        seconds = 3.2, slope = 4.0, viewWidth = 4.2, slow = 1.9, fast = 2.0, nose = 18.0, travel = 9.0, grip = 7.0, tall = 0.3, deep = 0.4,
        captions = listOf(
            0.0 to "Sanft zur anderen Kante wechseln, Tempo behalten",
            0.4 to "Ganz leicht auf die Zehenkante, Nose fast geradeaus",
            1.0 to "Sanft zur anderen Kante wechseln, Tempo behalten",
            1.4 to "Ganz leicht auf die Fersenkante, Nose fast geradeaus",
        ),
    )

    val steepTurns = turns(
        seconds = 3.4, slope = 23.0, viewWidth = 4.2, slow = 0.9, fast = 2.3, nose = 86.0, travel = 70.0, grip = 27.0, tall = 0.35, deep = 0.8,
        captions = listOf(
            0.0 to "Mutig nach vorne: Gewicht auf den vorderen Fuß",
            0.36 to "Zügig durch die Falllinie auf die Zehen",
            0.72 to "Board ganz quer: Hier wirst du langsam",
            1.0 to "Mutig nach vorne: Gewicht auf den vorderen Fuß",
            1.36 to "Zügig durch die Falllinie auf die Fersen",
            1.72 to "Board ganz quer: Hier wirst du langsam",
        ),
    )

    val switchTurns = linkedTurns.switched(
        listOf(
            0.0 to "Tail voraus: Board flach, Gewicht auf den Fuß, der jetzt vorne ist",
            1.7 to "Durch die Falllinie, dann auf die Fersen",
            3.5 to "Auf den Fersen zu Ende fahren, Blick in Fahrtrichtung",
            4.6 to "Board flach, Gewicht wieder auf den Fuß, der vorne ist",
            6.3 to "Durch die Falllinie, dann auf die Zehen",
            8.1 to "Auf den Zehen zu Ende fahren, Blick in Fahrtrichtung",
        ),
    )

    /** Geschnitten: Nose und Fahrtrichtung sind immer gleich, deshalb bleibt nur eine schmale Linie im Schnee. */
    val carving = Track(0.0 to 52.0, 3.2 to -52.0, 6.4 to 52.0).let { direction ->
        RiderMotion(
            duration = 6.4, slope = 13.0, viewWidth = 4.8,
            captions = listOf(
                0.0 to "Fersen hoch: über das flache Board auf die Zehenkante kippen",
                1.1 to "Kante halten, nicht drehen: Das Board zieht die Kurve allein",
                2.2 to "Kante langsam lösen",
                3.2 to "Zehen hoch: über das flache Board auf die Fersenkante kippen",
                4.3 to "Kante halten, nicht drehen: Das Board zieht die Kurve allein",
                5.4 to "Kante langsam lösen",
            ),
            yaw = direction, heading = direction, speed = Track.constant(3.3),
            edge = Track(0.0 to 0.0, 1.1 to 42.0, 2.2 to 42.0, 3.2 to 0.0, 4.3 to -42.0, 5.4 to -42.0, 6.4 to 0.0),
            weight = Track(0.0 to 0.3, 1.1 to 0.1, 3.2 to 0.3, 4.3 to 0.1, 6.4 to 0.3),
            bend = Track(0.0 to 0.35, 1.3 to 0.75, 2.2 to 0.75, 3.2 to 0.35, 4.5 to 0.75, 5.4 to 0.75, 6.4 to 0.35),
            look = Track(0.0 to 10.0, 1.1 to -40.0, 2.2 to -60.0, 3.2 to -10.0, 4.3 to 40.0, 5.4 to 60.0, 6.4 to 10.0),
        )
    }

    val tailPress = RiderMotion(
        duration = 6.6, slope = 5.0, viewWidth = 3.4, bestView = Viewpoint.SIDE,
        captions = listOf(
            0.0 to "Langsam geradeaus, Board flach, Knie locker",
            1.4 to "Hüfte über den hinteren Fuß schieben, hinteres Knie beugen",
            2.4 to "Vorderes Bein hochziehen: Die Nose hebt ab, halten",
            4.4 to "Gewicht zurück in die Mitte, Nose sanft ablegen",
        ),
        yaw = Track.constant(0.0), heading = Track.constant(0.0), speed = Track.constant(1.4), edge = Track.constant(0.0),
        bend = Track(0.0 to 0.35, 1.4 to 0.35, 2.4 to 0.6, 4.4 to 0.6, 5.4 to 0.35),
        weight = Track(0.0 to 0.0, 1.4 to 0.0, 2.4 to -1.0, 4.4 to -1.0, 5.4 to 0.0),
        pitch = Track(0.0 to 0.0, 2.0 to 0.0, 2.9 to 17.0, 4.4 to 17.0, 5.2 to 0.0),
    )

    val ollie = RiderMotion(
        duration = 5.4, slope = 6.0, viewWidth = 3.4, bestView = Viewpoint.SIDE,
        captions = listOf(
            0.0 to "Geradeaus fahren, tief in die Knie",
            1.5 to "Gewicht nach hinten, vorderes Knie hoch: Das Tail spannt sich",
            2.3 to "Vom Tail abspringen, beide Knie anziehen",
            3.2 to "Mit beiden Füßen flach landen, Knie federn",
            4.2 to "Ruhig weiterfahren",
        ),
        yaw = Track.constant(0.0), heading = Track.constant(0.0), speed = Track.constant(1.8), edge = Track.constant(0.0),
        bend = Track(0.0 to 0.35, 1.3 to 0.85, 2.0 to 0.8, 2.4 to 0.3, 2.8 to 0.95, 3.2 to 0.4, 3.6 to 0.85, 4.4 to 0.35),
        weight = Track(0.0 to 0.0, 1.4 to 0.0, 2.1 to -0.9, 2.6 to 0.0),
        lift = Track(0.0 to 0.0, 2.3 to 0.0, 2.75 to 0.32, 3.2 to 0.0),
        pitch = Track(0.0 to 0.0, 1.6 to 0.0, 2.3 to 20.0, 2.85 to 0.0),
    )

    val halfSpin = RiderMotion(
        duration = 5.6, slope = 6.0, viewWidth = 3.4,
        captions = listOf(
            0.0 to "Geradeaus fahren, Board flach, tief in die Knie",
            1.5 to "Abspringen und Schultern ins Tal öffnen",
            2.2 to "Die Hüfte dreht hinterher, Knie anziehen",
            3.0 to "Flach landen, Knie federn: Jetzt ist das Tail vorne",
            4.0 to "Switch weiterfahren, Blick ins Tal",
        ),
        yaw = Track(0.0 to 0.0, 1.8 to 0.0, 2.95 to 180.0), heading = Track.constant(0.0),
        speed = Track.constant(1.7), edge = Track.constant(0.0),
        bend = Track(0.0 to 0.35, 1.3 to 0.85, 1.8 to 0.2, 2.4 to 0.95, 3.0 to 0.4, 3.5 to 0.85, 4.3 to 0.35),
        look = Track.constant(0.0),
        lift = Track(0.0 to 0.0, 1.8 to 0.0, 2.4 to 0.34, 3.0 to 0.0),
        switchFrom = 2.95,
    )
}
