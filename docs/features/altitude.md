# Höhe und Barometer-Prüfung

**Stand:** iOS ✅ seit 3.1 (Build 21), Gedächtnis für ein ausgefallenes Barometer seit Build 24, Schalter „Barometer benutzen“
seit 4.4 (Build 39), Messfehler vom 24.12.2026 seit Build 40, Barometer standardmäßig aus seit 4.5 (Build 41) · Android ✅ seit 0.3 (Build 6), Schalter seit 4.4 (Build 39),
Messfehler seit Build 39.1

## Was es tut
Die Höhe kommt aus dem Barometer, solange es zum GPS passt. Reagiert das Barometer nicht (z. B. Öffnung in einer
dichten Tasche, Feuchtigkeit, Defekt) oder hängt es zeitweise, kommt die Höhe aus dem geglätteten GPS. Höhenmeter,
Lift-Erkennung und Höhenprofil stimmen dann trotzdem ungefähr. Nach dem Tag wird die Höhe noch einmal über den
ganzen Tag geprüft und, wo nötig, nachträglich ersetzt.

## Verhalten
- **GPS-Höhe** (Kalman-Filter Höhe + Steigrate, Prozessrauschen 0,05 m²/s bzw. 0,02 (m/s)²/s): nur Fixes mit
  vertikaler Genauigkeit ≤ 8 m, Messfehler σ = max(vAcc, 3 m) · √2, Ausreißer über χ² 16 verworfen (nach 10 in Folge
  wird der Filter neu gesetzt).
- **Ungenaue GPS-Höhe** (seit iOS Build 40, Android 39.1): Kommt die Höhe aus dem GPS und gab es 10 s lang keinen Fix mit
  ≤ 8 m, zählen auch Fixes bis 40 m, über ihr größeres σ entsprechend schwächer. Meldet das Handy keine Genauigkeit, gelten
  15 m. Für Versatz und Prüfung des Barometers zählen weiter nur Fixes ≤ 8 m. Vorher blieb die Höhe eines Handys ohne
  Barometer dann stehen und es zählten keine Höhenmeter.
- **Unmögliche Höhensprünge** (iOS seit 4.96, Android seit 4.94 Build 143.1): Ändert sich die GPS-Höhe von einem Wert zum nächsten schneller als 15 m/s (plus 2 × beide
  Genauigkeiten), zählt der Sprung keine Höhenmeter, der Verlauf danach schon. 120 s lang setzt sie dann weder höchsten/tiefsten Punkt noch Versatz des
  Barometers. Nach dem Tag wird ein Ausflug bis 300 s ganz herausgerechnet, wenn die Höhe ebenso zurückspringt (`VerticalReanalysis.withoutJumps`);
  ohne Rückweg bleibt sie, wie sie ist. Barometer-Sprünge über 15 m/s + 10 m werden sofort herausgerechnet, außer nach einer Lücke über 10 s.
  Vorher brachten 30 s mit 200 m Fehler rund 200 falsche Höhenmeter. Gespeicherte Tage werden einmal neu ausgewertet (Version 17).
- **App-Neustart während der Aufnahme** (seit iOS Build 40, Android 39.1): Das Barometer zählt danach wieder ab 0. Sein Versatz
  wird deshalb vergessen, bis zum ersten neuen Wert gilt die GPS-Höhe, dann schließt es dort an und der Versatz wird wie am
  Anfang neu bestimmt. Der Neustart zählt keine Höhenmeter.
- **Höchster und tiefster Punkt** (seit iOS Build 40, Android 39.1) zählen erst, wenn die Höhe eingeschwungen ist: im
  Barometer-Modus, sobald der Startversatz aus 10 Fixes feststeht, im GPS-Modus nach 10 übernommenen Fixes. Bis dahin sind sie
  vorläufig und werden dann neu angesetzt, damit ein schlechter Startwert nicht den ganzen Tag stehen bleibt.
- **Prüfung des Barometers** (laufend): Referenz = Median der letzten 15 GPS-Fixes (höchstens aus 30 s, mindestens 5
  Fixes), Barometer-Höhe zur Zeit des mittleren Fixes. Nur Fixes **in Bewegung** (≥ 1 m/s) zählen, denn im Stand
  wandert die GPS-Höhe und das Barometer nicht. Fenster 180 s, mindestens 60 s Daten, mindestens 8 m Schwankung der
  Referenz und mindestens 1,5 × deren Rauschen.
  Steigung k (Barometer/GPS) per kleinste Quadrate, dazu der Restfehler.
  - Unplausibel: k < 0,4 oder k > 2,5 oder Restfehler > max(4 m, 3 × Rauschen der Referenz).
  - Wieder plausibel: 0,7 < k < 1,4 und Restfehler unter der Grenze.
  - Ein Urteil muss 20 s bestehen, bevor der Modus wechselt.
- **Gedächtnis** (iOS seit 3.1 Build 24, Android seit 0.5 Build 21): Am Ende einer Aufnahme steht ein Urteil fest: reagiert nicht
  (GPS-Modus und k < 0,4), folgt dem GPS (Barometer-Modus und plausibel) oder unklar (dann bleibt das alte). Hat das
  Barometer nicht reagiert, beginnt die nächste Aufnahme gleich im GPS-Modus, statt den Ausfall erst nach einigen
  Minuten zu finden. Misst es wieder, wechselt die laufende Prüfung zurück (etwa 2–3 min im ersten Lift).
  Replays ändern das Urteil nicht.
- **Schalter „Barometer benutzen“** (Einstellungen → Aufzeichnung; seit iOS 4.4. Standard seit iOS 4.5 **aus**, Gregs Wunsch vom 24.12.2026, auf Android seit 4.5 ebenfalls aus): Ausgeschaltet kommt die
  Höhe nur aus dem GPS, genau wie auf einem Handy ohne Barometer. Barometer und Apples absolute Höhe werden dann weder für
  Höhenmeter noch für Lift-Erkennung, Auto-Pause oder Sensorfusion benutzt, und es gibt keine Prüfung und kein Zurückwechseln.
  - Gilt sofort, auch mitten im Skitag und nach einem Neustart der App; der Wechsel geht ohne Sprung in der Höhe.
  - Das Gedächtnis (oben) bleibt unberührt und gilt wieder, sobald der Schalter an ist.
  - Rohdaten enthalten die Barometer-Werte weiter. Wird eine Abfahrt von Hand neu gerechnet, zählt der Schalter von jetzt.
  - Einen gespeicherten Tag rechnet „Tag korrigieren“ → „Höhe nur aus dem GPS“ nachträglich ohne Barometer ([Skitag korrigieren](day-edit.md)).
  - Gilt auch für Replays.
- **Barometer-Modus**: Höhe = Barometer + Versatz. Der Versatz startet beim Median der ersten 10 GPS-Fixes und folgt
  dem GPS danach langsam (0,3 %/s). Apples absolute Höhe ist nur ein Startwert, bis 10 Fixes da sind; ihre Sprünge
  beim Neukalibrieren (±4 m) zählen nicht. Ohne Barometer gilt die absolute Höhe direkt.
- **GPS-Modus**: Höhe = GPS-Filter. Beide Wechsel sind ohne Sprung: Beim Wechsel zu GPS klingt der alte Versatz über
  60 s ab, beim Wechsel zurück übernimmt das Barometer die aktuelle Höhe.
- **Höhenmeter**: Hysterese 2 m im Barometer-Modus und 4 m im GPS-Modus. Beim Moduswechsel wird der Zähler neu
  angesetzt, damit der Wechsel selbst keine Höhenmeter zählt. Im GPS-Modus zählt im Stand (< 1 m/s) nichts, weil die
  GPS-Höhe dort wandert; echte Änderungen zählen beim nächsten Fix in Bewegung (seit iOS 3.1 Build 22, Android 0.4 Build 18).
  Seit 4.72 wächst die GPS-Schwelle mit der gemeldeten Genauigkeit (0,6 × Genauigkeit, mindestens 4 m), und auch die Auswertung am
  Tagesende zählt GPS-Höhe nur in Bewegung (ab 1 m/s), wie schon die Live-Anzeige. Vorher machte eine Stunde Hütte ohne Barometer bis zu 300 m.
- **Stand-Punkte im GPS-Modus** (seit iOS 4.4): Schweigt das GPS, steht auch die GPS-Höhe still. Stand-Punkte (`tracking.md`)
  entstehen deshalb nur, wenn der letzte GPS-Fix schon stand (< 1 m/s). Vorher teilte ein Funkloch im Lift ihn in zwei.
- **Zählung während der Aufnahme** (seit iOS 4.4): Abfahrten und Lifte auf „Heute“ werden bei GPS-Höhe mit derselben Glättung
  erkannt wie am Tagesende, sonst zeigt die Anzeige bei gedrosseltem GPS zu viele Lifte.
- **Anschluss beim Moduswechsel**: an die Höhe vor dem auslösenden GPS-Fix, damit dessen Rauschen nicht als Sprung
  erscheint (seit iOS 3.1 Build 22, Android 0.4 Build 18).
- **Lift-Erkennung (Akku-Steuerung)** nutzt dieselbe Höhe. Im GPS-Modus gelten längere Fenster: Lift ab 60 s Steigen,
  Ende ab 15 s ohne Steigen, raus aus dem Lift nach 20 s, Aufwachen bei 10 m Höhenänderung (mit Barometer 4 m).
  Deshalb starten die Bewegungssensoren nach dem Lift etwa 10–14 s nach Beginn der Abfahrt statt nach ≤ 4 s.
- **Nach dem Tag** (beim Anzeigen und Speichern, nicht live): dieselbe Prüfung mit Fenstern um jeden Punkt
  (±90 s). Zwei Fälle werden aus der geglätteten GPS-Höhe neu gerechnet (zentrierter Median über 15 Fixes und
  gleitendes Mittel ±10 s), stetig an die Nachbarn angeschlossen:
  - unplausible Barometer-Strecken ab 60 s (wenn k passt, muss der Restfehler über 1,5 × der Grenze liegen),
  - Strecken, die live schon aus dem GPS kamen (hier zählen auch Fixes bis 40 m Genauigkeit).
  - **Geländemodell** (seit iOS 4.18, Android 4.18): Auf Ski steht man auf dem Schnee, deshalb wird die GPS-Höhe an Gelände + 1 m
    angelehnt. Je Fix der Unterschied zum Gelände, gemittelt über ±60 s und über Liftfahrten linear verbunden. Es zählen nur Fixes mit
    höchstens 15 m Lagefehler, die nicht schneller als 0,3 m/s steigen (Lift) und höchstens 20 m vom üblichen Unterschied des Tages
    abweichen. Passen weniger als 60 % oder liegt der übliche Unterschied über 30 m, bleibt das Gelände weg.
    Grenze: Eine Gondel ins Tal, die weniger als 20 m über dem Boden fährt, zählt mit.
  - **Unbrauchbare GPS-Höhe** (seit 4.67, `groundedHeights`): Meldet das GPS mehr als 35 m Höhenfehler, zählt die Geländehöhe unter dem
    Ort mit, ab 50 m voll, gewichtet nach den Fehlern beider (Gelände: 6 m + 0,3 × Lagefehler). Liegt der mittlere Unterschied über dem 1,2-Fachen der gemeldeten
    Genauigkeit, passt das Modell nicht und bleibt weg (seit 4.69). Fixes über 40 m zählen seit 4.69 auch ohne Geländemodell mit: Geglättet sind sie
    viel besser als eine stehende Höhe (Härtetest: 5 statt 98 % Fehler).
  - **Anstehen bei schlechtem Empfang** (seit 5.07): Ist die GPS-Höhe schlechter als 15 m gemeldet, zählt sie beim Anstehen und in Pausen nicht zu den
    Höhenmetern des Tages; die Änderung zählt beim nächsten Punkt danach. Der Aufstieg war im Härtetest am synthetischen und am schweren Tag vorher um 8 bis 28 % daneben, jetzt um 1 bis 9 %.
    Die Höhenmeter **bergab** eines Skitags sind die Summe der Abfahrten und waren davon nie betroffen (1 bis 5 %, ab 40 m bis 10 %).
  Die gespeicherten Punkte bleiben unverändert. Höhenmeter des Tages (seit 4.75 immer die Summe der Abfahrten) und Abschnitte kommen aus der neu gerechneten
  Höhe (bis iOS 4.17 blieben beim Beenden versehentlich die Live-Werte stehen, mit GPS-Höhe rund 5 % zu hoch; gespeicherte Tage werden
  beim nächsten Öffnen neu gerechnet). Auch während der Aufnahme zählt bei GPS-Höhe „Bergab“ aus den Abfahrten mit geglätteter Höhe.
- **Tagesdetail**: Unter „Höhenverlauf“ steht ein Hinweis, z. B. „Höhe aus GPS (10:12–11:40), Barometer reagierte
  nicht (k = 0,0).“, kam die Höhe den ganzen Tag
  aus dem GPS: „Höhe aus GPS: Barometer ist aus, fehlt oder reagiert nicht.“
- **Sensoren live** (Entwickler): Gruppe „Höhe für die Auswertung“ mit Quelle, k, Restfehler und Höhe.
- **Sensorfusion**: Das Barometer geht nur in die Fusion ein, wo es plausibel ist (Anteil „Barometer genutzt“ in der
  Bahn-Qualität). Auf der Abfahrt stützt zusätzlich das Geländemodell die Höhe (Gelände + 1 m,
  σ = 3 m + 3 m · tan(Neigung)), siehe [Sensorfusion](sensor-fusion.md).
- Ältere Tage (Trackpunkte ohne GPS-Höhe) bleiben, wie sie sind.

Schwellwerte: `VerticalTuning` in `TrackingTuning.vertical` und `PowerPolicy.Tuning`.

## Referenz-Code
- iOS: `ios/Skitracker/Core/Tracking/VerticalEstimator.swift` (live), `VerticalReanalysis.swift` (nach dem Tag),
  `TrackingEngine.swift`, `Core/Power/PowerPolicy.swift`, `Core/Tracking/DayAnalyzer.swift`,
  `Features/History/DayDetailView.swift` (`AltitudeSourceNote`), `Features/Debug/SensorInspectorView.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/tracking/VerticalEstimator.kt`, `TrackingEngine.kt`, Codec in `core/.../core/tracking/TrackPoint.kt`

## Plattform-Unterschiede
- Apples absolute Höhe (`CMAltimeter`) gibt es nur auf iOS. Auf Android startet der Versatz direkt aus dem GPS.
- Android-Geräte ohne Barometer: dort ist die Höhe immer aus dem GPS (Quelle „GPS“, Hinweis „kein Barometer“).
  Die Hysterese von 4 m im GPS-Modus ersetzt die bisherigen 8 m auf Android.
  Die Replays liegen damit auf Android in denselben Toleranzen wie auf iOS (`:core:test`).
- Android zeigt den Schalter „Barometer benutzen“ nur auf Handys mit Barometer (ohne gibt es nichts zu schalten).
- Bekannte Grenze: nur GPS-Höhe und gedrosseltes GPS („Ausgewogen“) können einen Lift bei starkem GPS-Rauschen in zwei teilen
  (`ischgl_hard_day`: 6 statt 5 Lifte).
- Trackpunkte speichern Quelle und GPS-Höhe (Codec v4/v5, `../formats.md`). Android liest und schreibt v4/v5 (iOS-Backups ab 3.1 lassen sich importieren).

## Tests
`ios/SkitrackerTests/Tracking/VerticalEstimatorTests.swift`, dazu `MeasurementErrorTests.swift` bzw. auf Android
`MeasurementErrorsTest.kt` (ungenaue GPS-Höhe, Neustart, Startwert, Tempo ohne Doppler). Alle Fälle sind synthetisch; Gregs Spaziergang liegt
nicht im Repo.
- Blockiertes Barometer: Wechsel ≤ 120 s nach 8 m, Höhenmeter ± 20 %, Lifte und Abfahrten erkannt; dazu Tagesreplays
  mit konstantem Barometer.
- Gesund mit +8 m/h Drift und vAcc 5 m: bleibt im Barometer-Modus, Höhenmeter ± 5 %; die drei Tagesreplays ohne Wechsel.
- Schalter aus: nie Barometer, Höhenmeter wie ganz ohne Barometer, Umschalten mitten am Tag ohne Sprung; die drei
  Tagesreplays mit denselben Abfahrten und Liften, Höhenmeter ± 20 %.
- Hängt 10 min: Wechsel zu GPS und zurück ohne Sprung > 1 m.
- Apple-Neukalibrierung ±4 m: keine Höhenmeter.
- Lift mit blockiertem Barometer (Profil Technik): Lift erkannt, Sensoren ≤ 20 s nach Beginn der Abfahrt an.
- Nachrechnung ist idempotent; der Codec liest v1 und schreibt v4/v5.
- Alter Engine-Zustand mit `AltitudeFusion` lässt sich weiter laden.
- Fusion: blockiertes Barometer wird nicht genutzt; das Geländemodell senkt den Höhenfehler; beim Umstecken kein
  Höhensprung > 0,5 m.
