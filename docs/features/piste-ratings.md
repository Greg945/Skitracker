# Pisten bewerten

**Stand:** iOS ✅ seit 4.82 (Build 122) · Android ⏳ (alte Versionen ignorieren die Bewertungen, Freunde mit Android sehen und schicken noch keine)

## Was es tut
Pisten Sterne geben, dazu Eigenschaften und einen Kommentar, und sehen, was die eigene Crew sagt. Daraus entstehen eine
Bestenliste, Tipps für neue Pisten und der Zustand von heute.

## Verhalten
- **Pistenblatt → „Bewertungen“:** Sterne (1 bis 5) direkt antippen, gilt sofort. „Bearbeiten“ öffnet Eigenschaften (Traumblick, Gut zum
  Carven, Schön breit, Abwechslungsreich, Gemütlich, Oft voll, Eng, Zieht sich, Oft buckelig), Kommentar (eine Zeile, höchstens
  100 Zeichen) und Löschen. Darüber der Schnitt, sobald auch jemand anderes bewertet hat, darunter jeder Freund mit Sternen, Eigenschaften,
  Kommentar und Datum. Der Schnitt steht auch im Kopf des Blatts. Lifte lassen sich nicht bewerten.
- **„Zustand heute“** im Pistenblatt: Top präpariert, Pulver, Eisig, Sulzig, Buckel, Steine oder Sehr voll melden. Eine Meldung je Person und Piste, zählt
  nur am selben Kalendertag (und nicht, wenn die Uhr des Absenders über eine Stunde vorgeht).
- **Nach dem Skitag** (Rückblick) und im Tagesdetail: die gefahrenen Pisten mit Nummer ohne eigene Bewertung, meistgefahrene
  zuerst, erst 4, dann alle. Eine bewertete Zeile bleibt stehen, bis man die Ansicht neu öffnet. Nicht beim Test Gehen.
- **Berg → Pisten & Lifte → „Bewertungen“:**
  - *Beste:* alle bewerteten Pisten nach Schnitt; bei gleichem Schnitt zählen mehr Stimmen.
  - *Tipps für dich:* Schnitt der Freunde mindestens 4 Sterne, selbst weder gefahren noch bewertet.
  - *Von dir:* die eigenen.
- **Profil eines Freunds:** „Lieblingspisten“, höchstens 5 mit mindestens 4 Sternen.
- **Beispielfreund Alex** (Gregs Wunsch vom 25.12.2026) hat 12 erfundene Bewertungen, überall als „Beispiel“ gekennzeichnet. Sie zählen im Schnitt
  mit, solange er mitfährt (von selbst aus, sobald man in einer echten Crew ist). Einen Zustand meldet er nie.
- **Teilen:** in einer Crew automatisch, Schalter **„Meine Bewertungen zeigen“** (Profil → Crew, Standard an). Ausschalten löscht sie auch
  auf dem Server. Verschlüsselt wie das Profil (`../formats.md`). „Unsichtbar“ betrifft nur die Position.
- **Abgleich:** eigene Änderungen 1,5 s nach dem letzten Tipp; ohne Netz mit dem nächsten Crew-Abgleich. Die der anderen beim Öffnen einer Ansicht
  mit Bewertungen (höchstens jede Minute) und wenn der normale Abgleich bei sichtbaren Freunden einen neuen Stand meldet. Dabei geht nie
  eine Position mit. Der letzte Stand ist offline da.
- Crew verlassen oder gewechselt: Die Bewertungen der anderen verschwinden, die eigenen bleiben.
- Ohne Crew funktioniert alles nur mit den eigenen Sternen, ohne Netz.
- **Backup:** Die eigenen sind dabei; beim Einspielen gilt je Piste die neuere.

## Referenz-Code
- iOS: `Core/Crew/PisteRating.swift` (`PisteRating`, `PisteReport`, `RatingBook`, `CrewRatings`), `Services/RatingStore.swift`,
  `CrewLiveService.syncRatings`, `Core/Crew/DemoFriend.swift` (Alex), `Features/Ratings/`
- Server: `server/src/crew.ts` (`ratings`)
- Android: –

## Plattform-Unterschiede
Keine geplant.

## Tests
`PisteRatingTests` (Format, Zustand, Schnitt, Tipps, Speicher, Backup), `LiveCrewTests` (Ankommen, Abschalten, nur bei Änderung, ohne Netz, Größe),
`RoutingAndCrewTests` (Alex bewertet nur echte Pisten), `server/test/crew.test.ts` („ratings“), UI-Test `testRatings`.
