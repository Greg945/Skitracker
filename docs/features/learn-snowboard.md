# Snowboard lernen

**Stand:** iOS ✅ seit 4.93 (Build 142) · Android ✅ seit 4.85 (Build 133.3)

## Was es tut
Führt jemanden, der noch nie Snowboard gefahren ist, in zwölf Übungen vom Rollern bis zu verbundenen Kurven,
dann in vier zum Festigen und sechs für danach (Gregs Wunsch vom 26.12.2026). Jede der 22 Übungen
hat eine eigene Animation. Funktioniert ohne Netz.

## Verhalten
- Berg → Übersicht → „Snowboard lernen“ öffnet die Seite: Fortschritt mit „Start/Weiter“, Wahl des vorderen Fußes,
  Wissen zum Aufklappen (Ausrüstung, Wörter, Sicherheit, Lift) und die Übungen in sechs Stufen:
  Ankommen, Bremsen, Lenken, Kurven, Sicher werden (Hoch und tief, große und kleine Kurven, schnell anhalten, Ziehwege),
  Für danach (steilere Hänge, Switch, Carven, Tail Press, Ollie, 180).
- Reihenfolge nach dem Lehrplan des Deutschen Skilehrerverbands (Lernebenen Grün und Blau). Alle Übungen sind immer offen.
- Eine Übung zeigt: Ziel, Gelände, Animation, Schritte, häufige Fehler mit Abhilfe, woran man merkt, dass sie sitzt.
  „Ja, sitzt“ hakt sie ab; der Fortschritt liegt nur auf dem Gerät und ist nicht im Backup.
- **Animation** (Gregs Wahl vom 26.12.2026, die Animation soll allein verständlich sein):
  - Satz zum Augenblick, Pause, Regler, Zeitlupe (0,4-fach), Ansichten Schräg, Seite, Oben. Jede Übung startet in der
    Ansicht, in der man sie am besten versteht.
  - Farbige Kante = hält im Schnee (Rot Ferse, Blau Zehen). Grüne Spitze = Nose. Grüner Schuh = Gewicht auf diesem Fuß (ab 0,35).
    Rotes Schild mit Pfeil („Zehen hoch“, „Fersen tief“) = heben/senken (ab 14° je Sekunde, nicht beim Sturz). Von
    oben steht nur das Schild. Es muss zum Satz passen: Die Kante löst sich erst, wenn der Satz es sagt. Gepunktete Linie = Blick. Spur im Schnee, beim
    Kantenwechsel ohne Stufen. Der Schatten liegt unter dem ganzen Körper und zeigt, was den Schnee berührt.
  - Pfeil „Tal“ erst ab 3° Neigung, also nicht beim Rollern im Flachen. Er liegt über der Spur.
  - Darunter eine Nahaufnahme der Kante (Winkel 1,2-fach) und das Board von oben mit Gewichtspunkt.
    Wer liegt, sitzt oder kniet, hat keinen Punkt; dort steht „Rücken“, „Po“ oder „Knie“, im Sprung „keins“.
    Beide Zeichnungen stehen gleich herum wie die Szene, auch bei Goofy und in jeder Ansicht: Nose und Zehen zeigen zur
    selben Bildschirmseite. Sie drehen erst um, wenn die andere Seite deutlich zu sehen ist (0,15 der Boardlänge).
    Beim Fahren mit dem Tail voraus (Switch) steht „vorne“ am Tail.
  - Schräg rutschen, Fallendes Blatt, Girlande, Kurve zum Berg, Erste Kurve und Schnell anhalten zeigen auf Wunsch die
    andere Kante, die Kurvengrößen groß oder klein.
  - „Fallen und aufstehen“ hat zwei Fassungen zum Umschalten: nach hinten (über den Po abrollen, über die Fersenkante
    aufstehen) und nach vorne (auf Knie und Unterarme, über die Knie und die Zehenkante aufstehen).
  - Rechter Fuß vorne (Goofy) spiegelt die Animation.
  - Sind Animationen im System ausgeschaltet, steht zuerst ein Standbild.
- **Echtes Video** nur als Ergänzung ganz unten, mit dem Player der [Pisten-Videos](piste-videos.md). Braucht Netz.
  Girlande, Kanten fühlen und Kurve zum Berg haben keins. Englische Videos sind markiert. Ausgewählt nach Titel und Kapitelmarken.

- Nur Android mit Huawei Band: Die Animationen lassen sich auch am Handgelenk zeigen, siehe [band-course.md](band-course.md).

## Regeln für die Abläufe
Damit keine Animation falsche Technik zeigt, prüft ein Test jeden Ablauf: Belastet ist immer die Kante auf der Bergseite,
und das Board rutscht nie zur belasteten Kante hin (Verkanten). Ausnahme ist Carven: Dort zeigt die Nose genau in
Fahrtrichtung, deshalb darf die neue Kante schon vor der Falllinie greifen. Beim Sturz müssen Po, Rücken, Knie und Unterarme den
Schnee berühren. Neue Übung = neuer `RiderMotion` plus `Drill`; die `id`
einer Übung nie ändern, damit der Fortschritt bleibt.

## Referenz-Code
- iOS: `Core/Learn/` (`SnowboardCourse` Texte, `SnowboardMotions` Abläufe, `RiderMotion` Körper), `Features/Learn/` (`LearnView`, `DrillView`,
  `DrillAnimation`), Fortschritt in `Services/LearnStore.swift`
- Android: `core/.../core/learn/` (`SnowboardCourse` Texte, `SnowboardMotions` Abläufe, `RiderMotion` Körper),
  `app/.../features/learn/` (`LearnScreen`, `DrillScreen`, `DrillAnimation`), Fortschritt in `SettingsStore.learn`

## Plattform-Unterschiede
Nur die Anzeige auf dem Huawei Band gibt es allein auf Android. Sonst keine: Texte und Abläufe müssen auf beiden gleich bleiben: Eine Änderung immer in beiden Dateien machen.

## Tests
`SnowboardCourseTests` (iOS), `SnowboardCourseTest` (Android).
