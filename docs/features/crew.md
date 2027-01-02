# Freunde-Profile, Rangliste und Beispielfreund

**Stand:** iOS ✅ Profile seit 4.3 (Rangliste seit 3.0) · Android ✅ Profile seit 4.3 (Build 38, Rangliste seit 0.4)

## Was es tut
Einen Freund antippen und sein Profil sehen: wo er gerade ist, sein heutiger Tag, sein Winter und der Vergleich mit dir.
Wie man Freunde hinzufügt, steht in [Freunde live auf der Karte](live-crew.md); ein Beispielfreund „Alex“ fährt live in Ischgl.

## Verhalten
- Profil → **Ich**: Name (antippen zum Ändern, Standard „Ich“), Farbe des Avatars (6 Farben), Winterwerte, Bestwerte.
- **Profilbild** (seit iOS 5.01 und Android 4.94 Build 143.15): Unter „Ich“ den Avatar mit dem Kamera-Zeichen antippen und ein Bild aus der Galerie
  wählen (Auswahl des Systems, keine Berechtigung). Die Mitte wird als Quadrat mit höchstens 512 Pixeln gespeichert. Es ersetzt den
  Buchstaben überall, wo du selbst stehst (Profil, Rangliste, Kopf an Kopf). Stift → „Profilbild entfernen“ bringt den Buchstaben zurück.
  Seit iOS 5.02 und Android Build 143.16 sehen es auch die Freunde (verkleinert und verschlüsselt, abschaltbar, siehe `live-crew.md`); vorher blieb es auf dem Handy.
  Es ist nicht im Backup.
- Profil → **Freunde**: Freunde mit Stand. **Antippen öffnet das Profil**, ebenso in der Rangliste.
- **Profil eines Freunds:**
  - Kopf mit Avatar, Name, Status („im Lift“, „vor 6 min“); mit bekannter Position „Zur Karte“ und „Hinführen“.
  - **Heute** (nur wenn er heute gefahren ist): Abfahrten, bergab, Spitze. Während seines Skitags laufend aktuell, Abfahrten in
    der Tasche nach jeder Abfahrt.
  - **Winter:** Skitage, Abfahrten, bergab, Strecke, Spitze, Pisten „31 von 77“ (über alle Winter), dazu längster Sprung und
    Kurvenlage, wenn er sie hat.
  - **Kopf an Kopf** mit Punktestand und je Wert ein Balken zur Seite des Führenden, nur bei gleichem Winter.
  - **Lieblingspisten** (seit iOS 4.82), wenn er welche mit mindestens 4 Sternen bewertet hat (`piste-ratings.md`).
  - **Zeitvergleich** (seit 5.08): auf welchen Pisten wer schneller ist (`friend-times.md`).
  - Ganz unten **„Freund entfernen“** (seit iOS 5.02 und Android Build 143.16).
  - Noch keine Werte (ältere Version oder dort ausgeschaltet): ein kurzer Hinweis, woran es liegt.
- Die Werte kommen von selbst, nichts muss verschickt werden. Jeder kann seine mit „Meine Werte zeigen“ ausschalten.
- Banner „X hat dich überholt“, wenn ein Freund mehr Prozent der Pisten hat (mit „Aufholen“ → Berg → Pisten).
- Rangliste nach Pisten / Bergab / Tempo / Fahrten; nur wer Werte aus dem neuesten Winter hat. Fehlst du deshalb selbst, steht darunter der Grund (seit 4.85).
- **Entfallen seit iOS 4.3** (Gregs Wunsch): Crew-Karten teilen und importieren.
- Schalter „Beispielfreund Alex“, auf iOS seit 5.12 in den Einstellungen unter „Freunde“ (Gregs Wunsch vom 2.1.2027), auf Android unten auf Profil → Freunde (Standard an; seit iOS 4.0 von selbst aus, sobald man echte Freunde hat, außer
  man schaltet ihn bewusst ein).
- Beispielfreund: Runde über echte Pisten und Lifte (Talstationen B3 → B4 → A3 → B5 → B2 → B3, Können „bis rot“),
  geplant mit dem Navigationsnetz, endlos wiederholt (~72 min). Position hängt nur von der Uhrzeit ab, alle 3 s neu,
  nur solange eine Karte ihn zeigt. Seine Werte liegen knapp vor deinen (mind. 35 % der Pisten bzw. 3 mehr als du).
- Karte (Heute) und Pistenplan zeigen Freunde als Kreis in ihrer Farbe mit Anfangsbuchstabe, darunter Name und
  „im Lift · …“ bzw. „47 km/h · Piste 12“.
- Name, Farbe und eigene Werte lokal in `Application Support/crew.json`, das Profilbild daneben als `profile-photo.jpg`,
  die der Freunde unter `friend-photos/`.

## Referenz-Code
- iOS: `Core/Crew/Crew.swift` (`CrewStats`, `CrewRider`, `HeadToHead`, `CrewRanking`), `Core/Crew/DemoFriend.swift`,
  `Services/CrewStore.swift`, `Services/ProfilePhotoStore.swift`, `Features/Profile/FriendProfileView.swift` (auch das Zusammenzählen der eigenen Werte),
  `Features/Profile/ProfileView.swift`, `Features/Map/MapOverlays.swift`, Freunde auf dem Pistenplan in `Features/Map/PistePlanView.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/crew/` (`Crew.kt`, `CrewStore.kt`, `DemoFriend.kt`), `app/.../features/profile/ProfileScreen.kt`, `FriendProfileScreen.kt`, `app/.../infrastructure/ProfilePhoto.kt`, `app/.../features/crew/FriendPins.kt`, eigene Werte in `AppContainer.refreshCrewStats` und `CrewLocation.ownStats`

## Plattform-Unterschiede
Der Schalter für den Beispielfreund steht auf iOS in den Einstellungen, sonst keine im Verhalten. Android zeigt das Freundes-Profil als eigene Seite mit Zurück-Knopf; „Meine Werte zeigen“ und der Schalter für
den Beispielfreund stehen unten auf Profil → Freunde. Format der Werte in `../formats.md` (Abschnitt „Freunde“, `stats`).

## Tests
`RoutingAndCrewTests` (Kopf an Kopf, Rangliste, Werte kompakt und begrenzt, laufender Tag, Beispielfreund fährt echte Pisten und
Lifte), `LiveCrewTests` (Werte kommen an, abschaltbar, längstes Profil passt), `ProfilePhotoTests` (iOS: Zuschnitt, Speichern, Entfernen), UI-Tests `testFriendProfile`, `testNewTabsCrewAndNavigation`.
