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

    val linkedTurns = RiderMotion(
        duration = 10.4, slope = 12.0, viewWidth = 4.6,
        captions = listOf(
            0.0 to "Von den Fersen lösen, Gewicht nach vorne",
            1.6 to "Durch die Falllinie, dann auf die Zehen",
            3.4 to "Auf den Zehen zu Ende fahren, bis du langsamer wirst",
            4.4 to "Board flach, Gewicht nach vorne",
            6.0 to "Durch die Falllinie, dann auf die Fersen",
            8.0 to "Zu Ende fahren, die Zehen bleiben oben",
            8.9 to "Board flach, Gewicht nach vorne: nächste Kurve",
        ),
        yaw = Track(0.0 to 62.0, 1.8 to 0.0, 3.6 to -62.0, 4.4 to -62.0, 6.2 to 0.0, 8.0 to 62.0, 8.8 to 62.0, 10.4 to 10.0),
        heading = Track(0.0 to 58.0, 2.1 to 4.0, 4.0 to -52.0, 4.6 to -54.0, 6.5 to -4.0, 8.4 to 52.0, 9.0 to 54.0, 10.4 to 18.0),
        speed = Track(0.0 to 1.4, 1.8 to 2.2, 3.8 to 1.5, 4.4 to 1.5, 6.2 to 2.2, 8.2 to 1.5, 10.4 to 2.0),
        edge = Track(0.0 to -4.0, 0.4 to 0.0, 1.8 to 0.0, 2.9 to 18.0, 4.4 to 18.0, 4.95 to 0.0, 6.2 to 0.0, 7.3 to -18.0, 8.9 to -18.0, 9.4 to 0.0),
        weight = Track(0.0 to 0.7, 1.8 to 0.7, 3.0 to 0.0, 4.2 to 0.1, 4.8 to 0.8, 6.2 to 0.7, 7.4 to 0.0, 8.6 to 0.1, 9.2 to 0.8),
        bend = Track(0.0 to 0.2, 1.8 to 0.3, 3.0 to 0.6, 4.6 to 0.2, 6.2 to 0.3, 7.4 to 0.6, 9.0 to 0.2),
        look = Track(0.0 to 20.0, 1.8 to -50.0, 3.8 to -60.0, 4.8 to -20.0, 6.2 to 50.0, 8.2 to 60.0, 9.4 to 0.0),
    )
}
