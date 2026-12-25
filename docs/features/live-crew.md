# Live-Crew: Freunde live auf der Karte

**Stand:** iOS ✅ seit 3.5, Treffpunkt und Sturz-Hinweis seit 4.0 (Android seit 1.0), Profile mit Werten seit 4.3 (Android seit 4.3) · Android ✅ seit 0.5 (am 23.12.2026 gleichzeitig gebaut, Gregs Wunsch)

## Was es tut
Freunde per QR-Code oder Link einladen und sich gegenseitig live auf Karte und Pistenplan sehen. Ohne Konto, ohne
E-Mail, zwischen iPhone und Android. Dahinter steht ein kleiner eigener Server (`server/`, Cloudflare).

## Verhalten
- **Crew:** Alle in einer Crew sehen einander (höchstens 12). Man ist in höchstens einer. Wer sie gründet (die erste
  Einladung genügt), darf andere entfernen.
- **Profil → Crew**, ganz oben: ohne Crew „Freunde einladen“ und „Einladung einfügen“ (Zwischenablage). Mit Crew die
  Liste mit Stand je Freund, Knopf zur Karte, Schalter **„Meine Position teilen“** (seit iOS 4.83 mit den anderen Schaltern in der Tafel „Was die Crew sieht“), Crew verlassen.
- **Einladen:** QR-Code und „Link schicken“. Gilt 24 Stunden und für eine Person. Tritt jemand bei, solange die Ansicht
  offen ist, kommt „X ist dabei!“ und gleich der nächste Code.
- **Name:** Solange er noch „Ich“ ist, fragen Einladen und Beitreten zuerst nach einem Namen.
- **Beitreten:** Der Link öffnet eine kleine Webseite mit dem Knopf „In Skitracker öffnen“ (`skitracker://join#…`). Die App
  fragt nach (Name, was geteilt wird), erst „Beitreten“ teilt etwas. Wer schon in einer anderen Crew ist, wechselt; die
  alte wird erst nach erfolgreichem Beitritt verlassen. Geht die Antwort verloren, klappt derselbe Code nochmal.
- **Gesendet wird nur**, während ein Skitag läuft (auch im Hintergrund) oder eine Ansicht mit Freunden offen ist (Heute,
  Pistenplan, Crew) und die App sichtbar ist. Dann auch daheim; wer das nicht will, schaltet „Meine Position teilen“ aus.
  Positionen aus einem Replay werden nie gesendet.
- **Takt** (`CrewSyncPolicy`): 15 s, wenn ich oder jemand anderes gerade zuschaut, sonst 60 s, 4 s mit offener
  Einladung. Ohne Netz verdoppelt sich die Pause je Fehlversuch bis 5 min (mit offener Karte bis 1 min); ab dem zweiten
  steht „Kein Netz, letzter Stand“.
- **Position:** höchstens 200 m ungenau und 120 s alt. In der Pause (Akku-Plan drosselt das GPS) gilt der letzte Ort bis
  zu 2 h weiter.
- **Anzeige:** bis 100 s alt „47 km/h“, „im Lift“ oder „macht Pause“, danach „vor 6 min“ bzw. „vor 3 h“, ab 24 h „kein
  Standort“. „Ist gerade am Berg“ nur bei Positionen unter 15 min im Skigebiet.
- **Treffpunkt** (seit iOS 4.0): „Treffpunkt ausmachen“ an einer Hütte (seit iOS 4.1), einer
  Talstation oder am eigenen Standort, auf Wunsch mit Uhrzeit.
  Alle sehen ihn auf Karte und in der Crew und können sich hinführen lassen. Der zuletzt gesetzte gilt, jeder darf ihn
  aufheben, nach 10 h verfällt er.
- **Zum Freund:** Knopf an jedem Freund mit frischer Position startet die Navigation dorthin.
- **Profil eines Freunds** (seit iOS 4.3): Freund antippen, siehe `crew.md`. Winter- und Tageswerte reisen verschlüsselt im
  Profil mit, sobald sich etwas ändert, im selben Takt wie die Position. Schalter **„Meine Werte zeigen“** (Standard an),
  unabhängig von der Position. Ein Replay oder der Testmodus Gehen zählt nie.
- **Pisten-Bewertungen** (seit iOS 4.82): siehe `piste-ratings.md`, eigener Schalter „Meine Bewertungen zeigen“.
- **Unbeantworteter Sturz-Hinweis** (seit iOS 4.0): siehe `fall-detection.md`. Wer unsichtbar ist, schickt auch das nicht.
- **Unsichtbar** löscht die Position auch auf dem Server. Man sieht die anderen weiter.
- **Entfernt oder Crew weg:** Die App vergisst die Crew und sagt es. Unklare Antworten (z. B. Anmeldeseite eines
  Hotel-WLANs) beenden die Mitgliedschaft nie.

## Datenschutz
- Name, Farbe, Werte (seit iOS 4.3), Pisten-Bewertungen (seit iOS 4.82) und Position werden auf dem Handy verschlüsselt (AES-256-GCM). Der Schlüssel steht nur im Link hinter `#`,
  und diesen Teil schicken Browser nicht an den Server.
- Der Server kennt nur zufällige Kennungen und die Zeiten, behält je Mitglied **eine** Position und löscht sie nach 24 h.
  Eine Crew ohne Nutzung wird nach einem Jahr gelöscht. Keine Verläufe, keine Protokolle.
- Wird jemand entfernt, bekommt die Person vom Server nichts mehr. Der Schlüssel wechselt dabei nicht.
- Der Link ist bis zur Nutzung wie ein Schlüssel: nur direkt an die Person schicken.
- Die Mitgliedschaft liegt nur auf dem Gerät und ist nicht im Backup. Neues Handy = neu einladen lassen.

## Referenz-Code
- Server: `server/src/` (`index.ts` Wege, `crew.ts` eine Crew = ein Durable Object, `page.ts` Webseite). API: `../formats.md`.
- iOS: `Core/Crew/LiveCrew.swift`, `Services/CrewLiveService.swift`, `Infrastructure/Crew/`,
  `Features/Profile/CrewLiveViews.swift`, Position und Verdrahtung in `App/AppEnvironment.swift`
- Android: `core/.../core/crew/` (`LiveCrew.kt`, `CrewLive.kt`, `HttpCrewTransport.kt`, `QrCode.kt`),
  `app/.../infrastructure/CrewLocation.kt`, `app/.../features/crew/`

## Plattform-Unterschiede
- Treffpunkt und Sturz reisen verschlüsselt in Profil und Position mit. Der Server merkt nichts davon, ein älteres Android
  ignoriert beides.
- QR-Code: iOS mit CoreImage, Android mit eigener Klasse (`QrCode.kt`), weil Android nichts Eingebautes hat.
- Einfügen und Verlassen: iOS im Menü „…“, Android als zwei Knöpfe.
- Treffpunkt wählen: Android in einem Auswahlfenster (bei mir, Talstation, Hütte; Uhrzeit in halben Stunden), iOS als eigene Seite.
  Der Treffpunkt erscheint auf Android als oranger Pin mit ⚑ unter den Freunden.
- Universal Links/App Links gibt es nicht (kostenlose Apple-ID), deshalb der Umweg über die Webseite.

## Tests
- `LiveCrewTests` / `LiveCrewTest`: gemeinsamer Datensatz, Link, Takt, Alter, ganzer Ablauf mit Server im Speicher.
- Android zusätzlich gegen den echten Server: `cd server && npm run dev`, dann
  `./gradlew :core:test --tests '*LiveCrewTest*' -PcrewServer=http://localhost:8787`.
- `server/test/crew.test.ts` (Vitest), iOS-Oberfläche `CrewLiveUITests` mit `-crewSample` (Beispiel-Server in der App).
