# Crew (Freunde) und Beispielfreund

**Stand:** iOS ✅ seit 3.0 (ohne Server) · Android ✅ seit 0.4 (Build 11, ohne Server)

## Was es tut
Freunde vergleichen wie bei Nieve: Kopf an Kopf, Rangliste je Skigebiet, „Alex hat dich überholt“. Vorerst ohne
Server (Gregs Entscheidung vom 20.12.2026); ein Beispielfreund „Alex“ fährt live in Ischgl und ist auf Karte und
Pistenplan zu sehen.

## Verhalten
- Profil → **Ich**: Name (antippen zum Ändern, Standard „Ich“), Farbe des Avatars (6 Farben), Saisonwerte, Bestwerte,
  **„Meine Crew-Karte teilen“** erzeugt eine `.skicrew`-Datei (Teilen-Menü, z. B. AirDrop).
- Profil → **Crew**: Banner „X hat dich überholt“, wenn ein Freund im selben Skigebiet mehr Prozent der Pisten hat
  (mit „Aufholen“ → Berg → Pisten). Kopf an Kopf mit Punktestand (Pisten %, Höhenmeter, Höchsttempo, Abfahrten, dazu
  längster Sprung und Kurvenlage, wenn einer der beiden sie hat); je Wert ein Balken zur Seite des Führenden.
  Rangliste nach Pisten / Höhenmeter / Tempo / Fahrten. Freundesliste, „Entfernen“, Import einer Karte über die
  Dateiauswahl. Schalter „Beispielfreund Alex fährt mit“ (Standard an).
- Beispielfreund: Runde über echte Pisten und Lifte (Talstationen B3 → B4 → A3 → B5 → B2 → B3, Können „bis rot“),
  geplant mit dem Navigationsnetz, endlos wiederholt (~72 min). Position hängt nur von der Uhrzeit ab, alle 3 s neu,
  nur solange eine Karte ihn zeigt. Seine Karte liegt knapp vor dir (mind. 35 % der Pisten bzw. 3 mehr als du).
- Karte (Heute) und Pistenplan zeigen Freunde als Kreis in ihrer Farbe mit Anfangsbuchstabe, darunter Name und
  „im Lift · …“ bzw. „47 km/h · Piste 12“.
- Daten lokal in `Application Support/crew.json`. Live-Positionen echter Freunde gibt es erst mit einem Server.

## Referenz-Code
- iOS: `Core/Crew/Crew.swift` (`CrewCard`, `HeadToHead`, `CrewRanking`), `Core/Crew/DemoFriend.swift`,
  `Services/CrewStore.swift`, `Features/Profile/ProfileView.swift`, `Features/Map/MapOverlays.swift`,
  Freunde auf dem Pistenplan in `Features/Map/PistePlanView.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/crew/` (`Crew.kt`, `CrewStore.kt`, `DemoFriend.kt`), `app/.../features/profile/ProfileScreen.kt`, `app/.../features/crew/FriendPins.kt`

## Plattform-Unterschiede
- Android teilt die Karte über das Teilen-Menü (`.skicrew` als Datei) und importiert über die Dateiauswahl.

Sonst keine. Format der Karte in `../formats.md` (Crew-Karte), damit Karten zwischen iPhone und Android tauschbar sind.

## Tests
`RoutingAndCrewTests` (Karte hin und zurück, fehlende Felder, Kopf an Kopf, Beispielfreund fährt echte Pisten und Lifte).
