# Crew-Server (Freunde)

Kleiner Server für die Freunde (`../docs/features/live-crew.md`). Er läuft kostenlos auf Cloudflare Workers. Jede Freundschaft
(und jede ältere Crew) ist ein eigenes Durable Object mit SQLite. Er sieht nur verschlüsselte Daten; Schnittstelle und Verschlüsselung stehen in
`../docs/formats.md`, Abschnitt „Freunde“.

| Datei | Inhalt |
|---|---|
| `src/index.ts` | Wege, Anmeldung, Begrenzung der Anfragen |
| `src/crew.ts` | Eine Freundschaft oder alte Crew: Mitglieder, Einladungen, letzte Position, Pisten-Bewertungen, Profilbilder, Clips, Aufräumen |
| `src/page.ts` | Webseite hinter dem Einladungslink |
| `test/crew.test.ts` | Tests |

## Befehle

Node.js 22+ nötig (auf Gregs Mac: `export PATH="$HOME/.local/node/bin:$PATH"`).

```bash
npm install
npm test          # Tests, laufen lokal ohne Cloudflare-Konto
npm run check     # Typen prüfen
npm run dev       # Server auf http://localhost:8787
npm run deploy    # von Hand veröffentlichen (vorher einmal: npx wrangler login)
npx wrangler tail # Fehler live ansehen
```

Online seit 23.12.2026: <https://skitracker-crew.skitracker-crew-server.workers.dev> (Gregs Cloudflare-Konto, Gratis-Tarif,
Daten in der EU). Eine neue Adresse braucht nach dem ersten Veröffentlichen etwa 5–10 Minuten für ihr Zertifikat.

Die Adresse gehört in `CrewServer.url` (`../ios/Skitracker/Core/Crew/LiveCrew.swift`) und
`CrewServer.URL` (`../android/core/src/main/kotlin/com/greg/skitracker/core/crew/LiveCrew.kt`). Sie danach nicht mehr
ändern, sonst finden ältere App-Versionen den Server nicht.

## Veröffentlichen

Geht von selbst (Gregs Wunsch vom 29.12.2026): Jeder Push auf `main` mit Änderungen in `server/` startet
[Crew-Server](https://github.com/Greg945/Skitracker/actions/workflows/server.yml) auf GitHub, von Hand über „Run workflow“.
Der Lauf testet, prüft, dass es im Konto den Worker `skitracker-crew` unter der bekannten Adresse schon gibt, veröffentlicht und
sieht nach, ob der Server antwortet. Schlägt etwas davon vor dem Veröffentlichen fehl, bleibt der alte Server unverändert online.

Dafür liegen bei GitHub zwei Secrets: `CLOUDFLARE_API_TOKEN` (Vorlage „Edit Cloudflare Workers“) und `CLOUDFLARE_ACCOUNT_ID`.

## Regeln

- Keine Anfrage-Protokolle, keine Analyse, keine fremden Inhalte auf der Webseite.
- Keine Geheimnisse ins Repo. Der Server braucht keine, der Zugang zum Veröffentlichen liegt nur in den GitHub-Secrets.
- Alte App-Versionen müssen weiter funktionieren: Felder nur ergänzen, nie umbenennen.
- Clips (KI-Technikanalyse) warten verschlüsselt höchstens 7 Tage, je Freundschaft höchstens 300 MiB. Gratis sind 5 GB für alle zusammen.
- Gratis-Limit: 100.000 Anfragen am Tag. Jeder Abgleich braucht eine Anfrage je Freundschaft: 4 Leute, alle miteinander befreundet, 7 Stunden,
  alle 15 s sind höchstens 20.160.
