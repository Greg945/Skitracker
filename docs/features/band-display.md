# Huawei Band als Anzeige

**Stand:** iOS ➖ · Android ✅ seit 4.94, Patch 9 (unter „Entwickler“, am echten Band noch nicht geprüft)

## Was es tut
Das Huawei Band am Handgelenk zeigt während des Skitags die Werte vom Handy und dient als Fernbedienung zum Blättern. Es misst dabei nichts:
Am Arm sagen die Sensordaten wenig aus. Der zweite Modus, das Band am Schienbein als Sensor, steht in [band-test.md](band-test.md).

## Verhalten
- Einstellungen → Entwickler → **Huawei Band**: „Aus“, „Sensor“ oder „Anzeige“. Es gilt immer nur ein Modus. „Anzeige“ lässt sich auch mitten
  im Skitag ein- und ausschalten, „Sensor“ nur ohne laufende Aufnahme. Das Akku-Profil bleibt in der Anzeige unverändert.
- Voraussetzung: „Gadgetbridge IMU“ (`nodomain.freeyourgadget.gadgetbridge.imu`) auf demselben Handy, mit dem Band verbunden, und am Band das
  Zifferblatt „ski-rad“. Alles läuft über Broadcasts auf dem Handy, ohne Netz.
- Gesendet wird, solange ein Skitag läuft, auch bei ausgeschaltetem Bildschirm. Danach holt sich das Band selbst seine normale Anzeige zurück
  (Zahlenrad nach 30 s, Musik und Wetter nach 2 min).

| Anzeige am Band | Inhalt | Wie oft |
|---|---|---|
| Zahlenrad (`percent`) | Tempo, 0 bis 99 km/h; ohne GPS 0 | jede Sekunde |
| Maximum (`max`) | Höchsttempo des Tages | bei Änderung, höchstens alle 15 s, sonst jede Minute |
| Strecke (`min`) | ganze km auf Ski, ohne Lifte | wie Maximum |
| Status (`icon`) | Abfahrt, Lift, Pause (unter 3 km/h), kein GPS (in Fahrt 20 s ohne neuen Ort) | wie Maximum |
| Musik-Ansicht | zwei Zeilen Text, siehe unten | jede Sekunde |
| Balken der Musik-Ansicht | Tempo im Vergleich zum Höchsttempo, im Lift der Weg bis zur Station | jede Sekunde |

Seiten der Musik-Ansicht:
1. **Jetzt:** Tempo, Piste und Höchsttempo; im Lift der Name und die Restzeit.
2. **Abfahrt:** laufende oder letzte Abfahrt mit Höchsttempo, Höhenmetern, Strecke und Dauer.
3. **Tag:** Abfahrten, Strecke, Höhenmeter bergab, Höchsttempo.
4. **Handy:** Höhe und Akku des Handys („lädt“ am Kabel).
5. **Navi:** nächster Schritt und Restweg, nur bei laufender Navigation.

Eingaben (Belegung von Claude gewählt, Greg hat sie am 29.12.2026 freigestellt):
- **Vor / Zurück** blättern, **Play/Pause** springt zu Seite 1. Das Band meldet je nach Zustand `play` oder `pause`, beides wirkt gleich.
- **Lauter / Leiser**, Gesten, Antworten und Kamera haben noch keine Funktion. Gesten werden nicht eingeschaltet, sie kosten Akku.
- Solange Skitracker Text zeigt, steuern die Tasten nicht die Handy-Musik.

„Eine Minute Testwerte schicken“ zeigt ohne Skitag eine erfundene Abfahrt, einen Lift und eine Pause. „Letzte Taste vom Band“ zeigt, was ankam.

## Grenzen
- Das Zahlenrad bewegt sich erst ab 200 Schritten am Tag (Grenze von Gadgetbridge IMU).
- Ist die Strecke in km größer als das Höchsttempo, zeigt das Zifferblatt beim Maximum die Strecke. In der Musik-Ansicht stimmt es.
- Ob etwas am Band ankommt, erfährt die App nicht.
- Im Hintergrund werden Abfahrten, Lift und Piste alle 10 s neu bestimmt statt alle 3 s, das Tempo jede Sekunde.

## Referenz-Code
- Android: `core/.../core/band/BandDisplay.kt` (Seiten, Tasten, Sendeabstände), `TrackingSession.bandValues()`,
  `app/.../infrastructure/BandDisplayService.kt` (Broadcasts), gestartet in `TrackingForegroundService`, Ansicht in `features/debug/BandTestScreen.kt`

## Plattform-Unterschiede
Nur Android: „Gadgetbridge IMU“ läuft nur dort und nimmt die Werte auf demselben Handy entgegen.

## Tests
`BandDisplayTest` (Wertebereiche, Sendeabstände, Blättern, Text) und `DayStoreTest.bandValuesAreFreshInTheBackground`.
