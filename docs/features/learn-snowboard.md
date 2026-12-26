# Snowboard lernen

**Stand:** iOS ⏳ · Android ✅ seit 4.85 (Build 133.3)

## Was es tut
Führt jemanden, der noch nie Snowboard gefahren ist, in zehn Übungen vom Rollern bis zu verbundenen Kurven. Jede Übung
hat eine eigene Animation. Funktioniert ohne Netz.

## Verhalten
- Berg → Übersicht → „Snowboard lernen“ öffnet die Seite: Fortschritt mit „Start/Weiter“, Wahl des vorderen Fußes,
  Wissen zum Aufklappen (Ausrüstung, Wörter, Sicherheit, Lift) und die Übungen in vier Stufen.
- Reihenfolge nach dem Lehrplan des Deutschen Skilehrerverbands (Lernebenen Grün und Blau). Alle Übungen sind immer offen.
- Eine Übung zeigt: Ziel, Gelände, Animation, Schritte, häufige Fehler mit Abhilfe, woran man merkt, dass sie sitzt.
  „Ja, sitzt“ hakt sie ab; der Fortschritt liegt nur auf dem Gerät und ist nicht im Backup.
- **Animation** (Gregs Wahl vom 26.12.2026, die Animation soll allein verständlich sein):
  - Satz zum Augenblick, Pause, Regler, Zeitlupe (0,4-fach), Ansichten Schräg, Seite, Oben. Jede Übung startet in der
    Ansicht, in der man sie am besten versteht.
  - Farbige Kante = hält im Schnee (Violett Ferse, Kobalt Zehen). Grüner Schuh = Gewicht auf diesem Fuß (ab 0,35).
    Rotes Schild mit Pfeil („Zehen hoch“, „Fersen tief“) = heben/senken (ab 14° je Sekunde, nicht beim Sturz). Von
    oben steht nur das Schild. Es muss zum Satz passen: Die Kante löst sich erst, wenn der Satz es sagt. Gepunktete Linie = Blick. Spur im Schnee, beim
    Kantenwechsel ohne Stufen. Der Schatten liegt unter dem ganzen Körper und zeigt, was den Schnee berührt.
  - Pfeil „Tal“ erst ab 3° Neigung, also nicht beim Rollern im Flachen.
  - Darunter eine Nahaufnahme der Kante (Winkel 1,2-fach) und das Board von oben mit Gewichtspunkt.
    Wer liegt, sitzt oder kniet, hat keinen Punkt; dort steht „Rücken“, „Po“ oder „Knie“.
  - „Fallen und aufstehen“ hat zwei Fassungen zum Umschalten: nach hinten (über den Po abrollen, über die Fersenkante
    aufstehen) und nach vorne (auf Knie und Unterarme, über die Knie und die Zehenkante aufstehen).
  - Rechter Fuß vorne (Goofy) spiegelt die Animation.
  - Sind Animationen im System ausgeschaltet, steht zuerst ein Standbild.
- **Echtes Video** nur als Ergänzung ganz unten, mit dem Player der [Pisten-Videos](piste-videos.md). Braucht Netz.
  Die Girlande hat keins. Englische Videos sind markiert. Ausgewählt nach Titel und Kapitelmarken.

## Regeln für die Abläufe
Damit keine Animation falsche Technik zeigt, prüft ein Test jeden Ablauf: Belastet ist immer die Kante auf der Bergseite,
und das Board rutscht nie zur belasteten Kante hin (Verkanten). Beim Sturz müssen Po, Rücken, Knie und Unterarme den
Schnee berühren. Neue Übung = neuer `RiderMotion` plus `Drill`; die `id`
einer Übung nie ändern, damit der Fortschritt bleibt.

## Referenz-Code
- iOS: fehlt noch
- Android: `core/.../core/learn/` (`SnowboardCourse` Texte, `SnowboardMotions` Abläufe, `RiderMotion` Körper),
  `app/.../features/learn/` (`LearnScreen`, `DrillScreen`, `DrillAnimation`), Fortschritt in `SettingsStore.learn`

## Plattform-Unterschiede
Keine geplant; iOS kommt, wenn Greg es möchte.

## Tests
Android `SnowboardCourseTest`.
