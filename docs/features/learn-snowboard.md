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
    Roter Pfeil = Zehen oder Fersen heben/senken (ab 14° je Sekunde). Gepunktete Linie = Blick. Spur im Schnee.
  - Darunter eine Nahaufnahme der Kante (Winkel 1,2-fach) und das Board von oben mit Gewichtspunkt.
  - Rechter Fuß vorne (Goofy) spiegelt die Animation.
  - Sind Animationen im System ausgeschaltet, steht zuerst ein Standbild.
- **Echtes Video** nur als Ergänzung ganz unten, mit dem Player der [Pisten-Videos](piste-videos.md). Braucht Netz.
  Die Girlande hat keins. Englische Videos sind markiert. Ausgewählt nach Titel und Kapitelmarken.

## Regeln für die Abläufe
Damit keine Animation falsche Technik zeigt, prüft ein Test jeden Ablauf: Belastet ist immer die Kante auf der Bergseite,
und das Board rutscht nie zur belasteten Kante hin (Verkanten). Neue Übung = neuer `RiderMotion` plus `Drill`; die `id`
einer Übung nie ändern, damit der Fortschritt bleibt.

## Referenz-Code
- iOS: fehlt noch
- Android: `core/.../core/learn/` (`SnowboardCourse` Texte, `SnowboardMotions` Abläufe, `RiderMotion` Körper),
  `app/.../features/learn/` (`LearnScreen`, `DrillScreen`, `DrillAnimation`), Fortschritt in `SettingsStore.learn`

## Plattform-Unterschiede
Keine geplant; iOS kommt, wenn Greg es möchte.

## Tests
Android `SnowboardCourseTest`.
