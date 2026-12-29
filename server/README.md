# Crew-Server

Kleiner Server für die Live-Crew (`../docs/features/live-crew.md`). Er läuft kostenlos auf Cloudflare Workers. Jede Crew
ist ein eigenes Durable Object mit SQLite. Er sieht nur verschlüsselte Daten; Schnittstelle und Verschlüsselung stehen in
`../docs/formats.md`, Abschnitt „Live-Crew“.

| Datei | Inhalt |
|---|---|
| `src/index.ts` | Wege, Anmeldung, Begrenzung der Anfragen |
| `src/crew.ts` | Eine Crew: Mitglieder, Einladungen, letzte Position, Pisten-Bewertungen, Clips, Aufräumen |
| `src/page.ts` | Webseite hinter dem Einladungslink |
| `test/crew.test.ts` | Tests |

## Befehle

Node.js 22+ nötig (auf Gregs Mac: `export PATH="$HOME/.local/node/bin:$PATH"`).

```bash
npm install
npm test          # Tests, laufen lokal ohne Cloudflare-Konto
npm run check     # Typen prüfen
npm run dev       # Server auf http://localhost:8787
npm run deploy    # veröffentlichen (vorher einmal: npx wrangler login)
npx wrangler tail # Fehler live ansehen
```

Online seit 23.12.2026: <https://skitracker-crew.skitracker-crew-server.workers.dev> (Gregs Cloudflare-Konto, Gratis-Tarif,
Daten in der EU). Eine neue Adresse braucht nach dem ersten Veröffentlichen etwa 5–10 Minuten für ihr Zertifikat.

Die Adresse gehört in `CrewServer.url` (`../ios/Skitracker/Core/Crew/LiveCrew.swift`) und
`CrewServer.URL` (`../android/core/src/main/kotlin/com/greg/skitracker/core/crew/LiveCrew.kt`). Sie danach nicht mehr
ändern, sonst finden ältere App-Versionen den Server nicht.

## Regeln

- Keine Anfrage-Protokolle, keine Analyse, keine fremden Inhalte auf der Webseite.
- Keine Geheimnisse ins Repo. Der Server braucht keine.
- Alte App-Versionen müssen weiter funktionieren: Felder nur ergänzen, nie umbenennen.
- Clips (KI-Technikanalyse) warten verschlüsselt höchstens 7 Tage, je Crew höchstens 300 MiB. Gratis sind 5 GB für alle Crews zusammen.
- Gratis-Limit: 100.000 Anfragen am Tag. 4 Leute, 7 Stunden, alle 15 s sind höchstens 6.720.
