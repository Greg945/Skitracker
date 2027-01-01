# Huawei Band als Anzeige

**Stand:** iOS ➖ · Android ✅ seit 4.94, Patch 9, Zifferblatt „ski-kombi“ seit Patch 10 (seit 5.05 unter Berg statt „Entwickler“; mit dieser App am echten Band noch nicht geprüft)

## Was es tut
Das Huawei Band am Handgelenk zeigt während des Skitags die Werte vom Handy und dient als Fernbedienung zum Blättern. Es misst dabei nichts:
Am Arm sagen die Sensordaten wenig aus. Der zweite Modus, das Band am Schienbein als Sensor, steht in [band-test.md](band-test.md).

## Verhalten
- Berg → Übersicht → **Huawei Band** (auch über die Suche der Einstellungen; bis 5.04 unter „Entwickler“). Die Zeile dort zeigt, welcher Modus an ist. Modi: „Aus“, „Sensor“ oder „Anzeige“. Es gilt immer nur ein Modus. „Anzeige“ lässt sich auch mitten
  im Skitag ein- und ausschalten, „Sensor“ nur ohne laufende Aufnahme. Das Akku-Profil bleibt in der Anzeige unverändert.
- Voraussetzung: „Gadgetbridge IMU“ (`nodomain.freeyourgadget.gadgetbridge.imu`) auf demselben Handy, mit dem Band verbunden, und am Band das
  Zifferblatt „ski-kombi“. Alles läuft über Broadcasts auf dem Handy, ohne Netz.
- Gesendet wird, solange ein Skitag läuft, auch bei ausgeschaltetem Bildschirm. Endet er (oder der Test, oder man
  schaltet die Anzeige aus), schickt die App zweimal im Abstand von 1 s den Status **BEREIT** (`icon` 601) mit Tempo 0. Danach hält Gadgetbridge
  IMU BEREIT selbst (Schalter „BEREIT statt Wetter“). Das Zahlenrad geht nach 30 s, die Musik-Ansicht nach 2 min auf ihre normale Anzeige zurück.

| Anzeige am Band | Inhalt | Wie oft |
|---|---|---|
| Tempozahl (`value`) | echtes Tempo, 0 bis 99 km/h; ohne GPS 0 | jede Sekunde |
| Zahlenrad (`percent`) | Tempo, 0 bis 99 km/h; ohne GPS 0 | jede Sekunde |
| Maximum (`max`) | Höchsttempo des Tages, nie kleiner als das Tempo | jede Sekunde |
| Temperatur (`min`) | °C auf der eigenen Höhe, siehe unten | jede Sekunde |
| Status (`icon`) | Abfahrt, Lift, Pause (unter 3 km/h), kein GPS (in Fahrt 20 s ohne neuen Ort), nach dem Skitag Bereit | jede Sekunde |
| Musik-Ansicht | zwei Zeilen Text, siehe unten | jede Sekunde |
| Balken der Musik-Ansicht | Tempo im Vergleich zum Höchsttempo, im Lift der Weg bis zur Station | jede Sekunde |

Tempozahl, Maximum, Temperatur und Status gehen zusammen mit `mode` = 63 in einem Broadcast, Zahlenrad und Musik-Ansicht je in einem eigenen.
Die Strecke steht nicht mehr auf dem Zifferblatt, nur in der Musik-Ansicht (Gregs Wunsch vom 30.12.2026).

**Temperatur:** aus der gespeicherten Vorhersage von Open-Meteo ([weather.md](weather.md)), nach Uhrzeit und Höhe zwischen Tal und Berg
gerechnet. Das Handy misst sie nicht. Sie reicht ohne Netz bis zu 3 Tage; danach fehlt `min`, statt einen alten Wert zu zeigen.

Seiten der Musik-Ansicht:
1. **Start:** Piste oder Lift, auf dem man gerade ist, sonst der Ort in Worten („80 m neben Piste 12“, „Bei der Talstation …“); ohne GPS
   „Kein GPS“. Darunter die Strecke auf Ski heute, ohne Lifte.
2. **Handy:** Akku des Handys („lädt“ am Kabel), darunter die Höhe.
3. **Abfahrt:** laufende oder letzte Abfahrt mit Höchsttempo, Höhenmetern, Strecke und Dauer.
4. **Tag:** Abfahrten, Strecke, Höhenmeter bergab, Höchsttempo.
5. **Navi:** nächster Schritt und Restweg, nur bei laufender Navigation.

Eingaben (Belegung von Claude gewählt, Greg hat sie am 29.12.2026 freigestellt):
- **Vor / Zurück** blättern, **Play/Pause** springt zu Seite 1. Das Band meldet je nach Zustand `play` oder `pause`, beides wirkt gleich.
- **Lauter / Leiser** haben nur im Snowboard-Kurs eine Funktion ([band-course.md](band-course.md)). Gesten, Antworten und Kamera haben noch keine. Gesten werden nicht eingeschaltet, sie kosten Akku.
- Solange Skitracker Text zeigt, steuern die Tasten nicht die Handy-Musik.

„Eine Minute Testwerte schicken“ zeigt ohne Skitag eine erfundene Abfahrt, einen Lift und eine Pause. „Letzte Taste vom Band“ zeigt, was ankam.

Ist der [Snowboard-Kurs auf dem Band](band-course.md) an, kommt vor Seite 1 die Seite „Übung“ dazu, und Play/Pause springt von den anderen Seiten dorthin.
Während eine Animation übertragen wird, schickt die App keine Live-Werte.

## Grenzen
- Das Zahlenrad bewegt sich erst ab 50 Schritten am Tag (Grenze von Gadgetbridge IMU), die Tempozahl sofort.
- Das Band zeigt nie eine Temperatur über dem Tempo. Bei Plusgraden hebt Gadgetbridge IMU deshalb im Stand die Tempozahl auf die Temperatur an
  (Schalter „Tempo nie unter Temperatur“). Ist er aus, wie derzeit bei Greg, steht im Stand bei Plusgraden 0 als Temperatur. Skitracker schickt immer das echte Tempo.
- Ob etwas am Band ankommt, erfährt die App nicht.
- Im Hintergrund werden Abfahrten, Lift und Piste alle 10 s neu bestimmt statt alle 3 s, das Tempo jede Sekunde.

## Referenz-Code
- Android: `core/.../core/band/BandDisplay.kt` (Werte, Seiten, Tasten), `TrackingSession.bandValues()`,
  `app/.../infrastructure/BandDisplayService.kt` (Broadcasts), gestartet in `TrackingForegroundService`, Ansicht in `features/band/BandScreen.kt`

## Plattform-Unterschiede
Nur Android: „Gadgetbridge IMU“ läuft nur dort und nimmt die Werte auf demselben Handy entgegen.

## Tests
`BandDisplayTest` (Wertebereiche, echtes Tempo, Blättern, Text), `WeatherTemperatureTest` und `DayStoreTest.bandValuesAreFreshInTheBackground`.
