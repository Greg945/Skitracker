# Ferienwohnung und Busplan

**Stand:** iOS ✅ seit 5.11 · Android ✅ seit 5.11 (Gregs Wunsch vom 2.1.2027, auf beiden gleichzeitig)

## Was es tut
Die Ferienwohnung steht als Marker auf der Karte, und Berg → „Bus“ zeigt alle Busse zwischen dem Skigebiet und ihr, ganz ohne Netz.

## Verhalten
- **Eintragen:** Profil → Ich → „Ferienwohnung“. Entweder die Adresse mit Ort eintippen oder „Ich bin gerade dort“ antippen, dann zählt der Standort.
  Die Zeile zeigt nur die Adresse, „Über den Standort gesetzt“ oder „Nicht eingetragen“.
- Die Adresse wird einmal beim Speichern über den Adressdienst des Handys gesucht (iOS Apple, Android der Dienst des Herstellers, meist Google). Das braucht Netz.
  Liegt das Ergebnis mehr als 60 km vom Skigebiet weg, wird es abgelehnt (gleichnamiger Ort).
- **Nur auf diesem Gerät:** Adresse und Ort stehen nicht im Backup und gehen nie an Freunde. Sie gehören auch nie in den Code oder in die Texte einer
  Version, denn das Repo ist öffentlich.
- **Marker** „W“ mit dem Namen „Ferienwohnung“ auf der Karte von „Heute“, nicht auf dem Pistenplan (der reicht nicht ins Tal).
- **Berg → „Bus“** gibt es nur, wenn das Skigebiets-Paket `<id>.bus.json` hat. Mit vier Unter-Tabs fallen die Symbole weg und die Abstände werden kleiner, damit alle auf
  den Bildschirm passen.
  - Richtung „Nach Hause“ oder „Zum Skigebiet“, darunter Von und Nach. Beide Haltestellen lassen sich antippen und aus dem ganzen Plan wählen.
  - Daheim zählt die nächste Haltestelle zur Wohnung (höchstens 2 km Luftlinie), am Berg „Ischgl Silvrettabahn“. Eine selbst gewählte bleibt gemerkt; eine neue Adresse
    setzt die daheim zurück.
  - Karte „Nächster Bus“ mit Minuten, Abfahrt, Ankunft und Linie. Rechnet immer mit der Uhrzeit in Österreich.
  - Heute, Morgen oder übermorgen. Die Liste zeigt alle Fahrten, heute ab jetzt; „Frühere zeigen“ holt den Rest. Antippen zeigt alle Halte dazwischen.
  - Nur direkte Fahrten, kein Umsteigen. Zwei Busse derselben Linie zur selben Minute sind eine Zeile.
  - Ohne Ferienwohnung steht dort „Ferienwohnung eintragen“.
  - „Offizieller Fahrplan“ öffnet die Seite von Ischgl (braucht Netz).
- **Daten:** Skibus 12 (Ischgl–Galtür) und Linie 260 (Landeck–Galtür), 26.11.2026 bis 2.5.2027, aus den beiden offiziellen PDFs. Samstage, Schultage und Ferien in Tirol sind
  eingerechnet. Der Nachtbus am Mittwoch lässt nach dem ersten Halt nur aussteigen. „Kappl Mittelschule“ (nur Schüler) fehlt mit Absicht.
  Verspätungen und kurzfristige Änderungen kennt die App nicht. Nach dem letzten Tag sagt sie, dass der Plan abgelaufen ist.

## Neuer Winter
Neue PDFs von ischgl.com in `ios/Tools/resorts/ischgl.bus-raw.json` übertragen, Ferien und Feiertage in `ios/Tools/make_bus.py` anpassen, Skript laufen lassen. Im Text
„Winter 2026/27“ (`BusPage`) die Jahre ändern.

## Referenz-Code
- iOS: `Core/Domain/BusPlan.swift`, `Services/HomeStore.swift`, `Features/Profile/HomeViews.swift`, `Features/Mountain/BusPage.swift`
- Android: `core/.../core/domain/BusPlan.kt`, `HomeSettings` in `app/.../infrastructure/SettingsStore.kt`, `app/.../features/profile/HomeViews.kt`, `app/.../features/mountain/BusPage.kt`

## Plattform-Unterschiede
Nur der Adressdienst. Hat ein Android-Gerät keinen, geht „Ich bin gerade dort“.

## Tests
`BusPlanTests` (iOS) und `BusPlanTest` (Android): Stichproben gegen die PDFs, Verkehrstage, Nachtbus, nächste Haltestelle, außerhalb des Winters.
