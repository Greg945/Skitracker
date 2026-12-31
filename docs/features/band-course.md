# Snowboard-Kurs auf dem Huawei Band

**Stand:** iOS ➖ · Android ✅ seit 4.94, Patch 18, Goofy seit Patch 20 (mit einem nachgebauten Band getestet, am echten noch nicht)

## Was es tut
Das Huawei Band zeigt die Animation der gewählten Übung aus [Snowboard lernen](learn-snowboard.md) als Zifferblatt. Die nächste lädt schon im
Hintergrund vor (Gregs Wunsch vom 31.12.2026).

## Verhalten
- **Schalter „Übungen auf dem Band“** auf der Kursseite und auf jeder Übung, nur sichtbar, wenn das Band im Modus „Anzeige“ ist
  ([band-display.md](band-display.md)). Beim ersten Einschalten beginnt es mit der nächsten Übung, die noch nicht sitzt, auf der Seite einer Übung mit dieser.
- **Platz am Band:** höchstens 5 Zifferblätter: zwei vom Werk, „ski-kombi“ und zwei Animationen.
  - Übung mit einer Animation: Auf dem zweiten Platz liegt schon die nächste Übung. Beim Weitergehen ist sie sofort zu sehen, die alte wird
    gelöscht und die übernächste geladen.
  - Übung mit zwei Teilen (13 der 22): Beide Teile belegen die zwei Plätze. Beim Wechsel zeigt das Band kurz „ski-kombi“, beide werden gelöscht,
    dann kommt die neue Übung.
  - Ist ein Platz frei, wird immer erst installiert und dann gelöscht.
- **Vorderer Fuß:** Das Band folgt der Wahl „Links (Regular)“ oder „Rechts (Goofy)“ auf der Kursseite. Wechselt man sie bei eingeschaltetem Kurs, werden die
  alten Animationen ersetzt; Übung und Teil bleiben.
- **Übung wählen in der App:** Pfeile auf der Kursseite oder „Diese Übung zeigen“ auf der Seite einer Übung. Nur öffnen wechselt nicht, damit
  Blättern keine Übertragung auslöst. „Weiter: …“ nimmt das Band mit. Der Umschalter für die Fassungen und der Teil am Band laufen zusammen.
- **Übung wählen am Band**, Seite „Übung“ der Musik-Ansicht („5/22 Auf den Fersen rutschen“): Lauter = nächste, Leiser = vorige, Play/Pause = anderer Teil.
  Der Balken zeigt, wie weit man im Kurs ist. Während eines Skitags blättern Vor und Zurück wie sonst durch die Seiten; ohne Skitag gibt es nur
  diese Seite, dann wechseln auch sie die Übung. Wer schnell blättert, lädt nur die letzte (1,5 s Ruhe).
- Während einer Übertragung schickt die App keine Live-Werte und keinen Text. Tasten in dieser Zeit wirken danach.
- **Ausschalten** (Schalter, Mitteilung oder anderer Band-Modus) zeigt wieder „ski-kombi“. Die Animationen bleiben auf dem Band, damit es beim nächsten Mal
  schneller geht. Ohne Skitag schaltet es sich nach 3 Stunden ohne Eingabe selbst aus.

## Löschen
Die App löscht von sich aus nur Zifferblätter, die sie selbst installiert hat (gemerkte `id`). Nehmen fremde einer Animation den Platz, nennt sie
die App und löscht eins erst nach „Löschen“ im Dialog. Werks-Zifferblätter und das der normalen Anzeige stehen nie zur Wahl. Mit nur einem freien Platz
geht es ohne Vorladen.

## Fehler
Immer nur ein Auftrag, danach neu auflisten. Wartezeit 30 s, beim Installieren 90 s ohne neuen Fortschritt. Bei Verbindungsfehlern nach 5, 15 und 30 s
noch einmal, dann alle 2 min und mit Hinweis in der App. Fehler, bei denen Wiederholen nicht hilft (Datei, Displaygröße, kein Platz), warten auf „Nochmal
versuchen“. Höchstens 5 Übertragungen je gewählter Übung.

## Grenzen
- Braucht „Gadgetbridge IMU“ ab der Fassung vom 31.12.2026, 15:58 Uhr.
- Wie lange eine Animation (320 bis 510 KB) überträgt, ist nicht gemessen; 49 KB dauerten 13 s.
- Das Band aktiviert jedes neu installierte Zifferblatt: Nach dem Vorladen ist kurz die nächste Übung zu sehen, dann schaltet die App zurück.

## Referenz-Code
- Android: `core/.../core/band/BandCourse.kt` (Ablauf), `CourseFaces.kt` (Dateien je Übung, nächster Schritt, Tasten), `app/.../infrastructure/BandCourseService.kt`
  (Broadcasts, Dateien), `services/BandCourseForegroundService.kt`, `features/learn/BandCourseCard.kt`; Zifferblätter in `app/src/main/assets/band/` (`01-Rollern` Regular, `G01Rollern` Goofy)

## Plattform-Unterschiede
Nur Android, wie die Anzeige am Band.

## Tests
`BandCourseTest` mit einem nachgebauten Band.
