# Pisten bewerten

**Stand:** iOS ✅ seit 4.82 (Build 122), Frage gleich nach der Abfahrt seit 4.83 · Android ✅ seit 4.82 (Build 122), Frage nach der Abfahrt seit 4.83

## Was es tut
Pisten Sterne geben, dazu Eigenschaften und einen Kommentar, und sehen, was die eigene Crew sagt. Daraus entstehen eine
Bestenliste, Tipps für neue Pisten und der Zustand von heute.

## Verhalten
- **Pistenblatt → „Bewertungen“:** Sterne (1 bis 5) direkt antippen, gilt sofort. „Bearbeiten“ öffnet Eigenschaften (Traumblick, Gut zum
  Carven, Schön breit, Abwechslungsreich, Gemütlich, Oft voll, Eng, Zieht sich, Oft buckelig), Kommentar (eine Zeile, höchstens
  100 Zeichen) und Löschen. Darunter jeder Freund mit Sternen, Eigenschaften, Kommentar und Datum. Der Schnitt steht im Kopf des Blatts. Lifte lassen sich nicht bewerten.
- **„Zustand heute“** im Pistenblatt: Top präpariert, Pulver, Eisig, Sulzig, Buckel, Steine oder Sehr voll melden. Eine Meldung je Person und Piste, zählt
  nur am selben Kalendertag (und nicht, wenn die Uhr des Absenders über eine Stunde vorgeht).
- **Gleich nach jeder Abfahrt** (seit 4.83, Gregs Wunsch vom 25.12.2026): Gefragt wird, sobald die Abfahrt sicher zu Ende ist: beim Anstehen, im Lift oder
  nach 3 min Pause; kürzere Halte auf der Piste zählen nicht. Nur Abfahrten ab 30 Höhenmetern und nur Pisten mit Nummer ohne eigene Sterne, auf denen man
  mindestens 300 m oder 30 % der Abfahrt gefahren ist, höchstens zwei (die längste zuerst). Jede Abfahrt fragt nur einmal. Drei Orte, überall reicht ein Tipp:
  - *Heute:* eine Zeile Sterne unter der letzten Abfahrt auf der Tafel; bei zwei Pisten kommt die zweite, sobald die erste bewertet ist. Immer an.
  - *Sperrbildschirm und Dynamic Island:* Sterne unter dem Tempo (`lock-screen.md`).
  - *Mitteilung* „Wie war Piste 11?“, nur wenn die App nicht sichtbar ist. Gedrückt halten zeigt die Sterne, Antippen öffnet die App.
  Die Frage verschwindet nach 30 min, nach weiteren 30 Höhenmetern bergab oder mit dem Ende des Skitags. Sperrbildschirm und Mitteilung schaltet
  „Nach Sternen fragen“ ab (Einstellungen → Nach der Abfahrt, Standard an). Replays schicken keine Mitteilung.
- **Nach dem Skitag** (Rückblick) und im Tagesdetail: die gefahrenen Pisten mit Nummer ohne eigene Bewertung, meistgefahrene
  zuerst, erst 4, dann alle. Eine bewertete Zeile bleibt stehen, bis man die Ansicht neu öffnet. Nicht beim Test Gehen.
- **Berg → Pisten & Lifte → „Alle Pisten“:** Gefahrene Pisten mit eigener Bewertung zeigen ihre Sterne statt des Hakens (seit 4.84).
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
  `CrewLiveService.syncRatings`,
  `Core/Crew/RatingPrompt.swift` (Regeln der Frage), `Services/RatingPromptService.swift`, `Shared/RatePisteIntent.swift`, `Core/Crew/DemoFriend.swift` (Alex), `Features/Ratings/`
- Server: `server/src/crew.ts` (`ratings`)
- Android: `core/crew/PisteRating.kt`, `core/crew/RatingPrompt.kt`, `core/crew/CrewLive.kt` (Abgleich), `features/ratings/`, `services/Notifications.kt` (`rate`)

## Plattform-Unterschiede
Sterne am Sperrbildschirm sind auf iOS Teil der Live-Aktivität; auf Android kommt
eine eigene Mitteilung „Wie war Piste 11?“ mit fünf antippbaren Sternen, auch am Sperrbildschirm, weil Android an der dauerhaften Mitteilung höchstens drei Knöpfe
erlaubt. Bei zwei Pisten fragt dieselbe Mitteilung danach leise nach der zweiten. Zeigt das Handy am Sperrbildschirm keine Inhalte, muss man es entsperren.
Offen am iPhone: wie viele der fünf Knöpfe iOS in der Mitteilung zeigt und ob die Sterne ohne Entsperren wirken.

## Tests
`RatingPromptTests` (wann und welche Pisten gefragt werden, nur einmal, Ablauf), `PisteRatingTests` (Format, Zustand, Schnitt, Tipps, Speicher, Backup), `LiveCrewTests` (Ankommen, Abschalten, nur bei Änderung, ohne Netz, Größe),
`RoutingAndCrewTests` (Alex bewertet nur echte Pisten), `server/test/crew.test.ts` („ratings“), UI-Test `testRatings`. Android: `RatingPromptTest`, `PisteRatingTest`, `LiveCrewTest`.
