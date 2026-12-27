import Foundation

/// Abläufe der Übungen. Zwei Regeln, die `SnowboardCourseTests` prüft, damit keine Animation etwas Falsches zeigt:
/// Belastet ist immer die Kante auf der Bergseite, und das Board rutscht nie gegen die belastete Kante (Verkanten).
nonisolated enum SnowboardMotions {
    static let skating = RiderMotion(
        duration: 5.6,
        slope: 1.5,
        viewWidth: 3.2,
        captions: [
            (0.0, "Vorderer Fuß fest, hinterer Fuß frei: Gewicht nach vorne"),
            (0.7, "Mit dem hinteren Fuß abstoßen, kleine Schritte"),
            (2.9, "Hinteren Fuß vor die hintere Bindung stellen und gleiten"),
            (4.6, "Auslaufen lassen, Blick bleibt vorne"),
        ],
        bestView: .side,
        yaw: Track.constant(0.0),
        heading: Track.constant(0.0),
        speed: Track((0.0, 0.0), (0.7, 0.0), (1.2, 1.0), (1.7, 0.7), (2.2, 1.5), (2.8, 1.4), (4.6, 1.0), (5.6, 0.2)),
        edge: Track.constant(0.0),
        bend: Track((0.0, 0.4), (0.7, 0.6), (2.4, 0.6), (3.0, 0.4)),
        weight: Track((0.0, 0.8), (2.6, 0.9), (3.2, 0.2)),
        foot: FootTrack(
            along: Track((0.0, -0.05), (0.6, 0.05), (1.2, -0.45), (1.7, 0.05), (2.2, -0.45), (2.9, -0.16)),
            side: Track((0.0, 0.40), (2.3, 0.40), (2.9, 0.0)),
            height: Track((0.0, 0.09), (0.6, 0.09), (1.2, 0.10), (1.45, 0.24), (1.7, 0.09), (2.2, 0.10), (2.55, 0.28), (2.9, 0.12))))

    static let fallingBackward = RiderMotion(
        duration: 9.0,
        slope: 9.0,
        viewWidth: 3.0,
        captions: [
            (0.0, "Du verlierst das Gleichgewicht nach hinten"),
            (0.8, "Klein machen: tief in die Knie, Arme vor die Brust"),
            (1.7, "Über den Po abrollen, Kinn zur Brust, nicht mit den Händen abstützen"),
            (3.4, "Aufsetzen, Board quer zum Hang stellen"),
            (4.8, "Mit dem Po nah ans Board rutschen"),
            (6.0, "Fersenkante in den Schnee drücken, Gewicht über das Board und aufstehen"),
        ],
        bestView: .side,
        yaw: Track.constant(90.0),
        heading: Track.constant(0.0),
        speed: Track.constant(0.0),
        edge: Track((0.0, -14.0), (1.6, -14.0), (2.4, -38.0), (3.2, -38.0), (4.2, -20.0), (9.0, -18.0)),
        bend: Track((0.0, 0.3), (0.8, 0.35), (1.6, 1.0), (2.2, 1.0), (3.0, 0.55), (4.0, 0.35), (4.8, 0.35), (5.8, 1.0), (6.4, 1.0), (8.0, 0.35)),
        look: Track.constant(20.0),
        sit: Track((1.3, 0.0), (2.1, 1.0), (6.0, 1.0), (7.5, 0.0)),
        recline: Track((0.0, 0.0), (0.7, 0.18), (1.6, 0.0), (2.6, 1.0), (3.2, 1.0), (4.2, 0.0)),
        tuck: Track((0.5, 0.0), (1.3, 1.0), (3.5, 1.0), (4.6, 0.0)))

    static let fallingForward = RiderMotion(
        duration: 9.0,
        slope: 9.0,
        viewWidth: 3.0,
        captions: [
            (0.0, "Du verlierst das Gleichgewicht nach vorne"),
            (0.8, "Klein machen: in die Knie, Hände zu Fäusten"),
            (1.6, "Auf Knie und Unterarme fallen, nicht auf die ausgestreckten Hände"),
            (3.4, "Auf die Knie aufrichten, Board liegt quer hinter dir"),
            (5.0, "Mit den Fäusten abstützen, Zehenkante in den Schnee drücken"),
            (6.4, "Gewicht über die Zehen bringen und aufstehen"),
        ],
        bestView: .side,
        yaw: Track.constant(-90.0),
        heading: Track.constant(0.0),
        speed: Track.constant(0.0),
        edge: Track((0.0, 12.0), (1.2, 14.0), (2.1, 74.0), (5.9, 74.0), (7.2, 22.0), (9.0, 16.0)),
        bend: Track((0.0, 0.3), (0.8, 0.4), (1.5, 0.9), (6.0, 1.0), (8.2, 0.35)),
        look: Track.constant(-170.0),
        // Unter 0 kippt der Oberkörper nach vorne: So sieht man den Sturz kommen.
        recline: Track((0.0, -0.1), (0.8, -0.6), (1.6, -0.9), (2.3, 0.0)),
        tuck: Track((0.5, 0.0), (1.3, 1.0), (3.3, 1.0), (4.3, 0.0)),
        kneel: Track((1.2, 0.0), (2.1, 1.0), (5.9, 1.0), (7.4, 0.0)),
        prop: Track((1.5, 0.0), (2.4, 1.0), (3.3, 1.0), (4.4, 0.0), (4.9, 0.0), (5.7, 0.8), (6.0, 0.8), (6.9, 0.0)))

    static let gliding = RiderMotion(
        duration: 6.4,
        slope: 7.0,
        viewWidth: 3.2,
        captions: [
            (0.0, "Nose zeigt gerade hinunter, Board liegt flach"),
            (1.6, "Knie locker, Gewicht auf beiden Füßen, Blick weit voraus"),
            (3.4, "Einmal tief gehen und wieder hoch, Board bleibt flach"),
            (5.0, "Im flachen Auslauf ausrollen lassen"),
        ],
        bestView: .side,
        yaw: Track.constant(0.0),
        heading: Track.constant(0.0),
        speed: Track((0.0, 0.0), (2.0, 1.8), (4.6, 2.2), (6.4, 0.1)),
        edge: Track.constant(0.0),
        bend: Track((0.0, 0.3), (3.2, 0.35), (4.0, 0.85), (4.8, 0.3)),
        weight: Track.constant(0.1))

    static let heelSlip = RiderMotion(
        duration: 7.2,
        slope: 15.0,
        viewWidth: 3.2,
        captions: [
            (0.0, "Quer zum Hang auf der Fersenkante stehen, Blick ins Tal"),
            (1.0, "Zehen etwas senken: Das Board rutscht langsam"),
            (3.0, "Zehen hochziehen: Du bremst"),
            (4.2, "Wieder etwas senken und rutschen"),
            (6.0, "Zehen hoch und anhalten"),
        ],
        yaw: Track.constant(90.0),
        heading: Track.constant(0.0),
        speed: Track((0.0, 0.0), (1.1, 0.0), (1.9, 0.9), (3.0, 0.9), (3.8, 0.0), (4.2, 0.0), (5.0, 0.9), (6.0, 0.9), (6.7, 0.0)),
        edge: Track((0.0, -26.0), (1.0, -26.0), (1.8, -11.0), (3.0, -11.0), (3.7, -28.0), (4.2, -28.0), (5.0, -11.0), (6.0, -11.0), (6.7, -28.0)),
        bend: Track((0.0, 0.35), (3.0, 0.35), (3.7, 0.55), (4.6, 0.35), (6.0, 0.35), (6.7, 0.55)))

    static let toeSlip = RiderMotion(
        duration: 7.2,
        slope: 15.0,
        viewWidth: 3.2,
        captions: [
            (0.0, "Quer zum Hang auf den Zehen stehen, Gesicht zum Berg"),
            (1.0, "Fersen etwas senken: Das Board rutscht langsam"),
            (3.0, "Knie Richtung Berg, Fersen hoch: Du bremst"),
            (4.2, "Über die Schulter schauen und weiter rutschen"),
            (6.0, "Fersen hoch und anhalten"),
        ],
        yaw: Track.constant(-90.0),
        heading: Track.constant(0.0),
        speed: Track((0.0, 0.0), (1.1, 0.0), (1.9, 0.8), (3.0, 0.8), (3.8, 0.0), (4.2, 0.0), (5.0, 0.8), (6.0, 0.8), (6.7, 0.0)),
        edge: Track((0.0, 26.0), (1.0, 26.0), (1.8, 11.0), (3.0, 11.0), (3.7, 28.0), (4.2, 28.0), (5.0, 11.0), (6.0, 11.0), (6.7, 28.0)),
        bend: Track((0.0, 0.35), (3.0, 0.35), (3.7, 0.5), (4.6, 0.35), (6.0, 0.35), (6.7, 0.5)),
        look: Track((0.0, -140.0), (3.9, -140.0), (4.6, -60.0), (6.0, -60.0), (6.8, -140.0)))

    static let traverse = RiderMotion(
        duration: 6.8,
        slope: 14.0,
        viewWidth: 3.9,
        captions: [
            (0.0, "Auf der Fersenkante stehen"),
            (0.8, "Gewicht auf den vorderen Fuß: Es geht schräg los"),
            (2.4, "Blick dorthin, wo du hinwillst"),
            (4.6, "Gewicht wieder auf beide Füße, Zehen hoch: Stopp"),
        ],
        yaw: Track((0.0, 90.0), (0.8, 90.0), (1.8, 76.0), (4.6, 76.0), (5.6, 90.0)),
        heading: Track((0.0, 40.0), (0.8, 40.0), (1.8, 58.0), (4.6, 58.0), (5.6, 40.0)),
        speed: Track((0.0, 0.0), (0.9, 0.0), (2.2, 1.2), (4.6, 1.2), (5.7, 0.0)),
        edge: Track((0.0, -24.0), (0.8, -24.0), (1.7, -13.0), (4.6, -13.0), (5.5, -28.0)),
        bend: Track((0.0, 0.35), (4.6, 0.35), (5.5, 0.55)),
        weight: Track((0.0, 0.0), (0.8, 0.0), (1.6, 0.7), (4.4, 0.7), (5.3, 0.0)),
        look: Track.constant(60.0))

    static let fallingLeaf = RiderMotion(
        duration: 9.6,
        slope: 14.0,
        viewWidth: 3.9,
        captions: [
            (0.0, "Gewicht auf den vorderen Fuß: schräg in die eine Richtung"),
            (2.6, "Gewicht auf beide Füße, kurz bremsen"),
            (3.4, "Gewicht auf den hinteren Fuß: schräg zurück"),
            (6.4, "Wieder abbremsen, die Kante bleibt dieselbe"),
            (7.2, "Und erneut nach vorne, wie ein Blatt im Wind"),
        ],
        yaw: Track((0.0, 90.0), (0.8, 78.0), (2.4, 78.0), (3.4, 90.0), (4.2, 102.0), (6.2, 102.0), (7.2, 90.0), (8.0, 78.0), (9.6, 78.0)),
        heading: Track((0.0, 52.0), (2.6, 52.0), (3.4, 0.0), (4.2, -52.0), (6.3, -52.0), (7.2, 0.0), (8.0, 52.0)),
        speed: Track((0.0, 0.0), (1.0, 1.2), (2.4, 1.2), (3.4, 0.2), (4.4, 1.2), (6.2, 1.2), (7.2, 0.2), (8.2, 1.2), (9.6, 1.0)),
        edge: Track((0.0, -22.0), (0.8, -13.0), (2.4, -13.0), (3.3, -24.0), (4.2, -13.0), (6.2, -13.0), (7.1, -24.0), (8.0, -13.0)),
        weight: Track((0.0, 0.2), (0.8, 0.7), (2.4, 0.7), (3.4, 0.0), (4.2, -0.7), (6.2, -0.7), (7.2, 0.0), (8.0, 0.7)),
        look: Track((0.0, 60.0), (2.6, 60.0), (3.8, -60.0), (6.4, -60.0), (7.6, 60.0)))

    static let garland = RiderMotion(
        duration: 8.6,
        slope: 13.0,
        viewWidth: 4.2,
        captions: [
            (0.0, "Schräg auf der Fersenkante fahren"),
            (1.2, "Gewicht nach vorne, Board flacher: Die Nose dreht talwärts"),
            (2.4, "Bevor es schnell wird: Zehen hoch, Board wieder quer"),
            (4.2, "Weiter schräg fahren"),
            (5.0, "Noch einmal: nach vorne, Nose ins Tal"),
            (6.2, "Und wieder quer stellen und bremsen"),
        ],
        yaw: Track((0.0, 76.0), (1.2, 76.0), (2.4, 34.0), (3.6, 82.0), (5.0, 76.0), (6.2, 30.0), (7.4, 90.0)),
        heading: Track((0.0, 60.0), (1.2, 60.0), (2.5, 32.0), (3.9, 58.0), (5.0, 60.0), (6.3, 28.0), (7.7, 45.0)),
        speed: Track((0.0, 1.0), (1.2, 1.1), (2.4, 1.9), (3.7, 1.0), (5.0, 1.1), (6.2, 1.9), (7.8, 0.0)),
        edge: Track((0.0, -14.0), (1.2, -14.0), (1.9, -5.0), (2.5, -5.0), (3.3, -22.0), (4.2, -14.0), (5.0, -14.0), (5.7, -5.0), (6.3, -5.0), (7.2, -28.0)),
        bend: Track((0.0, 0.35), (2.4, 0.3), (3.3, 0.6), (4.4, 0.35), (6.2, 0.3), (7.2, 0.6)),
        weight: Track((0.0, 0.2), (1.2, 0.3), (1.8, 0.8), (2.5, 0.6), (3.4, 0.0), (5.0, 0.3), (5.6, 0.8), (6.3, 0.6), (7.2, 0.0)),
        look: Track((0.0, 60.0), (1.2, 40.0), (2.4, 60.0), (5.0, 40.0), (6.2, 65.0)))

    static let firstTurn = RiderMotion(
        duration: 7.6,
        slope: 12.0,
        viewWidth: 4.2,
        captions: [
            (0.0, "Schräg auf der Fersenkante anfahren"),
            (1.1, "Gewicht auf den vorderen Fuß, Board flach stellen"),
            (2.3, "Geduld: Das Board dreht von selbst in die Falllinie"),
            (3.3, "Erst jetzt auf die Zehen, Blick aus der Kurve heraus"),
            (5.2, "Gewicht auf beide Füße, quer stellen und anhalten"),
        ],
        yaw: Track((0.0, 76.0), (1.2, 76.0), (3.2, 0.0), (5.0, -72.0), (6.4, -88.0)),
        heading: Track((0.0, 62.0), (1.2, 62.0), (3.4, 6.0), (5.4, -50.0), (6.6, -52.0)),
        speed: Track((0.0, 1.1), (1.2, 1.2), (3.2, 2.2), (4.8, 1.8), (6.8, 0.0)),
        edge: Track((0.0, -14.0), (1.1, -14.0), (1.8, 0.0), (3.2, 0.0), (4.4, 18.0), (5.4, 18.0), (6.4, 27.0)),
        bend: Track((0.0, 0.35), (1.6, 0.2), (3.2, 0.3), (4.6, 0.55)),
        weight: Track((0.0, 0.2), (1.1, 0.3), (1.7, 0.9), (3.2, 0.7), (4.6, 0.0)),
        look: Track((0.0, 60.0), (1.2, 40.0), (2.4, -10.0), (4.0, -70.0)))

    static let traverseToes = traverse.mirrored([
        (0.0, "Auf der Zehenkante stehen, Gesicht zum Berg"),
        (0.8, "Gewicht auf den vorderen Fuß: Es geht schräg los"),
        (2.4, "Über die Schulter dorthin schauen, wo du hinwillst"),
        (4.6, "Gewicht wieder auf beide Füße, Fersen hoch: Stopp"),
    ])

    static let fallingLeafToes = fallingLeaf.mirrored([
        (0.0, "Auf den Zehen: Gewicht auf den vorderen Fuß, schräg los"),
        (2.6, "Gewicht auf beide Füße, kurz bremsen"),
        (3.4, "Gewicht auf den hinteren Fuß: schräg zurück"),
        (6.4, "Wieder abbremsen, du bleibst auf den Zehen"),
        (7.2, "Und erneut nach vorne, wie ein Blatt im Wind"),
    ])

    static let garlandToes = garland.mirrored([
        (0.0, "Schräg auf der Zehenkante fahren"),
        (1.2, "Gewicht nach vorne, Board flacher: Die Nose dreht talwärts"),
        (2.4, "Bevor es schnell wird: Fersen hoch, Board wieder quer"),
        (4.2, "Weiter schräg fahren"),
        (5.0, "Noch einmal: nach vorne, Nose ins Tal"),
        (6.2, "Und wieder quer stellen und bremsen"),
    ])

    static let firstTurnToHeels = firstTurn.mirrored([
        (0.0, "Schräg auf der Zehenkante anfahren"),
        (1.1, "Gewicht auf den vorderen Fuß, Board flach stellen"),
        (2.3, "Geduld: Das Board dreht von selbst in die Falllinie"),
        (3.3, "Erst jetzt auf die Fersen, Blick aus der Kurve heraus"),
        (5.2, "Gewicht auf beide Füße, quer stellen und anhalten"),
    ])

    static let edgeFeel = RiderMotion(
        duration: 8.6,
        slope: 1.5,
        viewWidth: 3.0,
        captions: [
            (0.0, "Im Flachen stehen, beide Füße fest, Board liegt flach"),
            (1.2, "Fersen heben: Du stehst auf der Zehenkante"),
            (3.4, "Fersen langsam wieder absenken"),
            (4.8, "Zehen heben, Knie beugen: Du stehst auf der Fersenkante"),
            (7.0, "Zehen langsam wieder absenken"),
        ],
        yaw: Track.constant(0.0),
        heading: Track.constant(0.0),
        speed: Track.constant(0.0),
        edge: Track((0.0, 0.0), (1.2, 0.0), (2.2, 18.0), (3.4, 18.0), (4.4, 0.0), (4.8, 0.0), (5.8, -18.0), (7.0, -18.0), (8.0, 0.0)),
        bend: Track((0.0, 0.3), (1.2, 0.3), (2.2, 0.4), (4.4, 0.3), (5.8, 0.6), (7.0, 0.6), (8.0, 0.3)))

    static let uphillTurn = RiderMotion(
        duration: 5.8,
        slope: 9.0,
        viewWidth: 3.8,
        captions: [
            (0.0, "Gerade hinunter gleiten, Board liegt flach"),
            (1.4, "Zehen hoch, Blick zur Seite: Das Board dreht aus der Falllinie"),
            (3.4, "Weiter drehen, bis du bergauf stehen bleibst"),
        ],
        yaw: Track((0.0, 0.0), (1.4, 0.0), (3.6, 98.0)),
        heading: Track((0.0, 0.0), (1.6, 0.0), (4.0, 76.0)),
        speed: Track((0.0, 0.8), (1.4, 1.9), (2.8, 1.7), (4.4, 0.0)),
        edge: Track((0.0, 0.0), (1.5, 0.0), (2.3, -15.0), (4.2, -24.0)),
        bend: Track((0.0, 0.3), (1.4, 0.25), (3.0, 0.55)),
        weight: Track((0.0, 0.2), (1.4, 0.6), (3.4, 0.1)),
        look: Track((0.0, 0.0), (1.2, 0.0), (2.2, 70.0)))

    static let uphillTurnToes = uphillTurn.mirrored([
        (0.0, "Gerade hinunter gleiten, Board liegt flach"),
        (1.4, "Fersen hoch, Blick zur Seite: Das Board dreht aus der Falllinie"),
        (3.4, "Weiter drehen, bis du bergauf stehen bleibst"),
    ])

    static let quickStop = RiderMotion(
        duration: 5.2,
        slope: 11.0,
        viewWidth: 3.8,
        captions: [
            (0.0, "Gerade hinunter, etwas Tempo aufnehmen"),
            (1.3, "Kurz groß machen und das Board schnell quer drehen"),
            (2.0, "Zehen hoch, tief in die Knie: Die Fersenkante bremst"),
            (3.4, "Stehen bleiben und nach oben schauen, wer kommt"),
        ],
        yaw: Track((0.0, 0.0), (1.6, 0.0), (2.2, 90.0)),
        heading: Track.constant(0.0),
        speed: Track((0.0, 1.8), (1.7, 2.6), (3.2, 0.0)),
        edge: Track((0.0, 0.0), (1.9, 0.0), (2.7, -34.0), (3.4, -34.0), (4.4, -26.0)),
        bend: Track((0.0, 0.4), (1.1, 0.45), (1.6, 0.05), (2.7, 0.9), (3.4, 0.8), (4.4, 0.35)),
        weight: Track((0.0, 0.2), (1.4, 0.4), (2.2, 0.0)),
        look: Track((0.0, 0.0), (3.4, 0.0), (4.4, 120.0)))

    static let quickStopToes = quickStop.mirrored([
        (0.0, "Gerade hinunter, etwas Tempo aufnehmen"),
        (1.3, "Kurz groß machen und das Board schnell quer drehen"),
        (2.0, "Fersen hoch, tief in die Knie: Die Zehenkante bremst"),
        (3.4, "Stehen bleiben und nach oben schauen, wer kommt"),
    ])

    /// Zwei verbundene Kurven, nahtlos als Schleife. Sie beginnen schräg auf der Fersenkante. Zeitpunkte der `captions`
    /// zählen in Kurven: 0 bis 1 ist die Kurve auf die Zehen, 1 bis 2 die auf die Fersen.
    /// `nose` und `travel`: wie weit die Nose und die Fahrtrichtung aus der Falllinie drehen; der Unterschied ist das Rutschen.
    private static func turns(seconds: Double, slope: Double, viewWidth: Double, slow: Double, fast: Double, captions: [(Double, String)],
                              nose: Double = 62, travel: Double = 54, grip: Double = 18, tall: Double = 0.2, deep: Double = 0.6) -> RiderMotion {
        /// Eine Kurve, danach dieselbe zur anderen Seite (`side` = 1, dann -1).
        func track(_ turn: (at: Double, value: (_ side: Double) -> Double)...) -> Track {
            Track(keys: [0.0, 1.0].flatMap { k in turn.map { (($0.at + k) * seconds, $0.value(k == 0 ? 1 : -1)) } })
        }
        return RiderMotion(
            duration: 2 * seconds, slope: slope, viewWidth: viewWidth, captions: captions.map { ($0.0 * seconds, $0.1) },
            yaw: track((0, { $0 * nose }), (0.41, { _ in 0 }), (0.82, { -$0 * nose })),
            heading: track((0.04, { $0 * travel }), (0.48, { $0 * travel * 0.07 }), (0.91, { -$0 * travel })),
            speed: track((0, { _ in slow }), (0.41, { _ in fast }), (0.86, { _ in slow })),
            edge: track((0, { -$0 * grip }), (0.12, { _ in 0 }), (0.41, { _ in 0 }), (0.66, { $0 * grip })),
            bend: track((0, { _ in deep }), (0.14, { _ in tall }), (0.41, { _ in tall + 0.1 }), (0.68, { _ in deep })),
            weight: track((0, { _ in 0.1 }), (0.1, { _ in 0.8 }), (0.41, { _ in 0.7 }), (0.68, { _ in 0 })),
            look: track((0, { $0 * 55 }), (0.12, { $0 * 20 }), (0.41, { -$0 * 50 }), (0.86, { -$0 * 60 })))
    }

    static let linkedTurns = turns(
        seconds: 4.6,
        slope: 12.0,
        viewWidth: 4.6,
        slow: 1.5,
        fast: 2.2,
        captions: [
            (0.0, "Board flach, Gewicht nach vorne"),
            (0.36, "Durch die Falllinie, dann auf die Zehen"),
            (0.76, "Auf den Zehen zu Ende fahren, bis du langsamer wirst"),
            (1.0, "Board flach, Gewicht nach vorne"),
            (1.36, "Durch die Falllinie, dann auf die Fersen"),
            (1.76, "Auf den Fersen zu Ende fahren, bis du langsamer wirst"),
        ])

    static let flexTurns = turns(
        seconds: 4.6,
        slope: 12.0,
        viewWidth: 4.2,
        slow: 1.5,
        fast: 2.2,
        captions: [
            (0.0, "Groß werden: Das Board wird leicht und dreht von selbst"),
            (0.4, "Auf die Zehen und langsam tief gehen"),
            (0.76, "Ganz tief, Druck auf der Kante halten"),
            (1.0, "Wieder groß werden und das Board flach stellen"),
            (1.4, "Auf die Fersen und langsam tief gehen"),
            (1.76, "Ganz tief, Druck auf der Kante halten"),
        ],
        tall: 0.0,
        deep: 0.95)

    static let bigTurns = turns(
        seconds: 6.6,
        slope: 12.0,
        viewWidth: 5.4,
        slow: 1.7,
        fast: 2.9,
        captions: [
            (0.0, "Board flach und Zeit lassen"),
            (0.38, "Langsam auf die Zehen, Blick weit nach vorne"),
            (0.74, "Kurve ganz ausfahren, über die halbe Piste"),
            (1.0, "Board flach und Zeit lassen"),
            (1.38, "Langsam auf die Fersen, Blick weit nach vorne"),
            (1.74, "Kurve ganz ausfahren, über die halbe Piste"),
        ],
        nose: 74.0,
        travel: 64.0)

    static let smallTurns = turns(
        seconds: 2.6,
        slope: 12.0,
        viewWidth: 4.2,
        slow: 1.5,
        fast: 1.9,
        captions: [
            (0.0, "Flach und gleich weiter"),
            (0.36, "Kurz auf die Zehen"),
            (1.0, "Flach und gleich weiter"),
            (1.36, "Kurz auf die Fersen"),
        ],
        nose: 52.0,
        travel: 40.0,
        tall: 0.25)

    static let catTrack = turns(
        seconds: 3.2,
        slope: 4.0,
        viewWidth: 4.2,
        slow: 1.9,
        fast: 2.0,
        captions: [
            (0.0, "Sanft zur anderen Kante wechseln, Tempo behalten"),
            (0.4, "Ganz leicht auf die Zehenkante, Nose fast geradeaus"),
            (1.0, "Sanft zur anderen Kante wechseln, Tempo behalten"),
            (1.4, "Ganz leicht auf die Fersenkante, Nose fast geradeaus"),
        ],
        nose: 18.0,
        travel: 9.0,
        grip: 7.0,
        tall: 0.3,
        deep: 0.4)

    static let steepTurns = turns(
        seconds: 3.4,
        slope: 23.0,
        viewWidth: 4.2,
        slow: 0.9,
        fast: 2.3,
        captions: [
            (0.0, "Mutig nach vorne: Gewicht auf den vorderen Fuß"),
            (0.36, "Zügig durch die Falllinie auf die Zehen"),
            (0.72, "Board ganz quer: Hier wirst du langsam"),
            (1.0, "Mutig nach vorne: Gewicht auf den vorderen Fuß"),
            (1.36, "Zügig durch die Falllinie auf die Fersen"),
            (1.72, "Board ganz quer: Hier wirst du langsam"),
        ],
        nose: 86.0,
        travel: 70.0,
        grip: 27.0,
        tall: 0.35,
        deep: 0.8)

    static let switchTurns = linkedTurns.switched([
        (0.0, "Tail voraus: Board flach, Gewicht auf den Fuß, der jetzt vorne ist"),
        (1.7, "Durch die Falllinie, dann auf die Fersen"),
        (3.5, "Auf den Fersen zu Ende fahren, Blick in Fahrtrichtung"),
        (4.6, "Board flach, Gewicht wieder auf den Fuß, der vorne ist"),
        (6.3, "Durch die Falllinie, dann auf die Zehen"),
        (8.1, "Auf den Zehen zu Ende fahren, Blick in Fahrtrichtung"),
    ])

    /// Geschnitten: Nose und Fahrtrichtung sind immer gleich, deshalb bleibt nur eine schmale Linie im Schnee.
    private static let carvingDirection = Track((0.0, 52.0), (3.2, -52.0), (6.4, 52.0))
    static let carving = RiderMotion(
        duration: 6.4,
        slope: 13.0,
        viewWidth: 4.8,
        captions: [
            (0.0, "Fersen hoch: über das flache Board auf die Zehenkante kippen"),
            (1.1, "Kante halten, nicht drehen: Das Board zieht die Kurve allein"),
            (2.2, "Kante langsam lösen"),
            (3.2, "Zehen hoch: über das flache Board auf die Fersenkante kippen"),
            (4.3, "Kante halten, nicht drehen: Das Board zieht die Kurve allein"),
            (5.4, "Kante langsam lösen"),
        ],
        yaw: carvingDirection,
        heading: carvingDirection,
        speed: Track.constant(3.3),
        edge: Track((0.0, 0.0), (1.1, 42.0), (2.2, 42.0), (3.2, 0.0), (4.3, -42.0), (5.4, -42.0), (6.4, 0.0)),
        bend: Track((0.0, 0.35), (1.3, 0.75), (2.2, 0.75), (3.2, 0.35), (4.5, 0.75), (5.4, 0.75), (6.4, 0.35)),
        weight: Track((0.0, 0.3), (1.1, 0.1), (3.2, 0.3), (4.3, 0.1), (6.4, 0.3)),
        look: Track((0.0, 10.0), (1.1, -40.0), (2.2, -60.0), (3.2, -10.0), (4.3, 40.0), (5.4, 60.0), (6.4, 10.0)))

    static let tailPress = RiderMotion(
        duration: 6.6,
        slope: 5.0,
        viewWidth: 3.4,
        captions: [
            (0.0, "Langsam geradeaus, Board flach, Knie locker"),
            (1.4, "Hüfte über den hinteren Fuß schieben, hinteres Knie beugen"),
            (2.4, "Vorderes Bein hochziehen: Die Nose hebt ab, halten"),
            (4.4, "Gewicht zurück in die Mitte, Nose sanft ablegen"),
        ],
        bestView: .side,
        yaw: Track.constant(0.0),
        heading: Track.constant(0.0),
        speed: Track.constant(1.4),
        edge: Track.constant(0.0),
        bend: Track((0.0, 0.35), (1.4, 0.35), (2.4, 0.6), (4.4, 0.6), (5.4, 0.35)),
        weight: Track((0.0, 0.0), (1.4, 0.0), (2.4, -1.0), (4.4, -1.0), (5.4, 0.0)),
        pitch: Track((0.0, 0.0), (2.0, 0.0), (2.9, 17.0), (4.4, 17.0), (5.2, 0.0)))

    static let ollie = RiderMotion(
        duration: 5.4,
        slope: 6.0,
        viewWidth: 3.4,
        captions: [
            (0.0, "Geradeaus fahren, tief in die Knie"),
            (1.5, "Gewicht nach hinten, vorderes Knie hoch: Das Tail spannt sich"),
            (2.3, "Vom Tail abspringen, beide Knie anziehen"),
            (3.2, "Mit beiden Füßen flach landen, Knie federn"),
            (4.2, "Ruhig weiterfahren"),
        ],
        bestView: .side,
        yaw: Track.constant(0.0),
        heading: Track.constant(0.0),
        speed: Track.constant(1.8),
        edge: Track.constant(0.0),
        bend: Track((0.0, 0.35), (1.3, 0.85), (2.0, 0.8), (2.4, 0.3), (2.8, 0.95), (3.2, 0.4), (3.6, 0.85), (4.4, 0.35)),
        weight: Track((0.0, 0.0), (1.4, 0.0), (2.1, -0.9), (2.6, 0.0)),
        lift: Track((0.0, 0.0), (2.3, 0.0), (2.75, 0.32), (3.2, 0.0)),
        pitch: Track((0.0, 0.0), (1.6, 0.0), (2.3, 20.0), (2.85, 0.0)))

    static let halfSpin = RiderMotion(
        duration: 5.6,
        slope: 6.0,
        viewWidth: 3.4,
        captions: [
            (0.0, "Geradeaus fahren, Board flach, tief in die Knie"),
            (1.5, "Abspringen und Schultern ins Tal öffnen"),
            (2.2, "Die Hüfte dreht hinterher, Knie anziehen"),
            (3.0, "Flach landen, Knie federn: Jetzt ist das Tail vorne"),
            (4.0, "Switch weiterfahren, Blick ins Tal"),
        ],
        yaw: Track((0.0, 0.0), (1.8, 0.0), (2.95, 180.0)),
        heading: Track.constant(0.0),
        speed: Track.constant(1.7),
        edge: Track.constant(0.0),
        bend: Track((0.0, 0.35), (1.3, 0.85), (1.8, 0.2), (2.4, 0.95), (3.0, 0.4), (3.5, 0.85), (4.3, 0.35)),
        look: Track.constant(0.0),
        lift: Track((0.0, 0.0), (1.8, 0.0), (2.4, 0.34), (3.0, 0.0)),
        switchFrom: 2.95)
}
