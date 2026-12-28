# Skitag aufzeichnen (Tracking)

**Stand:** iOS ✅ seit 1.0 · Android ✅ seit 0.2; Tempo-Prüfung, frischer Tacho und Schutz vor Abbruch: iOS ✅ seit 4.7, Android ✅ seit 4.7 (Build 44)

## Was es tut
Zeichnet einen Skitag im Hintergrund auf: Strecke, Höhenmeter, Höchsttempo, Zeit in Bewegung, Live-Werte.

## Verhalten
- Start von Hand auf **Heute** (Schieber „Skitag starten“), Stopp dort. Auto-Start/-Stopp siehe `power-automation.md`.
- Läuft im Hintergrund weiter, auch nach App-Neustart oder Absturz (Zustand wird wiederhergestellt).
- Filter für GPS-Punkte: Ausreißer, schlechte Genauigkeit, Sprünge; beim Start werden zu alte (gecachte) Punkte
  verworfen (`TrackingTuning.maxLocationAgeAtStart`).
- **Grobe Orte** (seit 4.67): Normal zählen Orte bis 25 m Genauigkeit. Kam 3 s lang kein solcher, zählt auch einer bis 60 m, wenn sein
  Doppler-Tempo verlässlich ist (höchstens 2 m/s Fehler). Orte ohne Tempo (WLAN, Mobilfunk) nie, sie sprängen in der Hütte hin und her.
- **Hinweis bei schlechtem Empfang** (seit 4.70, `ReceptionMonitor`): Ist das GPS in der Fahrt im Mittel über etwa 90 s schlechter als 25 m,
  steht auf „Heute“ ein Hinweis mit dem Wert und dem Rat, das Handy weiter außen zu tragen; er verschwindet unter 18 m. Lifte und Pausen zählen
  nicht, dort ist das GPS absichtlich gedrosselt. Beginn und Ende stehen im Protokoll. Vorher zeigte ein Chip auf der Karte nur den letzten Wert.
- Höhe: Barometer-Höhe mit Versatz aus dem GPS, solange das Barometer zum GPS passt, sonst GPS-Höhe; Höhenmeter mit
  Hysterese 2 m (GPS-Modus 4 m). Details: [Höhe und Barometer-Prüfung](altitude.md).
- Höchsttempo zählt erst nach 3 Messungen in Folge; Distanz über Doppler-Tempo integriert.
- Ohne verlässliches Doppler-Tempo (Genauigkeit schlechter als 2 m/s; seit iOS Build 40, Android 39.1) kommt das Tempo aus den
  Positionen über 10 s, auch für die Distanz. Fürs Höchsttempo zählt es nur, solange es in dieser Aufnahme noch gar kein
  Doppler-Tempo gab; mit dem ersten beginnt das Höchsttempo neu. Vorher machte GPS-Zittern daraus Tempospitzen und zu viel Strecke.
- **Unmögliche Tempo-Sprünge** (seit iOS 4.7, `SpeedGate`): Ein Doppler-Wert, der mehr als 8 m/s² Beschleunigung oder 25 m/s² Bremsen
  (plus 3 × Messfehler) bräuchte, zählt nicht. Passen 3 Messungen hintereinander zueinander, gilt der neue Wert.
- **Falsches Tempo über mehrere Sekunden** (iOS seit 4.96, Android seit 4.94 Build 143.1, `DopplerCheck`): Das Doppler-Tempo wird mit dem Weg zwischen den Orten der
  letzten 4 s verglichen. Liegen der neue Wert und der Mittelwert beide mehr als 6 m/s darüber (bei ungenauem GPS mehr: 2 × Genauigkeit / Dauer), zählt
  der Wert nicht, das Tempo kommt dann aus den Orten. Über 45 m/s zählt nie. Ohne genügend Orte (Lücke über 2,5 s, gedrosseltes oder stehendes GPS) gilt der Wert.
  Vorher machten 8 s mit falschen 252 km/h daraus den Tagesrekord.
- **Tempo-Glättung nach Genauigkeit** (seit iOS 4.11, Android 4.11, `SpeedEstimator`, vorher fest 50 %): Kalman-Filter mit einer Größe, Messfehler =
  gemeldete Tempo-Genauigkeit (mindestens 0,3 m/s, ohne Doppler 1,5 m/s), Prozessrauschen 1,5 m/s je √s. Abweichung vom wahren
  Tempo in den Fusions-Replays: 0,15 statt 0,6–0,7 m/s; mit zusätzlichem Rauschen von 1,5 m/s etwa gleich (1,1–1,2).
- **Rückweg nach einem falschen Ort** (seit iOS 4.11, Android 4.11, `LocationFilter`): Passen 3 als Sprung verworfene Punkte zueinander, gilt der neue
  Ort. Die Strecke dorthin zählt nicht.
- **Ortssprünge** (iOS seit 4.96, Android seit 4.94 Build 143.1): War der alte Ort gut belegt (60 Punkte), muss ein unmöglich weit entfernter neuer zusätzlich 10 s halten;
  zurück zum alten geht es bis 5 min danach sofort. Ein einzelner Zacken unter 45 m/s fällt weg, wenn der Ort in höchstens 3 s weiter springt als
  1,5 × Doppler-Tempo + 10 m + beide Ungenauigkeiten. Schon der nächste Punkt gilt wieder, damit bei falschem Tempo keine Orte verloren gehen.
- **Normale Daten bleiben:** Abfahrten mit 130 km/h, 14 m/s Sinken und Notbremsungen verlieren im Test keinen Punkt, die Ischgl-Replays mit schlechtem Empfang
  höchstens 2 von rund 2800, die echte Aufnahme vom 26.12.2026 keinen (alle Werte unverändert).
- **Tacho ohne neue Punkte** (seit iOS 4.7): Kommt 4 s lang kein GPS-Punkt, sinkt das angezeigte Tempo auf höchstens
  (20 m + 1,5 × Mindestabstand) / Alter, unter 1 m/s auf 0. Vorher blieb der letzte Wert stehen.
- **Höchsttempo des Tages** gehört zu einer Abfahrt: War man außerhalb der Abfahrten schneller (Auto, Skibus), gilt das der
  schnellsten Abfahrt (seit iOS 4.7). Seit iOS 4.85 ist es immer genau das der schnellsten Abfahrt, auch auf der Tafel während der Aufnahme: Der Tacho misst
  ungeglättet, und Tag, Abfahrt und Rekord zeigten bis zu 0,2 km/h Unterschied. Gespeicherte Tage werden einmal neu ausgewertet.
- **Strecke gegen die Luftlinie geprüft** (Android seit 4.85 Build 133.2, iOS seit 4.90; `DistanceCheck`): Manche GPS-Chips melden
  langsames Tempo zu niedrig. Alle 30 s wird die Strecke aus dem Tempo mit der Luftlinie verglichen. Was über die Ungenauigkeit
  der beiden Orte hinaus fehlt (0,75 × beide Genauigkeiten zusammen), kommt dazu, höchstens 50 % der gefahrenen Strecke, im Stand also
  nichts. Nach Funkloch oder Ortssprung beginnt der Vergleich neu. Gilt für Tag, Abfahrten und Lifte; das Höchsttempo ändert sich nicht.
  Gespeicherte Tage bekommen das erst mit der Neuauswertung (Version 17, iOS 4.96, Android 4.94 Build 143.1), und nur in den Abschnitten; die Tagesstrecke
  bleibt wie aufgezeichnet. An 12 echten und Test-Tagen wurden 17 von 78 Abschnitten länger, meist unter 1 %, kurze Gehabschnitte bis 25 % (50 auf 62 m bei 76 m Luftlinie).
  Skateboard-Test am Redmi (rund 1250 m): 1240 m statt 1149 m. Ischgl-Replays: Fehler 1,4 / 1,6 / 0,5 % statt 1,7 / 2,0 / 1,3 %.
- **Strecke in GPS-Löchern** (seit iOS 4.44 und Android 4.44, `GapDistance`): Über 10 s ohne Punkt zählt Tempo × Zeit nur zwischen Luftlinie und
  dem 1,5-fachen davon; über 120 s die Luftlinie ab 100 m (vorher am Tag gar nichts). Nie bei mehr als 40 m/s. Die Bewegungszeit wächst so mit, dass
  „Ø in Bewegung“ gleich bleibt. `ischgl_hard_day` mit 140 s
  Funkloch: Tagesstrecke −2,0 % statt −6,3 %. Mit künstlichen Löchern von 30 bis 200 s sinkt der Fehler der Tagesstrecke um 34 bis 69 %.
- **Schutz vor Abbruch** (seit iOS 4.7, `RecordingGuard`): Mit Standort „Immer“ weckt iOS die beendete App beim nächsten größeren
  Ortswechsel, und der Tag geht weiter. Unabhängig davon kommt 20 min nach dem letzten Lebenszeichen die Mitteilung
  „Aufzeichnung unterbrochen“. Nie bei Replays. Läuft beim App-Start kein Skitag, werden beide Netze
  abgebaut (seit 4.32, auf Android der Wecker der Abbruch-Wache seit 4.32), sonst weckt iOS die App weiter. Seit 4.43 zeigt Einstellungen → Automatik & Sicherheit → „Nach Abbruch weiter
  aufzeichnen“, ob „Immer“ erlaubt ist, und fragt danach bzw. öffnet die iOS-Einstellungen. Vorher fragte nur der Auto-Start. Android seit 4.43 gleich (dort startet der Dienst selbst neu, braucht für GPS aber „Immer zulassen“).
- Beim ersten echten Skitag fragt die App einmal nach Mitteilungen (seit iOS 4.7). Vorher nur beim Einschalten des Auto-Starts;
  Sturz-Hinweis, Heimweg und Signatur-Warnung kamen sonst nie an.
- **Standort fehlt** (seit iOS 4.22, `PermissionsService.locationProblem`): Ist er abgelehnt oder „Genauer Standort“ aus, steht das auf
  Heute, Antippen öffnet die iOS-Einstellungen. Abgelehnt: Der Skitag beginnt gar nicht erst. Passiert es während der Aufzeichnung, kommt
  sofort eine Mitteilung. Bis zum ersten brauchbaren Punkt steht dort „Suche GPS …“. Nie bei Replays. Vorher lief der Tag leer weiter.
  Android (seit 4.22): Hinweis auf Heute und Antippen öffnet die App-Einstellungen; eine Mitteilung beim Abschalten gibt es nicht,
  denn Android beendet die App, wenn man ihr den Standort entzieht.
- **Offener Tag von früher** (seit iOS 4.29): Ist der letzte Punkt nicht von heute und älter als 2 h (z. B. Akku leer), wird der Tag beim
  nächsten Öffnen mit dem letzten Punkt abgeschlossen statt fortgesetzt; ohne Punkte wird er gelöscht. Vorher lief er weiter und zwei
  Tage wurden zu einem. Android seit 4.29 gleich; dort öffnete „Zum Tag“ den fertigen Tag schon vorher direkt.
- Scheitert der Start, bleibt kein leerer Skitag zurück (seit iOS 4.22, Android 4.22).
- Höchster Punkt und Neustart der App mitten am Tag: siehe [Höhe](altitude.md).
- Steht das GPS 20 s still und das Barometer ist ruhig, werden Stand-Punkte gesetzt (für gedrosseltes GPS).
- Modus **Skifahren** oder **Testmodus Gehen** (eigene Schwellwerte, Gehen-Tage zählen nicht in die Statistik).
  Beim Gehen wird das GPS im „Lift“ nie gedrosselt, weil dort schon leichtes Bergaufgehen als Lift gilt (Android seit 4.85
  Build 133.1, iOS seit 4.90). Skitage bleiben wie eingestellt.
- **Speicher voll** (seit iOS 4.48 und Android 4.48, `StorageSpace`): Unter 300 MB frei warnt „Heute“ (geprüft beim Öffnen der App), unter 100 MB
  werden keine Rohdaten mehr mitgeschrieben. Klappt das Sichern nicht, steht das auf „Heute“, die Punkte bleiben vorgemerkt und der nächste
  Versuch folgt im normalen Takt; danach verschwindet die Meldung.
- Rohdaten können zusätzlich als `.skireplay` gespeichert werden (Schalter im Testmodus, Standard an).
- Alle Schwellwerte in `TrackingTuning`. Kein Netz während der Aufzeichnung.

## Referenz-Code
- iOS: `Core/Tracking/TrackingEngine.swift`, `Filters.swift`, `TrackingTuning.swift`, `TrackingMode.swift`,
  `SpeedGate.swift`, `Services/TrackingService.swift`, `RecordingGuard.swift`, `Infrastructure/LiveSensors/`, `Infrastructure/Persistence/`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/tracking/`, `core/.../core/session/TrackingSession.kt`, `app/.../services/TrackingForegroundService.kt`, `app/.../infrastructure/LiveSensors.kt`

## Plattform-Unterschiede
- Android: Aufzeichnung als Vordergrunddienst (`foregroundServiceType="location"`) mit dauerhafter Mitteilung und
  „Beenden“-Knopf; nach einem Neustart der App läuft ein offener Tag weiter.
- Schutz vor Abbruch auf Android: kein Neustart durch das System (ein Standort-Vordergrunddienst darf nicht aus dem
  Hintergrund starten), nur die Mitteilung „Aufzeichnung unterbrochen“ über einen Wecker (`RecordingGuard.kt`). Nach
  Mitteilungen fragt Android schon beim ersten Öffnen der App.
- Android hat keinen Bewegungs-Coprozessor wie `CMMotionActivity`: Es gibt keine Aktivitäts-Ereignisse. Die Erkennung
  kommt ohne aus (Stillstand und Lift über Tempo und Barometer).
- GPS-Höhe: Android liefert Höhe über dem Ellipsoid. Ab Android 14 wird die Meereshöhe des Systems genommen, davor
  eine feste Geoid-Korrektur für die Alpen (47,5 m).
- Barometer: Luftdruck in hPa wird in kPa umgerechnet, relative Höhe über die Standard-Atmosphäre. Geräte ohne
  Barometer (z. B. Redmi Note 10 Pro): nur GPS-Höhe. Dann zählen Höhenmeter im GPS-Modus erst ab 4 m Änderung statt 2 m
  (siehe `altitude.md`), weil GPS-Höhe um mehrere Meter rauscht.
  Jedes iPhone hat ein Barometer; seit iOS 4.4 lässt es sich in den Einstellungen ausschalten (`altitude.md`).
- Beschleunigung/Gyroskop werden auf die iOS-Konvention umgerechnet (Einheit g, Vorzeichen wie Core Motion), damit
  Replays und Schwellwerte gleich bleiben.
- Speicher: Dateien je Tag (`day.json`, Trackpunkt-Blöcke im selben Binärformat) statt SwiftData.

## Tests
Golden-Test mit den drei Ischgl-Replays: Distanz, Höhe, Höchsttempo im Toleranzbereich. Tempo-Sprünge und Tacho: `DownhillRidesTests`. Künstliche Ausreißer in Ort,
Tempo und Höhe: `ImplausibleGPSTests` bzw. `ImplausibleGpsTest`.
Offen am Gerät: Neustart im Hintergrund durch iOS, keine Fehlmeldung in langen Pausen.
