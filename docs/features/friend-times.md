# Zeitvergleich mit Freunden auf derselben Piste

**Stand:** iOS ✅ seit 5.08 · Android ✅ seit 5.08

## Was es tut
Zeigt auf jeder Piste, ob du oder dein Freund schneller war, um wie viele Sekunden und wo die Zeit geblieben ist.

## Verhalten
- **Pistenblatt → „Deine Fahrten“** (ohne eigene Fahrt heißt die Seite „Zeiten“): Abschnitt „Zeit gegen Freunde“, der schnellste Freund zuerst, mit beiden
  Zeiten, „du bist 4 s schneller“ und „Du verlierst unten 4 s und gewinnst oben 2 s.“. Hat kein Freund dort eine Zeit, fehlt der Abschnitt.
- **Profil eines Freunds → „Zeitvergleich“** (zugeklappt): alle Pisten, auf denen es von beiden eine Zeit gibt.
- Es zählt von jedem die **beste** Fahrt (kleinste Zeit je Abschnitt). Stehzeiten zählen mit.
- **Messstellen:** zehn je Piste, bei 5, 15 … 95 % der Linie aus dem Skigebiets-Paket, auf allen Handys gleich. Eine Fahrt zählt ab sieben Messstellen am Stück
  (rund 60 % der Piste), nur auf Pisten ab 400 m.
- **Verglichen wird das gemeinsame Stück**, mindestens 300 m. Deshalb kann die Zeit dort kürzer sein als die ganze Fahrt.
- „Oben“, „in der Mitte“, „unten“ = je ein Drittel davon, genannt erst ab 1,5 s Unterschied (`RunDuel.minChange`). Unter 0,5 s: „gleich schnell“.
- Die eigenen Zeiten rechnet die App aus den gespeicherten Skitagen, nach jedem Skitag und beim Öffnen der beiden Seiten, nur neue und geänderte Tage.
  Replays und der Testmodus Gehen zählen nicht.
- **Teilen:** Die Zeiten gehen verschlüsselt zusammen mit den Bewertungen an die Freunde (Format in [`../formats.md`](../formats.md)), nur wenn „Meine Werte zeigen“ an
  ist. Ausschalten löscht sie beim nächsten Abgleich auch bei den Freunden. Ohne Netz bleibt der letzte Stand sichtbar.
- Freunde brauchen selbst mindestens 5.08. Der Beispielfreund Alex hat Zeiten auf seinen bewerteten Pisten.
- Genauigkeit: GPS misst jede Sekunde einen Punkt, ein bis zwei Sekunden Unterschied sagen also wenig.

## Referenz-Code
- iOS: `Core/Crew/PisteTime.swift`, `Services/PisteTimeStore.swift`, `Features/Ratings/FriendTimesViews.swift`
- Android: `core/.../core/crew/PisteTime.kt`, `core/.../core/store/PisteTimeStore.kt`, `app/.../features/ratings/FriendTimes.kt`

## Plattform-Unterschiede
Keine.

## Tests
`PisteTimeTests` / Android `PisteTimeTest` (Messstellen, gemeinsames Stück, wo verloren, Größe, kaputte Einträge, Beispielfreund).
