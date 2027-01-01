# Band-Test (Huawei Band)

**Stand:** iOS ➖ · Android ✅ seit 4.94 (nur zum Testen, seit 5.05 unter Berg statt „Entwickler“)

## Was es tut
Zeichnet das Handy an der Brust und ein Huawei Band am Schienbein gleichzeitig auf, ohne PC. Danach zeigt die App, wie gut die Banddaten
sind und was sich mit beiden Geräten zusammen messen lässt. Die normale Auswertung der Skitage nutzt nichts davon.

## Verhalten
- Berg → Übersicht → **Huawei Band** → Modus „Sensor“, standardmäßig aus. Der Modus „Anzeige“ steht in [band-display.md](band-display.md).
- Voraussetzung: die App „Gadgetbridge IMU“ (`nodomain.freeyourgadget.gadgetbridge.imu`) auf demselben Handy, mit dem Band verbunden und mit
  „Live-Bewegungsdaten (IMU)“ an. Sie liefert JSON-Zeilen auf Port 8765; Skitracker verbindet sich mit `127.0.0.1` und versucht es alle 2 s neu.
- Im Modus „Sensor“ zeichnet jeder Skitag das Band in `Replays/<Name der Rohdaten>.skiband` mit auf (Format in `../formats.md`). Dabei gilt
  das Profil „Maximal“ ohne Automatik, damit das Handy durchgehend mit 100 Hz misst. Bei einem Replay als Quelle wird kein Band aufgezeichnet.
- Rohdaten mit Band-Datei werden nicht nach 14 Tagen gelöscht.
- **Zeitabgleich:** Pakete tragen nur die Uhr des Bands. Die schnellsten Pakete ergeben den Gang beider Uhren, der feste Rest kommt aus dem
  Vergleich der Stöße (Hüpfen), gesucht zwischen −0,3 und 6 s. Daraus folgt auch die Verzögerung von der Bewegung bis zum Handy.
- **Noten:** Messrate gut ab 45 Hz, mittel ab 25 Hz. Fehlende Zeit gut bis 1 %, mittel bis 5 %. Abgleich gut bis 30 ms Streuung, mittel bis 60 ms.
- **Zusammen:** Zehen und Fersen (ab 8° Neigung gegen den ruhigen Stand), Kantenwechsel, Oberkörper gegen Bein verdreht, wer zuerst dreht,
  Stöße und Rütteln; für die ganze Aufnahme oder eine Abfahrt, dazu Kurven mit 10 s bis 5 min.
- **Sitz am Bein:** Ein Unterschenkel kippt fast nur nach vorne und hinten (mindestens 70 % der Bewegung um eine Achse). Daraus bestimmt die
  App, wo vorne ist, und rechnet ein zur Seite gedrehtes Band heraus.
- **Nullpunkt der Neigung:** Mitte aller ruhigen Stände der ersten drei Minuten, jeder zählt gleich viel. Liegen sie 8° oder mehr
  auseinander, sind Zehen, Fersen und Kantenwechsel als „unsicher“ markiert.
- „Heute“ und „Genauigkeit & Akku“ zeigen „Maximal“, solange der Band-Test an ist; „Maximal für heute“ ist dann fest an.
- **Genauigkeit des Abgleichs:** höchstens ± 50 ms, weil Stöße am Bein früher ankommen als an der Brust.
- Trageort: vorderes Schienbein, Display nach vorne. Zeigt es eher nach hinten, „Zehen und Fersen vertauschen“.
- Teilen als ZIP (Bericht, `.skiband`, `.skimotion`, `.skireplay`). Löschen entfernt nur die Banddaten.

## Grenzen
- Gewicht vorne oder hinten misst keines der beiden Geräte. Die Neigung ist die des Beins, nicht der Winkel der Kante.
- Die Verdrehung vergisst alte Drehung mit 5 s Zeitkonstante, weil Gyroskope weglaufen. Sie gilt nur für schnelle Bewegungen.
- Stimmen Gyroskop und Beschleunigung des Bands nicht überein, meldet die App das; ein umgekehrter Drehsinn wird selbst korrigiert.
- Erster Test mit dem echten Band zu Hause (29.12.2026, 83 s): 100 Hz, kein Paket verloren, 95 % der Pakete unter etwa 0,1 s. Hüpfen, Gehen
  und Oberkörperdrehung (± 100° gegen das Bein) klar zu sehen. Zehen und Fersen auf ebenem Boden nicht sicher, weil sich schon der ruhige
  Stand um bis zu 10° unterschied. Harte Stöße am Bein erreichen die Messgrenze von 8 g je Achse. Auf der Piste noch nicht geprüft.

## Referenz-Code
- Android: `core/.../core/band/` (`BandStream`, `BandLink`, `BandAnalysis` mit `BandTuning`), `app/.../features/band/BandScreen.kt`,
  Start und Ende der Aufnahme in `app/.../app/SkitrackerApp.kt`

## Plattform-Unterschiede
Nur Android: Die Band-App läuft nur dort und liefert ihre Daten auf demselben Handy.

## Tests
`BandStreamTest` (Zeilen lesen, Datei schreiben und lesen) und `BandAnalysisTest` (erfundene Bewegung mit bekannter Verzögerung, Uhrendrift,
Aussetzern, Neigung und Drehsinn).
