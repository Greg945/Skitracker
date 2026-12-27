import Foundation

/// Häufiger Fehler und was dagegen hilft.
nonisolated struct Mistake: Sendable {
    let problem: String
    let fix: String
}

/// Eine Fassung der Animation zum Umschalten, z. B. Sturz nach hinten oder nach vorne.
nonisolated struct MotionVariant: Sendable {
    let title: String
    let motion: RiderMotion
}

/// Eine Übung mit eigener Animation und, wenn es ein passendes gibt, einem echten Video.
nonisolated struct Drill: Identifiable, Sendable {
    /// Bleibt für immer gleich: Damit wird gespeichert, was der Nutzer schon kann.
    let id: String
    let title: String
    /// Wozu die Übung gut ist, ein Satz.
    let goal: String
    /// Wo man sie übt.
    let terrain: String
    let steps: [String]
    let mistakes: [Mistake]
    /// Woran man merkt, dass es sitzt.
    let mastered: String
    let motion: RiderMotion
    var video: PisteVideo?
    /// Sprache des Videos, falls nicht Deutsch.
    var videoLanguage: String?
    /// Nur bei mehreren Fassungen gefüllt; die erste ist `motion`.
    var variants: [MotionVariant] = []

    var motions: [RiderMotion] { variants.isEmpty ? [motion] : variants.map(\.motion) }
}

nonisolated struct Stage: Sendable {
    let title: String
    let place: String
    let drills: [Drill]
    /// Für wen die Stufe ist.
    var intro: String?
}

/// Kapitel zum Nachlesen vor der ersten Übung.
nonisolated struct Chapter: Sendable {
    let title: String
    let points: [(title: String, text: String)]
}

/// Snowboard-Kurs für Leute, die noch nie gefahren sind. Reihenfolge nach dem Lehrplan des Deutschen Skilehrerverbands
/// (Lernebenen Grün und Blau): Gewöhnen, Fallen, Gleiten, Rutschen, Schrägfahren, Kurven.
/// Danach Übungen zum Festigen und für alle, die weiterwollen.
nonisolated enum SnowboardCourse {
    private static func video(_ id: String, title: String, channel: String, start: Int = 0, end: Int? = nil) -> PisteVideo {
        PisteVideo(ref: "", video: id, start: start, end: end, coverage: .full, title: title, channel: channel)
    }

    /// Kapitelmarken aus der Videobeschreibung (geprüft am 26.12.2026).
    private static func beginners(start: Int, end: Int) -> PisteVideo {
        video("lpx2kH96L_A", title: "How to Snowboard with Real Beginners", channel: "Malcolm Moore", start: start, end: end)
    }

    private static let english = "Englisch"
    private static let knowboard = "GER Knowboard"

    static let chapters: [Chapter] = [
        Chapter(
            title: "Ausrüstung",
            points: [
                ("Helm und Handgelenkschützer", "Anfänger fallen oft auf die Hände. Schützer am Handgelenk sind deshalb am Anfang fast so wichtig wie der Helm."),
                ("Boots", "Fest, aber ohne Druckstellen. Die Ferse darf beim In-die-Knie-Gehen nicht hochrutschen."),
                ("Board", "Leih dir ein weiches Anfängerboard. Stehend reicht es ungefähr bis zwischen Kinn und Nase."),
                ("Gepolsterte Hose", "Eine Schutzhose unter der Skihose macht die ersten Stunden viel angenehmer."),
            ]),
        Chapter(
            title: "Wichtige Wörter",
            points: [
                ("Nose und Tail", "Die Spitze vorne und das Ende hinten am Board."),
                ("Fersenkante und Zehenkante", "Die beiden langen Kanten. Mit ihnen bremst und lenkst du. Auf Englisch Heelside und Toeside."),
                ("Falllinie", "Der direkte Weg den Hang hinunter, so wie ein Ball rollen würde."),
                ("Verkanten", "Die Kante auf der Talseite bleibt im Schnee hängen und du fällst sofort. Deshalb gilt: belastet ist die Kante auf der Bergseite."),
            ]),
        Chapter(
            title: "Sicher am Hang",
            points: [
                ("Der richtige Hang", "Übungswiese oder sehr flache blaue Piste mit flachem Auslauf. Nicht auf einer vollen Piste anfangen."),
                ("Vorrang", "Wer von oben kommt, muss ausweichen. Vor dem Losfahren trotzdem immer nach oben schauen."),
                ("Pause", "Setz dich an den Rand, nie in die Mitte und nie hinter eine Kuppe."),
                ("Fuß aus der Bindung", "Halte das Board fest oder leg es mit der Bindung nach unten in den Schnee, sonst fährt es allein los."),
                ("Skischule", "Ein, zwei Stunden mit Lehrer bringen am Anfang am meisten. Diese Seite hilft beim Wiederholen, sie ersetzt keinen Kurs."),
            ]),
        Chapter(
            title: "Lift fahren",
            points: [
                ("Vorbereiten", "Nur der vordere Fuß ist in der Bindung. Übe zuerst das Rollern, das brauchst du beim Ein- und Aussteigen."),
                ("Sessellift", "Nose nach vorne, hinsetzen, Bügel zu. Beim Aussteigen das Board gerade stellen, den hinteren Fuß vor die hintere Bindung und gerade wegrutschen."),
                ("Schlepplift", "Den Bügel zwischen die Oberschenkel, stehen bleiben statt hinsetzen, Board flach in der Spur. Bei einem Sturz loslassen und die Spur sofort frei machen."),
                ("Tipp", "Beginne mit Förderband oder Sessellift. Der Schlepplift ist mit Snowboard am schwersten."),
            ]),
    ]

    static let stages: [Stage] = [
        Stage(
            title: "Ankommen",
            place: "Ebene Fläche",
            drills: [
                Drill(
                    id: "skating",
                    title: "Rollern",
                    goal: "So kommst du in der Ebene und am Lift voran.",
                    terrain: "Ganz flache Fläche",
                    steps: [
                        "Nur den vorderen Fuß in die Bindung schnallen.",
                        "Gewicht auf den vorderen Fuß, Knie leicht gebeugt.",
                        "Mit dem freien Fuß neben dem Board abstoßen, kleine Schritte. Auf welcher Seite, ist egal.",
                        "Wenn es rollt: freien Fuß vor die hintere Bindung stellen und gleiten.",
                    ],
                    mistakes: [
                        Mistake(problem: "Das Board rutscht seitlich weg", fix: "Kleinere Schritte und mehr Gewicht nach vorne."),
                        Mistake(problem: "Du schaust auf deine Füße", fix: "Such dir einen Punkt weit vorne und schau dorthin."),
                    ],
                    mastered: "Du gleitest 5 Meter mit beiden Füßen auf dem Board, ohne abzusetzen.",
                    motion: SnowboardMotions.skating,
                    video: beginners(start: 65, end: 119),
                    videoLanguage: english),
                Drill(
                    id: "falling",
                    title: "Fallen und aufstehen",
                    goal: "Jeder fällt am Anfang oft. Richtig fallen schützt Handgelenke und Kopf.",
                    terrain: "Flach, weicher Schnee",
                    steps: [
                        "Merkst du, dass du fällst: sofort klein machen.",
                        "Nach hinten: über den Po abrollen, Kinn zur Brust, Arme vor den Körper.",
                        "Nach vorne: auf Knie und Unterarme fallen, Hände zu Fäusten.",
                        "Zum Aufstehen das Board quer zum Hang legen, damit es nicht losrutscht.",
                        "Po nah ans Board, Fersenkante in den Schnee drücken und aufstehen. Leichter geht es oft vom Bauch aus über die Knie.",
                    ],
                    mistakes: [
                        Mistake(
                            problem: "Du stützt dich mit ausgestreckten Händen ab",
                            fix: "Arme an den Körper. So brechen sich Anfänger am häufigsten das Handgelenk."),
                        Mistake(
                            problem: "Beim Aufstehen rutscht das Board weg",
                            fix: "Es liegt nicht quer. Erst quer drehen, dann die Kante fest eindrücken."),
                    ],
                    mastered: "Du kommst auf beiden Seiten ohne Hilfe wieder hoch.",
                    motion: SnowboardMotions.fallingBackward,
                    video: video("pAuRz-QP5tM", title: "How to Fall Safely on a Snowboard", channel: "SnowboardProCamp"),
                    videoLanguage: english,
                    variants: [
                        MotionVariant(title: "Nach hinten", motion: SnowboardMotions.fallingBackward),
                        MotionVariant(title: "Nach vorne", motion: SnowboardMotions.fallingForward),
                    ]),
                Drill(
                    id: "edge-feel",
                    title: "Kanten fühlen",
                    goal: "Im Stand lernst du, wie das Board auf Zehen und Fersen reagiert.",
                    terrain: "Ganz flache Fläche",
                    steps: [
                        "Beide Füße einschnallen und aufstehen, Board liegt flach.",
                        "Fersen heben, bis du auf der Zehenkante stehst. Zwei Sekunden halten.",
                        "Langsam zurück auf das flache Board.",
                        "Zehen heben und die Knie beugen wie auf einem Stuhl. Zwei Sekunden halten.",
                        "Wer sich sicher fühlt: ein paar kleine Hüpfer auf der Stelle.",
                    ],
                    mistakes: [
                        Mistake(
                            problem: "Du kippst sofort um",
                            fix: "Kleiner anfangen: Die Kante muss nur ein paar Zentimeter hoch. Am Anfang hilft eine Hand zum Festhalten."),
                        Mistake(
                            problem: "Du beugst dich nur in der Hüfte",
                            fix: "Die Bewegung kommt aus Füßen und Knien. Der Oberkörper bleibt ruhig."),
                    ],
                    mastered: "Du stehst auf jeder Kante fünf Sekunden ruhig.",
                    motion: SnowboardMotions.edgeFeel),
                Drill(
                    id: "gliding",
                    title: "Gerade gleiten",
                    goal: "Du lernst die Grundhaltung, die du immer brauchst.",
                    terrain: "Sehr flach, mit langem flachen Auslauf",
                    steps: [
                        "Beide Füße einschnallen, Nose gerade nach unten.",
                        "Knie und Hüfte leicht gebeugt, Gewicht auf beiden Füßen.",
                        "Schultern über dem Board, Arme locker, Blick nach vorne.",
                        "Board flach laufen lassen und im Flachen ausrollen.",
                        "Beim nächsten Mal unterwegs tief gehen und wieder hochkommen.",
                    ],
                    mistakes: [
                        Mistake(
                            problem: "Du lehnst dich nach hinten",
                            fix: "Klingt sicher, macht das Board aber unlenkbar. Vorderes Knie beugen, Brust über das Board."),
                        Mistake(problem: "Du bekommst Angst vor dem Tempo", fix: "Weiter unten starten. Der Hang muss von selbst auslaufen."),
                    ],
                    mastered: "Du rollst dreimal ruhig aus, ohne zu fallen.",
                    motion: SnowboardMotions.gliding,
                    video: video("fmbRwTCoBsI", title: "Snowboard Kurs Teil 3: Erste Abfahrt in der Grundposition", channel: knowboard)),
            ]),
        Stage(
            title: "Bremsen",
            place: "Flacher Übungshang",
            drills: [
                Drill(
                    id: "heel-slip",
                    title: "Auf den Fersen rutschen",
                    goal: "Damit kommst du jeden Hang sicher hinunter und kannst immer anhalten.",
                    terrain: "Etwas steiler als bisher, breit und frei",
                    steps: [
                        "Board quer zum Hang, Gesicht ins Tal.",
                        "Knie beugen wie auf einem Stuhl, Rücken gerade, Blick ins Tal.",
                        "Zehen ein bisschen senken: Das Board rutscht.",
                        "Zehen hochziehen: Das Board bremst.",
                        "Abwechseln: drei Meter rutschen, anhalten, drei Meter rutschen.",
                    ],
                    mistakes: [
                        Mistake(
                            problem: "Du fällst nach vorne ins Tal",
                            fix: "Die Zehen waren zu tief und die Talkante hat gegriffen. Zehen nur wenig senken, nie ganz flach."),
                        Mistake(problem: "Das Board dreht sich weg", fix: "Gewicht ist auf einem Fuß. Auf beide Füße gleich viel."),
                    ],
                    mastered: "Du hältst genau dort an, wo du es dir vorgenommen hast.",
                    motion: SnowboardMotions.heelSlip,
                    video: video("wE-D6gLTS8g", title: "Snowboardfahren lernen - Seitrutschen", channel: "DieFamilienhotels")),
                Drill(
                    id: "toe-slip",
                    title: "Auf den Zehen rutschen",
                    goal: "Dasselbe mit dem Gesicht zum Berg. Ohne diese Kante gibt es keine Kurven.",
                    terrain: "Gleicher Hang",
                    steps: [
                        "Board quer zum Hang, Gesicht zum Berg.",
                        "Auf die Zehen stellen, Knie und Hüfte Richtung Berg schieben.",
                        "Fersen ein wenig senken: Das Board rutscht.",
                        "Fersen hochziehen: Das Board bremst.",
                        "Immer wieder über die Schulter ins Tal schauen, ob frei ist.",
                    ],
                    mistakes: [
                        Mistake(problem: "Du knickst in der Hüfte ein", fix: "Hüfte nach vorne zum Berg, Oberkörper aufrecht."),
                        Mistake(
                            problem: "Die Waden brennen",
                            fix: "Normal am Anfang. Drück das Schienbein gegen den Boot, statt nur auf den Zehen zu stehen."),
                    ],
                    mastered: "Du kannst auf den Zehen rutschen und anhalten wie auf den Fersen.",
                    motion: SnowboardMotions.toeSlip,
                    video: beginners(start: 605, end: 944),
                    videoLanguage: english),
            ]),
        Stage(
            title: "Lenken",
            place: "Breite blaue Piste",
            drills: [
                Drill(
                    id: "traverse",
                    title: "Schräg rutschen",
                    goal: "Du merkst, dass dein Gewicht die Richtung bestimmt.",
                    terrain: "Breiter, leichter Hang",
                    steps: [
                        "Auf der Fersenkante quer zum Hang stehen.",
                        "Gewicht langsam auf den vorderen Fuß schieben: Du fährst schräg nach vorne.",
                        "Dorthin schauen, wo du hinwillst.",
                        "Gewicht zurück auf beide Füße und Zehen hoch: Stopp.",
                        "Das Gleiche auf der Zehenkante üben.",
                    ],
                    mistakes: [
                        Mistake(problem: "Du wirst zu schnell", fix: "Weniger Gewicht nach vorne und die Kante stärker einsetzen."),
                        Mistake(problem: "Du fährst nicht dorthin, wo du willst", fix: "Meist schaust du auf das Board. Kopf hoch, Blick zum Ziel."),
                    ],
                    mastered: "Du triffst auf beiden Kanten einen Punkt am Pistenrand.",
                    motion: SnowboardMotions.traverse,
                    video: beginners(start: 944, end: 1139),
                    videoLanguage: english,
                    variants: [
                        MotionVariant(title: "Auf den Fersen", motion: SnowboardMotions.traverse),
                        MotionVariant(title: "Auf den Zehen", motion: SnowboardMotions.traverseToes),
                    ]),
                Drill(
                    id: "falling-leaf",
                    title: "Fallendes Blatt",
                    goal: "Du pendelst den Hang hinunter und lenkst nur mit den Füßen.",
                    terrain: "Breiter, leichter Hang",
                    steps: [
                        "Auf der Fersenkante schräg nach vorne fahren.",
                        "Abbremsen, Gewicht auf beide Füße.",
                        "Gewicht auf den hinteren Fuß: Du fährst schräg zurück.",
                        "Immer abwechseln, ohne die Kante zu wechseln.",
                        "Danach dasselbe auf der Zehenkante.",
                    ],
                    mistakes: [
                        Mistake(problem: "Du drehst den ganzen Körper", fix: "Die Schultern bleiben über dem Board. Nur Gewicht und Blick wechseln."),
                        Mistake(problem: "Beim Wechsel fällst du", fix: "Zuerst ganz abbremsen, dann erst das Gewicht verlagern."),
                    ],
                    mastered: "Du pendelst sechsmal hin und her, ohne zu fallen, auf beiden Kanten.",
                    motion: SnowboardMotions.fallingLeaf,
                    video: beginners(start: 1139, end: 1291),
                    videoLanguage: english,
                    variants: [
                        MotionVariant(title: "Auf den Fersen", motion: SnowboardMotions.fallingLeaf),
                        MotionVariant(title: "Auf den Zehen", motion: SnowboardMotions.fallingLeafToes),
                    ]),
                Drill(
                    id: "garland",
                    title: "Girlande",
                    goal: "Eine halbe Kurve: Nose ins Tal und wieder zurück. Damit verlierst du die Angst vor der Falllinie.",
                    terrain: "Breiter, leichter Hang",
                    steps: [
                        "Schräg auf der Fersenkante anfahren.",
                        "Gewicht nach vorne und das Board flacher stellen: Die Nose dreht ins Tal.",
                        "Kurz laufen lassen, dann Zehen hoch und das Board wieder quer stellen.",
                        "Gleich noch einmal, bis zum Pistenrand.",
                        "Zurück geht es auf der Zehenkante.",
                    ],
                    mistakes: [
                        Mistake(problem: "Die Nose dreht nicht ins Tal", fix: "Mehr Gewicht nach vorne. Zurücklehnen verhindert das Drehen."),
                        Mistake(problem: "Du bremst zu spät", fix: "Am Anfang die Nose nur ein kleines Stück drehen lassen."),
                    ],
                    mastered: "Du schaffst drei Girlanden hintereinander auf jeder Kante.",
                    motion: SnowboardMotions.garland,
                    variants: [
                        MotionVariant(title: "Auf den Fersen", motion: SnowboardMotions.garland),
                        MotionVariant(title: "Auf den Zehen", motion: SnowboardMotions.garlandToes),
                    ]),
            ]),
        Stage(
            title: "Kurven",
            place: "Leichte blaue Piste",
            drills: [
                Drill(
                    id: "uphill-turn",
                    title: "Kurve zum Berg",
                    goal: "Die zweite Hälfte jeder Kurve, einzeln geübt. So wirst du immer langsamer statt schneller.",
                    terrain: "Leichter Hang mit viel Platz zur Seite",
                    steps: [
                        "Gerade hinunter gleiten, Board flach.",
                        "Zur Seite schauen, Gewicht leicht nach vorne.",
                        "Zehen hoch: Das Board dreht aus der Falllinie.",
                        "Nicht bremsen, sondern weiterdrehen, bis du leicht bergauf stehen bleibst.",
                        "Dasselbe zur anderen Seite: Fersen hoch, auf der Zehenkante.",
                    ],
                    mistakes: [
                        Mistake(
                            problem: "Das Board rutscht nur quer weg",
                            fix: "Weniger Kante auf einmal, mehr Geduld. Das Board soll fahren, nicht kratzen."),
                        Mistake(
                            problem: "Du drehst nicht weit genug",
                            fix: "Schau weiter zur Seite, fast den Berg hinauf. Das Board folgt dem Blick."),
                    ],
                    mastered: "Du hältst auf beiden Kanten an, ohne hart zu bremsen.",
                    motion: SnowboardMotions.uphillTurn,
                    variants: [
                        MotionVariant(title: "Auf den Fersen", motion: SnowboardMotions.uphillTurn),
                        MotionVariant(title: "Auf den Zehen", motion: SnowboardMotions.uphillTurnToes),
                    ]),
                Drill(
                    id: "first-turn",
                    title: "Erste Kurve",
                    goal: "Du wechselst zum ersten Mal von einer Kante auf die andere.",
                    terrain: "Leichter, breiter Hang mit wenig Leuten",
                    steps: [
                        "Langsam schräg auf der Fersenkante anfahren.",
                        "Gewicht auf den vorderen Fuß, Board flach stellen.",
                        "Warten: Das Board dreht von selbst in die Falllinie.",
                        "Erst wenn die Nose ins Tal zeigt, auf die Zehen gehen.",
                        "Dorthin schauen, wo die Kurve enden soll, quer stellen und anhalten.",
                        "Danach die andere Kurve üben: von den Zehen auf die Fersen.",
                    ],
                    mistakes: [
                        Mistake(
                            problem: "Du verkantest und fällst hart",
                            fix: "Du bist zu früh auf die neue Kante gegangen. Warte, bis die Nose ins Tal zeigt."),
                        Mistake(
                            problem: "Du reißt das Board mit dem hinteren Fuß herum",
                            fix: "Die Kurve beginnt vorne: vorderes Knie in die neue Richtung drücken."),
                        Mistake(
                            problem: "In der Falllinie lehnst du dich zurück",
                            fix: "Genau dort muss das Gewicht vorne bleiben, sonst lenkt das Board nicht."),
                    ],
                    mastered: "Du schaffst beide Kurven einzeln und hältst danach an.",
                    motion: SnowboardMotions.firstTurn,
                    video: video("_qm3c8qNX24", title: "Snowboard Kurs Teil 6: Vom bremsen zum Kurven fahren", channel: knowboard),
                    variants: [
                        MotionVariant(title: "Auf die Zehen", motion: SnowboardMotions.firstTurn),
                        MotionVariant(title: "Auf die Fersen", motion: SnowboardMotions.firstTurnToHeels),
                    ]),
                Drill(
                    id: "linked-turns",
                    title: "Kurven verbinden",
                    goal: "Jetzt fährst du wirklich Snowboard.",
                    terrain: "Leichte blaue Piste",
                    steps: [
                        "Eine Kurve fahren, aber am Ende nicht anhalten.",
                        "Kurve zu Ende fahren, bis du langsamer wirst. So kontrollierst du das Tempo.",
                        "Board flach, Gewicht nach vorne, nächste Kurve.",
                        "Zwischen den Kurven hoch, in der Kurve tief in die Knie.",
                        "Einen Rhythmus finden und mitzählen.",
                    ],
                    mistakes: [
                        Mistake(
                            problem: "Du wirst mit jeder Kurve schneller",
                            fix: "Fahr die Kurve weiter aus, fast ein bisschen bergauf, bevor du die nächste beginnst."),
                        Mistake(problem: "Eine Seite klappt schlechter", fix: "Normal. Übe genau diese Kurve einzeln, mit Anhalten danach."),
                    ],
                    mastered: "Du fährst zehn Kurven hintereinander in ruhigem Tempo.",
                    motion: SnowboardMotions.linkedTurns,
                    video: video("WdkXCEX1AQM", title: "Snowboard Kurs Teil 7: Kurvenfahren verbessern", channel: knowboard)),
            ]),
        Stage(
            title: "Sicher werden",
            place: "Blaue Pisten",
            drills: [
                Drill(
                    id: "flex-turns",
                    title: "Hoch und tief",
                    goal: "Mit den Knien machst du das Board leicht. Dann dreht es fast von allein.",
                    terrain: "Leichte blaue Piste",
                    steps: [
                        "Verbundene Kurven fahren wie bisher.",
                        "Vor jeder neuen Kurve groß werden: Beine fast strecken.",
                        "In der Kurve langsam tief gehen, bis ganz zum Ende.",
                        "Laut mitsprechen: hoch, tief, hoch, tief.",
                    ],
                    mistakes: [
                        Mistake(
                            problem: "Du beugst den Rücken statt der Knie",
                            fix: "Brust aufrecht lassen. Der Po geht nach unten, nicht nach hinten hinaus."),
                        Mistake(problem: "Du wirst ruckartig groß", fix: "Langsam strecken, über etwa eine Sekunde."),
                    ],
                    mastered: "Man sieht von unten deutlich, wie du in jeder Kurve hoch und tief gehst.",
                    motion: SnowboardMotions.flexTurns,
                    video: video("6ikOzwE9u_s", title: "Drift turn with up-unweighting", channel: "bergfex"),
                    videoLanguage: english),
                Drill(
                    id: "turn-sizes",
                    title: "Große und kleine Kurven",
                    goal: "Du bestimmst, wo du fährst, nicht das Board.",
                    terrain: "Breite blaue Piste",
                    steps: [
                        "Fünf große Kurven über die halbe Piste fahren.",
                        "Dann fünf kleine Kurven, als wäre die Piste nur drei Meter breit.",
                        "Bei kleinen Kurven ruhig bleiben: Nur Beine und Board drehen, die Schultern kaum.",
                        "Von groß nach klein und zurück wechseln, ohne anzuhalten.",
                    ],
                    mistakes: [
                        Mistake(problem: "In kleinen Kurven wirst du zu schnell", fix: "Das Board nach jeder Kurve weiter quer stellen."),
                        Mistake(
                            problem: "Große Kurven werden wackelig",
                            fix: "Blick weit nach vorne und die Kante ruhig halten, nicht nachkorrigieren."),
                    ],
                    mastered: "Du fährst fünf große und fünf kleine Kurven direkt hintereinander.",
                    motion: SnowboardMotions.bigTurns,
                    video: video("IBconmClJks", title: "How to make Short Turns on a Snowboard", channel: "Malcolm Moore"),
                    videoLanguage: english,
                    variants: [
                        MotionVariant(title: "Groß", motion: SnowboardMotions.bigTurns),
                        MotionVariant(title: "Klein", motion: SnowboardMotions.smallTurns),
                    ]),
                Drill(
                    id: "quick-stop",
                    title: "Schnell anhalten",
                    goal: "Wenn plötzlich jemand vor dir steht, musst du nicht nachdenken.",
                    terrain: "Leere blaue Piste, vorher nach oben schauen",
                    steps: [
                        "Gerade hinunter fahren, erst langsam.",
                        "Kurz groß werden und das Board mit den Beinen quer drehen.",
                        "Kante fest einsetzen und tief in die Knie gehen.",
                        "Nach dem Anhalten nach oben schauen und zum Rand fahren.",
                        "Auf beiden Kanten üben, dann mit etwas mehr Tempo.",
                    ],
                    mistakes: [
                        Mistake(
                            problem: "Du kippst beim Bremsen ins Tal",
                            fix: "Das Board war zu flach. Kante sofort einsetzen, sobald es quer steht."),
                        Mistake(problem: "Du rutschst noch weit", fix: "Tiefer in die Knie und mehr Kante. Das Gewicht bleibt über dem Board."),
                    ],
                    mastered: "Du stehst auf jeder Kante nach drei Boardlängen.",
                    motion: SnowboardMotions.quickStop,
                    video: video("c2RN-0BxXsY", title: "How to Stop / Avoid Collisions on a Snowboard", channel: "Malcolm Moore"),
                    videoLanguage: english,
                    variants: [
                        MotionVariant(title: "Auf den Fersen", motion: SnowboardMotions.quickStop),
                        MotionVariant(title: "Auf den Zehen", motion: SnowboardMotions.quickStopToes),
                    ]),
                Drill(
                    id: "cat-track",
                    title: "Ziehwege fahren",
                    goal: "Auf flachen Wegen verkanten viele und bleiben stehen. So kommst du durch.",
                    terrain: "Flacher, breiter Weg",
                    steps: [
                        "Schon vor dem Weg Tempo mitnehmen.",
                        "Das Board fast gerade laufen lassen, Nose nur ein wenig nach links und rechts.",
                        "Immer ganz leicht auf einer Kante bleiben, der Wechsel dazwischen ist kurz.",
                        "Knie locker, Blick weit voraus.",
                        "Wirst du zu langsam: hinteren Fuß ausschnallen und rollern.",
                    ],
                    mistakes: [
                        Mistake(
                            problem: "Du verkantest ganz plötzlich",
                            fix: "Das Board lag völlig flach und hat hin und her geschwommen. Ein kleines bisschen Kante hält es ruhig."),
                        Mistake(
                            problem: "Du bleibst stehen",
                            fix: "Weniger bremsen, Board gerader. Gewicht auf beide Füße, nicht nach hinten lehnen."),
                    ],
                    mastered: "Du kommst über einen Ziehweg, ohne anzuhalten oder zu stürzen.",
                    motion: SnowboardMotions.catTrack,
                    video: video("-MHxvejcdwE", title: "How To Snowboard on Flat", channel: "Hunter Percent Snowboarding"),
                    videoLanguage: english),
            ],
            intro: "Zum Üben, sobald du Kurven verbinden kannst. Die Reihenfolge ist egal."),
        Stage(
            title: "Für danach",
            place: "Wenn alles sitzt",
            drills: [
                Drill(
                    id: "steep-turns",
                    title: "Steilere Hänge",
                    goal: "Mit kurzen Kurven und viel Querstellen kommst du auch steil sicher hinunter.",
                    terrain: "Steile blaue, dann rote Piste",
                    steps: [
                        "Oben anhalten und die ersten drei Kurven planen.",
                        "Zum Tal hin lehnen: Gewicht auf den vorderen Fuß, auch wenn es sich falsch anfühlt.",
                        "Zügig durch die Falllinie auf die neue Kante.",
                        "Board ganz quer stellen, bis du langsam bist. Erst dann die nächste Kurve.",
                        "Wird es zu viel: auf der Fersenkante hinunterrutschen.",
                    ],
                    mistakes: [
                        Mistake(problem: "Du lehnst dich zum Berg", fix: "Dann greift die Kante schlecht und du rutschst weg. Brust über das Board."),
                        Mistake(problem: "Du traust dich nicht in die Kurve", fix: "Eine einzelne Kurve fahren und anhalten. Danach die nächste."),
                    ],
                    mastered: "Du fährst eine rote Piste mit gleichmäßigem Tempo.",
                    motion: SnowboardMotions.steepTurns,
                    video: video("fnE81kBF7S8", title: "Snowboard Kurs Teil 10: Fahren im Steilen", channel: knowboard)),
                Drill(
                    id: "switch",
                    title: "Rückwärts fahren (Switch)",
                    goal: "Mit dem anderen Fuß vorne. Macht dich viel sicherer und ist nötig für Tricks.",
                    terrain: "Sehr flache, leere Piste",
                    steps: [
                        "Mit dem fallenden Blatt anfangen und die Rückwärtsfahrt immer länger machen.",
                        "Gewicht auf den Fuß, der jetzt vorne ist.",
                        "Kopf und Schultern in die neue Fahrtrichtung drehen.",
                        "Einzelne Kurven mit Anhalten, dann verbinden.",
                        "Es fühlt sich an wie am ersten Tag. Das ist normal.",
                    ],
                    mistakes: [
                        Mistake(problem: "Du schaust noch in die alte Richtung", fix: "Kinn über die andere Schulter. Der Körper folgt dem Kopf."),
                        Mistake(problem: "Das Board dreht von selbst zurück", fix: "Gewicht lag hinten. Mehr auf den Fuß, der ins Tal zeigt."),
                    ],
                    mastered: "Du verbindest fünf Kurven mit dem Tail voraus.",
                    motion: SnowboardMotions.switchTurns,
                    video: video("e7SKudIEvU0", title: "How To Ride Switch On A Snowboard", channel: "Snowboard Addiction"),
                    videoLanguage: english),
                Drill(
                    id: "carving",
                    title: "Carven",
                    goal: "Das Board schneidet eine schmale Linie, statt zu rutschen.",
                    terrain: "Breite, glatte und leere blaue Piste",
                    steps: [
                        "Mit etwas Tempo flach in die Kurve fahren.",
                        "Das Board weit aufkanten: Knie und Hüfte zur Innenseite.",
                        "Nicht mit den Füßen drehen, die Form des Boards macht die Kurve.",
                        "Kante langsam lösen und über das flache Board auf die andere kippen.",
                        "Anhalten und die Spur ansehen: ein dünner Strich ist gecarvt.",
                    ],
                    mistakes: [
                        Mistake(problem: "Die Spur ist breit und verwischt", fix: "Du hast das Board gedreht. Mehr Geduld und mehr Kante."),
                        Mistake(
                            problem: "Du greifst mit der Hand in den Schnee",
                            fix: "Die Kante kommt aus Knien und Hüfte, der Oberkörper bleibt aufrecht."),
                        Mistake(problem: "Du wirst zu schnell", fix: "Kurven weiter ausfahren, bis es leicht bergauf geht."),
                    ],
                    mastered: "Du siehst nach vier Kurven eine dünne Linie im Schnee.",
                    motion: SnowboardMotions.carving,
                    video: video("IWPVbL9ZyCg", title: "Snowboarden lernen - Carving Turn", channel: "bergfex")),
                Drill(
                    id: "tail-press",
                    title: "Tail Press",
                    goal: "Dein erster Trick: Die Nose hebt ab, du balancierst auf dem Tail.",
                    terrain: "Flache, glatte Piste, langsam",
                    steps: [
                        "Erst im Stand üben, dann ganz langsam fahren.",
                        "Hüfte über den hinteren Fuß schieben, hinteres Knie beugen.",
                        "Vorderes Bein hochziehen, bis die Nose abhebt.",
                        "Schultern gerade über dem Board lassen und kurz halten.",
                        "Sanft zurück auf beide Füße.",
                    ],
                    mistakes: [
                        Mistake(
                            problem: "Du fällst nach hinten",
                            fix: "Hüfte nur bis über den hinteren Fuß, nicht weiter. Oberkörper bleibt aufrecht."),
                        Mistake(problem: "Das Board dreht weg", fix: "Es muss ganz flach liegen, ohne Kante."),
                    ],
                    mastered: "Du hältst die Nose zwei Sekunden in der Luft.",
                    motion: SnowboardMotions.tailPress,
                    video: video("P72Q5XGMyDo", title: "How To Nose & Tail Press On A Snowboard", channel: "Snowboard Addiction"),
                    videoLanguage: english),
                Drill(
                    id: "ollie",
                    title: "Ollie",
                    goal: "Der Sprung ohne Schanze, Grundlage für fast alle Tricks.",
                    terrain: "Flache, glatte Piste",
                    steps: [
                        "Zuerst im Stand üben, bis der Ablauf sitzt.",
                        "Geradeaus fahren, Board flach, tief in die Knie.",
                        "Gewicht nach hinten, vorderes Knie hochziehen: Das Tail biegt sich wie eine Feder.",
                        "Vom Tail abspringen und beide Knie anziehen.",
                        "Mit beiden Füßen gleichzeitig landen und abfedern.",
                    ],
                    mistakes: [
                        Mistake(
                            problem: "Du kommst kaum hoch",
                            fix: "Erst das Gewicht nach hinten, dann springen. Nicht mit beiden Füßen gleichzeitig abdrücken."),
                        Mistake(problem: "Du landest auf dem Tail", fix: "In der Luft das hintere Knie nachziehen, bis das Board waagrecht ist."),
                    ],
                    mastered: "Du springst über einen kleinen Schneeball, ohne ihn zu berühren.",
                    motion: SnowboardMotions.ollie,
                    video: video("DPGtt5AAUaY", title: "How To Ollie On A Snowboard", channel: "Snowboard Addiction"),
                    videoLanguage: english),
                Drill(
                    id: "half-spin",
                    title: "Halbe Drehung (180)",
                    goal: "Springen und mit dem Tail voraus weiterfahren.",
                    terrain: "Flache, glatte Piste",
                    steps: [
                        "Vorher müssen Ollie und Switch sitzen.",
                        "Geradeaus fahren, Board flach, tief in die Knie.",
                        "Abspringen und die Schultern ins Tal öffnen, Brust zeigt nach unten.",
                        "Die Hüfte dreht hinterher, Knie anziehen.",
                        "Flach landen, abfedern und switch weiterfahren.",
                    ],
                    mistakes: [
                        Mistake(
                            problem: "Du drehst nur halb und verkantest",
                            fix: "Mit den Schultern früher anfangen und wirklich hochspringen. Zuerst im Stand üben."),
                        Mistake(problem: "Du landest auf einer Kante", fix: "Knie anziehen und das Board flach auf den Schnee stellen."),
                    ],
                    mastered: "Du landest dreimal hintereinander und fährst switch weiter.",
                    motion: SnowboardMotions.halfSpin,
                    video: video("GnYAlEt-s00", title: "Your First Frontside 180s On A Snowboard", channel: "Snowboard Addiction"),
                    videoLanguage: english),
            ],
            intro: "Erst, wenn du blaue Pisten ruhig hinunterkommst. Tricks immer mit Helm und Platz nach unten."),
    ]

    static let drills: [Drill] = stages.flatMap(\.drills)

    static func drill(_ id: String) -> Drill? { drills.first { $0.id == id } }

    /// Die erste Übung, die noch nicht sitzt; nil, wenn alles geschafft ist.
    static func next(after done: Set<String>) -> Drill? { drills.first { !done.contains($0.id) } }
}
