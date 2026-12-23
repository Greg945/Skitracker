# Höhe und Barometer-Prüfung

**Stand:** iOS ✅ seit 3.1 (Build 21), Gedächtnis für ein ausgefallenes Barometer seit Build 24, Schalter „Barometer benutzen“
seit 4.4 (Build 39) · Android ✅ seit 0.3 (Build 6), Schalter ⏳

## Was es tut
Die Höhe kommt aus dem Barometer, solange es zum GPS passt. Reagiert das Barometer nicht (z. B. Öffnung in einer
dichten Tasche, Feuchtigkeit, Defekt) oder hängt es zeitweise, kommt die Höhe aus dem geglätteten GPS. Höhenmeter,
Lift-Erkennung und Höhenprofil stimmen dann trotzdem ungefähr. Nach dem Tag wird die Höhe noch einmal über den
ganzen Tag geprüft und, wo nötig, nachträglich ersetzt.

## Verhalten
- **GPS-Höhe** (Kalman-Filter Höhe + Steigrate, Prozessrauschen 0,05 m²/s bzw. 0,02 (m/s)²/s): nur Fixes mit
  vertikaler Genauigkeit ≤ 8 m, Messfehler σ = max(vAcc, 3 m) · √2, Ausreißer über χ² 16 verworfen (nach 10 in Folge
  wird der Filter neu gesetzt).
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
- **Schalter „Barometer benutzen“** (Einstellungen → Aufzeichnung, Standard an; seit iOS 4.4): Ausgeschaltet kommt die
  Höhe nur aus dem GPS, genau wie auf einem Handy ohne Barometer. Barometer und Apples absolute Höhe werden dann weder für
  Höhenmeter noch für Lift-Erkennung, Auto-Pause oder Sensorfusion benutzt, und es gibt keine Prüfung und kein Zurückwechseln.
  - Gilt sofort, auch mitten im Skitag und nach einem Neustart der App; der Wechsel geht ohne Sprung in der Höhe.
  - Das Gedächtnis (oben) bleibt unberührt und gilt wieder, sobald der Schalter an ist.
  - Rohdaten enthalten die Barometer-Werte weiter. Wird eine Abfahrt von Hand neu gerechnet, zählt der Schalter von jetzt.
  - Gilt auch für Replays.
- **Barometer-Modus**: Höhe = Barometer + Versatz. Der Versatz startet beim Median der ersten 10 GPS-Fixes und folgt
  dem GPS danach langsam (0,3 %/s). Apples absolute Höhe ist nur ein Startwert, bis 10 Fixes da sind; ihre Sprünge
  beim Neukalibrieren (±4 m) zählen nicht. Ohne Barometer gilt die absolute Höhe direkt.
- **GPS-Modus**: Höhe = GPS-Filter. Beide Wechsel sind ohne Sprung: Beim Wechsel zu GPS klingt der alte Versatz über
  60 s ab, beim Wechsel zurück übernimmt das Barometer die aktuelle Höhe.
- **Höhenmeter**: Hysterese 2 m im Barometer-Modus und 4 m im GPS-Modus. Beim Moduswechsel wird der Zähler neu
  angesetzt, damit der Wechsel selbst keine Höhenmeter zählt. Im GPS-Modus zählt im Stand (< 1 m/s) nichts, weil die
  GPS-Höhe dort wandert; echte Änderungen zählen beim nächsten Fix in Bewegung (seit iOS 3.1 Build 22, Android 0.4 Build 18).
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
  - Strecken, die live schon aus dem GPS kamen.
  Die gespeicherten Punkte bleiben unverändert. Höhenmeter des Tages und Abschnitte kommen aus der neu gerechneten
  Höhe.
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
- Der Schalter „Barometer benutzen“ fehlt auf Android noch (dort laufen Handys ohne Barometer von selbst nur mit GPS).
- Android hat die Regel für Stand-Punkte im GPS-Modus und die geglättete Live-Zählung noch nicht (nächster Sync). Die Stand-Punkte
  betreffen dort nur Handys mit einem Barometer, das nicht reagiert; ohne Barometer gibt es keine.
- Bekannte Grenze: nur GPS-Höhe und gedrosseltes GPS („Ausgewogen“) können einen Lift bei starkem GPS-Rauschen in zwei teilen
  (`ischgl_hard_day`: 6 statt 5 Lifte).
- Trackpunkte speichern Quelle und GPS-Höhe (Codec v4/v5, `../formats.md`). Android liest und schreibt v4/v5 (iOS-Backups ab 3.1 lassen sich importieren).

## Tests
`ios/SkitrackerTests/Tracking/VerticalEstimatorTests.swift`. Alle Fälle sind synthetisch; Gregs Spaziergang liegt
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
