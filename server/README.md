# Crew-Server

Kleiner Server für die Live-Crew (`../docs/features/live-crew.md`). Er läuft kostenlos auf Cloudflare Workers. Jede Crew
ist ein eigenes Durable Object mit SQLite. Er sieht nur verschlüsselte Daten; Schnittstelle und Verschlüsselung stehen in
`../docs/formats.md`, Abschnitt „Live-Crew“.

| Datei | Inhalt |
|---|---|
| `src/index.ts` | Wege, Anmeldung, Begrenzung der Anfragen |
| `src/crew.ts` | Eine Crew: Mitglieder, Einladungen, letzte Position, Aufräumen |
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

Die Adresse nach dem Veröffentlichen gehört in `CrewServer.url` (`../ios/Skitracker/Core/Crew/LiveCrew.swift`) und
`CrewServer.URL` (`../android/core/src/main/kotlin/com/greg/skitracker/core/crew/LiveCrew.kt`). Sie danach nicht mehr
ändern, sonst finden ältere App-Versionen den Server nicht.

## Regeln

- Keine Anfrage-Protokolle, keine Analyse, keine fremden Inhalte auf der Webseite.
- Keine Geheimnisse ins Repo. Der Server braucht keine.
- Alte App-Versionen müssen weiter funktionieren: Felder nur ergänzen, nie umbenennen.
- Gratis-Limit: 100.000 Anfragen am Tag. 4 Leute, 7 Stunden, alle 15 s sind höchstens 6.720.
