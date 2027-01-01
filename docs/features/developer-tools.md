# Entwickler-Werkzeuge (Sensoren live, Sensor-Labor, Replay-Diagnose)

**Stand:** iOS ✅ seit 1.0 · Android ✅ seit 4.93 (Fusion A/B und Höhenquelle seit 0.4 Build 17, Sensor-Labor und Replay-Diagnose seit 4.93)

## Was es tut
Hilft beim Prüfen ohne echten Skitag.

## Verhalten
- Der Abschnitt „Entwickler“ steht auf iOS seit 4.5 wieder immer in den Einstellungen (Gregs Wunsch). Von iOS 4.0 bis 4.4 und auf
  Android (seit 1.1) ist er versteckt: siebenmal auf die Version tippen blendet ihn ein und aus.
  Läuft ein Testmodus, bleibt er auf Android sichtbar.
- Einstellungen → Entwickler → **Sensoren live**: Rohwerte aller Sensoren mit Rate, Alter, Zählern.
- **Sensor-Labor** (wie phyphox): 10 Sensoren (Android 9) mit Live-Kurven, CSV-Export, Experimente Hangneigung und Höhen-Vergleich.
- **Auswertung prüfen** (seit iOS 4.50 und Android 4.50): Schickt alle Replays (mitgelieferte und eigene Rohdaten) durch Engine, Erkennung und Zuordnung,
  je einmal mit und ohne Barometer, und vergleicht mit den Sollwerten im Kopf der Datei: Abfahrten und Lifte genau, Strecke ± 3 %, Höhenmeter
  des ganzen Tages samt Schieben zum Lift ± 2 % (bis 4.71 nur die Abfahrten, ± 4 %), Höchsttempo ± 1,5 m/s. Eigene Dateien haben keine Sollwerte, dort zählt der Unterschied „nur GPS“. Bericht als Text teilbar. Speichert
  nichts und geht nicht während einer Aufzeichnung.
  - **Härtetest** (seit 4.69, `PoorReception`, Schalter): stört das GPS in vier Stufen (gemeldet 20, 28, 15–45 und 40 m; der Fehler wandert mit
    20 s Zeitkonstante, Höhe 1,5-mal so ungenau, Tempo ± 0,6 bis 1,5 m/s), je dreimal mit anderem, aber wiederholbarem Zufall und ohne Barometer. Zeigt,
    wie oft Abfahrten und Lifte genau stimmten und wie weit Strecke und Höhenmeter im Mittel abwichen. Nur für Tage mit erkannten Pisten.
    „Bergab“ ist hier der ganze Tag samt Schieben, nicht die Summe der Abfahrten wie im Verlauf.
- **Erkennung ausprobieren** (seit 4.61): Zwölf Schwellwerte der Erkennung per Regler an einem gespeicherten Tag oder Replay verändern.
  Sofort zu sehen: Anzahl, Höhenmeter und Anstehen gegen die eingebauten Werte, beide Tagesbänder und jede Fahrt, die dazukommt oder wegfällt
  (dieselbe Fahrt = gleiche Art, Deckung über die Hälfte der längeren). Speichert nichts und ändert nichts an der App; Bericht mit den
  geänderten Werten als Text teilbar.
- **Replay-Diagnose / Testmodus**: `.skireplay` in die echte Pipeline einspeisen, Tempo bis 300× oder sofort.
- Die KI-Technikanalyse (Android seit 5.05, iOS seit 5.06) und das Huawei Band (nur Android) stehen nicht mehr hier, sondern unter Berg → Übersicht ([band-display.md](band-display.md), [ai-technique.md](ai-technique.md)).
- Versionsanzeige mit Änderungen unten in den Einstellungen.

## Referenz-Code
- iOS: `Features/Debug/`, `Features/SensorLab/`, `Infrastructure/Replay/` (`ReplayCheck`), `Core/Sensors/SensorSnapshot.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `app/.../features/debug/SensorDebugScreen.kt`, `FusionCompareScreen.kt`, `ReplayDiagnosticsScreen.kt`, `app/.../features/sensorlab/SensorLabScreen.kt`, `app/.../infrastructure/LabSensorReader.kt`,
  `core/.../core/sensors/` (`LabSensor`, `SensorSeries`, `RawSensorStats`), Testmodus in `app/.../features/settings/SettingsScreen.kt`, `core/.../core/replay/`

## Plattform-Unterschiede
Android: „Sensoren live“ (mit „Höhe für die Auswertung“), „Fusion A/B“ und der Testmodus (Gehen, Replay als
Datenquelle, Rohdaten mitschreiben) sind portiert. Variante A heißt auf Android „Rotationsvektor“
(`TYPE_GAME_ROTATION_VECTOR`) statt Apple-Lage; die CSV-Namen `A_Apple`/`B_Gyro` bleiben gleich. Im Sensor-Labor
fehlt auf Android die absolute Höhe (gibt es dort nicht), der Höhen-Vergleich zeigt GPS und Barometer. Vorzeichen und CSV sind wie auf iOS
(flach liegend z = −9,81). Aktivitäts-Werte gibt es auf Android nicht. Rohdaten liegen im App-Speicher unter `Replays/`.
