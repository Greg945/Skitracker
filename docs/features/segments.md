# Abfahrten und Liftfahrten erkennen

**Stand:** iOS ✅ seit 1.0 · Android ✅; Talfahrten und Autofahrten: iOS ✅ seit 4.7, Android ✅ seit 4.7 (Build 44); stehender Lift: iOS ✅ seit 4.12, Android ✅ seit 4.12 (Build 49)

## Was es tut
Teilt den Tag in Abfahrten, Liftfahrten, Anstehen, Pausen und Gehen.

## Verhalten
- Rohart je Punkt aus Tempo und Steigrate (Barometer), dann Nachbearbeitung: Kleinstabschnitte entfernen,
  Stopps/Ziehwege unter 2 min überbrücken, Phantom-Abfahrten und Mini-Lifte umdeuten,
  Pause direkt vor einem Lift = Anstehen (außer > 20 min).
- **Talfahrt mit der Bahn** (seit iOS 4.7, `DownhillRides`): Folgt man einer Pendel-, Gondel- oder Kombibahn auf mindestens 70 % einer
  Sektion am Stück bergab (höchstens 40 m daneben, im Mittel höchstens 13 m/s, Ausreißer bis 15 s und 10 %), ist es eine
  Liftfahrt „↓“, keine Abfahrt. In Ischgl liegt keine Piste auf mehr als 27 % einer Trasse am Stück so nah (gemessen mit 35 m). Der Teil davor und
  danach bleibt Abfahrt; Warten an der Bergstation wird Anstehen. Zählt als Liftfahrt, aber nicht für Wartezeiten und (seit iOS 4.16, Android 4.16) nicht zu den Höhenmetern bergab. Sessellifte nicht
  (von Hand mit „Tag korrigieren“).
- **Lift bleibt stehen** (seit iOS 4.12, `LiftStops`): Steht man mitten auf einer Trasse (höchstens 40 m daneben, mindestens 80 m von beiden
  Stationen, höchstens 60 m Streuung, bis 90 min) und folgt ihr davor und danach je mindestens 60 m bergauf, ist es eine Liftfahrt.
  Das Stehen zählt zur Fahrzeit, nicht als Anstehen. Vorher wurden daraus ab etwa 15 s Stillstand zwei Fahrten.
- **Lift bei schlechtem Empfang** (seit 4.67, `LiftStops`): Bleibt mitten auf der Trasse nur die Höhe stehen oder fällt sie, wurden
  daraus zwei Fahrten oder sogar eine Abfahrt. Folgen zwei Abschnitte direkt hintereinander derselben Trasse bergauf (je mindestens 30 m, mindestens
  1,8 m/s, 80 m Abstand zu den Stationen), ist es eine Liftfahrt. Eine „Abfahrt“ zählt nur dazu, wenn 80 % ihrer Punkte an der Trasse liegen und sie
  nach oben führt.
- **Lift, kurz etwas anderes, Lift** (seit 5.07, `LiftStops`): Täuschen Tempo oder Höhe bis 180 s, bleibt es eine Fahrt, wenn beide Teile und das Stück
  dazwischen mitten auf derselben Trasse liegen. Endet die erste Fahrt an einer Bergstation oder beginnt die zweite an einer Talstation, bleiben es zwei.
  Kennt die Karte den Lift nicht (auch in Skigebieten ohne Paket), muss alles auf einer Geraden liegen, ohne Halt und fast gleich schnell
  (höchstens Faktor 1,5). Härtetest mit 20 Durchläufen je Stufe, „Abfahrten und Lifte genau“ vorher → nachher: synthetischer Tag 1/0/0/0 → 20/19/20/12,
  schwerer Tag 1/0/0/0 → 18/18/17/11, Tag auf echten Pisten unverändert 20/19/20/20 (Stufen 20, 28, 15–45, 40 m). Ab 40 m bleibt es unsicher.
- **Lift, der nicht wie einer aussieht** (seit 4.68, `LiftStops`): Gehen oder „Sonstiges“ ab 60 s und 50 m bergauf, im Mittel 1,8 bis 13 m/s,
  wird eine Liftfahrt, wenn 80 % der Punkte an einer Trasse liegen und mindestens die Hälfte der Trasse bergauf geht (flacher Lift, unruhige
  Höhe, ein ausgerissener Tempowert). Bei Orten schlechter als 15 m darf man um den Unterschied weiter neben jeder Trasse sein, höchstens 30 m mehr.
- **Auto und Skibus** (seit iOS 4.7): „Lift“ mit über 15 m/s (3 Punkte gehalten) und alles, was überwiegend außerhalb des Skigebiets
  liegt, ist „Sonstiges“ und zählt (seit iOS 4.16, Android 4.16) nicht zu Strecke und Höhenmetern des Tages.
- Ändert ein Update die Erkennung, werden gespeicherte Tage beim nächsten Start im Hintergrund neu ausgewertet, die neuesten
  zuerst (seit iOS 4.19, Android 4.19; vorher erst beim Öffnen, dann alle auf einmal).
- Deterministisch, versioniert (`SegmentDetector.version`); bei neuer Version wird aus den Punkten neu berechnet.
- Ergebnis wird am Tag zwischengespeichert, nicht im Backup.
- **Letzte Abfahrt** (seit iOS 4.34 und Android 4.34): Im Lift, beim Anstehen und in der Pause zeigt die Tafel auf Heute die Abfahrt davor mit Nummer,
  längster Piste, Spitze, Höhenmetern, Strecke und Dauer, dazu „Schnellste“ nach derselben Regel wie die Ansage (`run-voice.md`). Antippen
  öffnet die heutigen Fahrten. Auf der Piste verschwindet sie. Solange sie da ist, steht das Tempo klein in einer Zeile (seit 4.46, beide Apps), damit die
  Tafel nicht mehr von der Karte verdeckt.
- **Piste gerade jetzt** (seit 4.62, `MapMatcher.currentPiste`): Neben „Auf der Piste“ steht die Pistennummer, auch bei einem Halt. Gleiches Verfahren wie
  die spätere Zuordnung, aus den letzten 60 Punkten, alle 3 s und nur bei offener App. Im Lift, beim Anstehen, abseits und auf Wegen ohne Nummer steht nichts.
  Nach einer Abzweigung dauert es etwa 30 m, bis sie wechselt.
- **Pisten oben** (seit 4.60, `LiftExits`): Unter der Restzeit stehen höchstens sechs Pistennummern, die an der Bergstation losgehen,
  die nächsten zuerst, ohne die heute geschlossenen. Gezählt werden Pisten mit Nummer im Umkreis von 120 m oder nach höchstens 350 m Fahrt
  (Skiweg oder anderes Pistenstück), wenn davon noch mindestens 250 m vor einem liegen. Nicht auf dem Weg zur Mittelstation.
- **Restzeit im Lift** (seit iOS 4.20, Android 4.20): Auf Heute stehen Name des Lifts, Balken und „noch 3 min“ (unter 45 s „gleich da“). Gerechnet aus
  dem Fortschritt auf der Trasse in den letzten 90 s (`LiftProgress`), nicht aus der Fahrzeit laut Plan. Nur höchstens 40 m neben der
  Trasse, bergauf, ab 20 s und 40 m Fahrt und ab 0,8 m/s; Anstehen vorher zählt nicht; steht der Lift, verschwindet die Zeile. Fährt die Bahn mit einer zweiten Sektion
  weiter, gilt die Zeit „bis zur Mittelstation“.
  Seit 4.76: Die Zeile erscheint schon etwa 20 bis 30 s nach dem Einsteigen statt nach rund einer Minute (ab 1,8 m/s die Trasse bergauf, auch
  wenn die Erkennung noch „Gehen“ meint), und so lange gibt es keine Pistennummer. Laufen zwei Bahnen nebeneinander (A1 und A3 ab der
  Mittelstation), entscheidet die ganze Fahrt, mit welcher man unten eingestiegen ist. Bei Orten schlechter als 15 m sind bis zu 30 m mehr Abstand erlaubt.
  Am Replay mit echten Pisten: 124 von 125 Anzeigen richtig (vorher 110), bei schlechtem Empfang nie ein falscher Lift (vorher 13 von 122).
- Live-Zähler und „Im Lift / Auf der Piste“ auf Heute; Tagesablauf-Band im Tagesdetail.

## Referenz-Code
- iOS: `Core/Tracking/SegmentDetector.swift`, `Segment.swift`, `DownhillRides.swift`, `LiftStops.swift`, `DayAnalyzer.swift`, `Core/Domain/SegmentKind.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/tracking/`

## Tests
Alle Replays: Anzahl Abfahrten/Liftfahrten exakt, Grenzen < 30 s Abweichung, auch mit gedrosseltem GPS.
