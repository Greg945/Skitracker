# Freunde live auf der Karte

**Stand:** iOS ✅ als „Live-Crew“ seit 3.5, einzelne Freunde ohne Crew seit 5.02 · Android ✅ als „Live-Crew“ seit 0.5, einzelne Freunde ohne Crew
seit 4.94 Build 143.16 (beide am 30.12.2026 gleichzeitig umgebaut, Gregs Wunsch)

## Was es tut
Freunde per QR-Code oder Link hinzufügen und sich gegenseitig live auf Karte und Pistenplan sehen. Es gibt keine Gruppe, die man gründet, wechselt
oder verlässt: Man hat einfach Freunde. Ohne Konto, ohne E-Mail, zwischen iPhone und Android. Dahinter steht ein kleiner eigener Server
(`server/`, Cloudflare).

In Code, Server-Wegen und Dateinamen heißt es weiter `crew`; sichtbar ist überall „Freunde“.

## Verhalten
- **Freundschaft:** gilt immer für beide Seiten. Jede Freundschaft ist für sich: Meine Freunde sehen einander nicht, außer sie sind selbst befreundet.
  Höchstens 20 Freunde. Auf der Karte ist jeder Freund ein eigener Pin.
- **Profil → Freunde**, ganz oben: „Freunde einladen“ und „Einladung einfügen“ (Zwischenablage). Darunter die Liste mit Stand je Freund und Knopf zur
  Karte, dann die Tafel **„Was Freunde sehen“** mit den Schaltern für Position, Werte, Bewertungen und Profilbild. Die Schalter gelten für alle Freunde.
- **Einladen:** QR-Code und „Link schicken“. Jeder Code gilt 24 Stunden und für eine Person. Nimmt jemand an, solange die Ansicht offen ist, kommt
  „X ist jetzt dein Freund! Hier ist der Code für den Nächsten.“ Ein Code, den man nur angesehen hat, wird beim nächsten Öffnen wieder gezeigt (solange er noch
  über 12 h gilt); nach „Link schicken“ gibt es für die nächste Person einen neuen. Höchstens 8 offene Einladungen.
- **Name:** Solange er noch „Ich“ ist, fragen Einladen und Annehmen zuerst nach einem Namen.
- **Annehmen:** Der Link öffnet eine kleine Webseite mit dem Knopf „In Skitracker öffnen“ (`skitracker://join#…`). Die App fragt nach (Name, was geteilt
  wird), erst danach wird etwas geteilt. Die anderen Freunde bleiben. Geht die Antwort verloren, klappt derselbe Code nochmal.
- **Niemand steht doppelt in der Liste** (Gregs Wunsch vom 30.12.2026): Jedes Handy hat eine zufällige, feste Kennung, die nur Freunde sehen. Seid ihr
  schon befreundet, sagt die App das und legt nichts Zweites an; wer eingeladen hat, bekommt gleich einen neuen Code. Die eigene Einladung lässt sich nicht
  annehmen. Grenze: Wer die App löscht und neu installiert, bekommt eine neue Kennung. Der alte Eintrag bleibt dann ohne Standort stehen, bis man ihn entfernt.
- **Freund entfernen:** im Profil des Freunds, mit Rückfrage. Gilt sofort für beide; auf dem anderen Handy verschwindet man mit dem nächsten Abgleich.
- **Aus der Zeit der Crews:** Wer beim Update in einer Crew ist, hat danach alle daraus als Freunde, ohne etwas zu tun. Entfernt man einen davon, bleiben
  die anderen. Diese Gruppe bleibt auf dem Server bestehen, jeder Neue kommt als eigene Freundschaft dazu.
- **Alte App-Version:** Sie kennt nur eine Crew. Nimmt sie eine neue Einladung an, verlässt sie dafür ihre bisherige Crew. Deshalb erst alle aktualisieren.
- **Gesendet wird nur**, während ein Skitag läuft (auch im Hintergrund) oder eine Ansicht mit Freunden offen ist (Heute,
  Pistenplan, Freunde) und die App sichtbar ist, und nur, wenn man mindestens einen Freund hat. Dann auch daheim; wer das nicht will, schaltet „Meine Position
  teilen“ aus. Positionen aus einem Replay werden nie gesendet.
- **Takt** (`CrewSyncPolicy`): 15 s, wenn ich oder ein Freund gerade zuschaut, sonst 60 s, 4 s mit offener
  Einladung. Alle Freundschaften werden im selben Schwung abgeglichen, damit der Funk nur einmal aufwacht. Ohne Netz verdoppelt sich die Pause je
  Fehlversuch bis 5 min (mit offener Karte bis 1 min); ab dem zweiten steht „Kein Netz, letzter Stand“.
- **Position:** höchstens 200 m ungenau und 120 s alt. In der Pause (Akku-Plan drosselt das GPS) gilt der letzte Ort bis
  zu 2 h weiter.
- **Anzeige:** bis 100 s alt „47 km/h“, „im Lift“ oder „macht Pause“, danach „vor 6 min“ bzw. „vor 3 h“, ab 24 h „kein
  Standort“. „Ist gerade am Berg“ nur bei Positionen unter 15 min im Skigebiet.
  Vor dem Start stehen auf „Heute“ bis zu zwei Freunde am Berg, der Rest als „und N weitere am Berg“ (Android seit 5.06).
- **Treffpunkt** (seit iOS 4.0): „Treffpunkt ausmachen“ an einer Hütte (seit iOS 4.1), einer
  Talstation oder am eigenen Standort, auf Wunsch mit Uhrzeit. Alle meine Freunde sehen ihn und können sich hinführen lassen. Es gilt der neueste von mir
  und meinen Freunden, nach 10 h verfällt er. Den eigenen hebt man für alle auf, den eines Freunds blendet man nur bei sich aus („Bei mir ausblenden“).
- **Zum Freund:** Knopf an jedem Freund mit frischer Position startet die Navigation dorthin.
- **Profil eines Freunds** (seit iOS 4.3): Freund antippen, siehe `crew.md`. Winter- und Tageswerte reisen verschlüsselt im
  Profil mit, sobald sich etwas ändert, im selben Takt wie die Position. Schalter **„Meine Werte zeigen“** (Standard an),
  unabhängig von der Position. Seit 5.08 gehören auch die Bestzeiten je Piste dazu (`friend-times.md`). Ein Replay oder der Testmodus Gehen zählt nie.
- **Profilbild** (seit iOS 5.02 und Android Build 143.16, Gregs Wunsch): geht verkleinert (256 Pixel, höchstens 60 KB) verschlüsselt an die Freunde, nur wenn es sich
  ändert. Schalter „Mein Profilbild“ (Standard an). Ausschalten oder Entfernen löscht es auch auf dem Server und bei den Freunden. Zu sehen in Listen
  und Profilen; die Pins auf der Karte zeigen weiter Farbe und Buchstabe.
- **Pisten-Bewertungen** (seit iOS 4.82): siehe `piste-ratings.md`, eigener Schalter „Meine Bewertungen zeigen“.
- **Unbeantworteter Sturz-Hinweis** (seit iOS 4.0): siehe `fall-detection.md`. Wer unsichtbar ist, schickt auch das nicht.
- **Unsichtbar** löscht die Position auch auf dem Server. Man sieht die anderen weiter.
- Unklare Antworten (z. B. Anmeldeseite eines Hotel-WLANs) beenden eine Freundschaft nie.

## Datenschutz
- Name, Farbe, Werte, Bewertungen, Profilbild und Position werden auf dem Handy verschlüsselt (AES-256-GCM), für jede Freundschaft mit eigenem Schlüssel.
  Der Schlüssel steht nur im Link hinter `#`, und diesen Teil schicken Browser nicht an den Server.
- Der Server kennt nur zufällige Kennungen und die Zeiten, behält je Freundschaft **eine** Position von jedem und löscht sie nach 24 h.
  Eine Freundschaft ohne Nutzung wird nach einem Jahr gelöscht. Keine Verläufe, keine Protokolle.
- Wird jemand entfernt, bekommt die Person vom Server nichts mehr.
- Der Link ist bis zur Nutzung wie ein Schlüssel: nur direkt an die Person schicken.
- Die Freundschaften liegen nur auf dem Gerät und sind nicht im Backup. Neues Handy = neu einladen lassen.

## Referenz-Code
- Server: `server/src/` (`index.ts` Wege, `crew.ts` eine Freundschaft oder alte Crew = ein Durable Object, `page.ts` Webseite). API: `../formats.md`.
- iOS: `Core/Crew/LiveCrew.swift`, `Services/CrewLiveService.swift`, `Infrastructure/Crew/`,
  `Features/Profile/CrewLiveViews.swift`, Position und Verdrahtung in `App/AppEnvironment.swift`
- Android: `core/.../core/crew/` (`LiveCrew.kt`, `CrewLive.kt`, `HttpCrewTransport.kt`, `QrCode.kt`),
  `app/.../infrastructure/CrewLocation.kt`, `app/.../features/crew/`

## Plattform-Unterschiede
- Treffpunkt und Sturz reisen verschlüsselt in Profil und Position mit. Der Server merkt nichts davon, ein älteres Android
  ignoriert beides.
- QR-Code: iOS mit CoreImage, Android mit eigener Klasse (`QrCode.kt`), weil Android nichts Eingebautes hat.
- Treffpunkt wählen: Android in einem Auswahlfenster (bei mir, Talstation, Hütte; Uhrzeit in halben Stunden), iOS als eigene Seite.
  Der Treffpunkt erscheint auf Android als oranger Pin mit ⚑ unter den Freunden.
- Universal Links/App Links gibt es nicht (kostenlose Apple-ID), deshalb der Umweg über die Webseite.

## Tests
- `LiveCrewTests` / `LiveCrewTest`: gemeinsamer Datensatz, Link, Takt, Alter, ganzer Ablauf mit Server im Speicher, kein doppelter Freund, Umzug einer alten Crew, Profilbild.
- Android zusätzlich gegen den echten Server: `cd server && npm run dev`, dann
  `./gradlew :core:test --tests '*LiveCrewTest*' -PcrewServer=http://localhost:8787`.
- `server/test/crew.test.ts` (Vitest), iOS-Oberfläche `CrewLiveUITests` mit `-crewSample` (Beispiel-Server in der App).
