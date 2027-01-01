# CLAUDE.md – Skitracker (iOS + Android)

Ein Repo, zwei native Apps (und ein kleiner Server für die Freunde), die **getrennt weiterentwickelt** und **von Zeit zu Zeit abgeglichen** werden.
Eine Funktion entsteht zuerst auf einer Plattform. Wann sie auf die andere kommt, entscheidet Greg („bring
Android auf den iOS-Stand“). Nichts wird automatisch auf beiden Seiten gleichzeitig gebaut.

Sprache: Mit Greg auf Deutsch sprechen. Code, Bezeichner und Commit-Messages auf Englisch.

## Aufbau

| Ordner | Inhalt | Regeln |
|---|---|---|
| `ios/` | iOS-App (Swift, SwiftUI, Xcode-Projekt, Tools, Plan) | **[`ios/CLAUDE.md`](ios/CLAUDE.md) vor jeder iOS-Arbeit lesen** |
| `android/` | Android-App (Kotlin, Compose, Gradle) | **[`android/CLAUDE.md`](android/CLAUDE.md) vor jeder Android-Arbeit lesen** |
| `server/` | Kleiner Crew-Server (TypeScript, Cloudflare Workers) | **[`server/README.md`](server/README.md)** lesen, Schnittstelle in `docs/formats.md` |
| `docs/features/` | Eine Datei pro Funktion: was sie tut, wie sie aussieht, Stand je Plattform | gilt für beide |
| `docs/formats.md` | Gemeinsame Dateiformate (Backup, Replay, Trackpunkte, Skigebiets-Pakete) | gilt für beide |
| `SYNC.md` | Sync-Punkte je Richtung, Verlauf, bewusst Ausgelassenes | nur beim Sync ändern |
| `scripts/sync-status.sh` | Zeigt, was seit dem letzten Sync fehlt | |

Die Plattform-CLAUDE.md enthalten alle Regeln, Befehle und den Projektstand der jeweiligen App. Ihre Pfade sind
relativ zum jeweiligen Ordner (z. B. `Tools/build_ipa.sh` heißt vom Hauptordner aus `ios/Tools/build_ipa.sh`).

## Regeln für jede Änderung

1. **Direkt auf `main` committen und pushen**, keine Nebenbranches (Gregs Projektregel).
2. **Eine Aufgabe = eine Plattform.** Nur die Plattform anfassen, an der Greg gerade arbeiten lässt. Die andere
   wird erst beim Sync nachgezogen, außer Greg sagt ausdrücklich „auf beiden“.
3. **Commit-Präfix** zeigt die Plattform: `[ios] …`, `[android] …`, `[server] …`, `[sync] …`, `[docs] …`, `[repo] …`.
   Ein Commit ändert möglichst nur `ios/` **oder** `android/` (plus `docs/`), damit der Sync sauber trennen kann.
4. **Feature-Beschreibung pflegen:** Wer eine Funktion neu baut oder ihr Verhalten ändert, legt im selben Commit
   `docs/features/<name>.md` an bzw. passt sie an und setzt den Stand in `docs/features/README.md`
   (z. B. iOS ✅, Android ⏳). Beschrieben wird das **Verhalten** (was der Nutzer sieht, Regeln, Schwellwerte,
   Sonderfälle), nicht der Code. Vorlage: `docs/features/_TEMPLATE.md`. Kleine Fehlerbehebungen ohne
   Verhaltensänderung brauchen keine Doku, sind aber trotzdem Sync-Kandidaten.
5. **Formate gemeinsam halten:** Backup, Replay und Trackpunkte müssen auf beiden Plattformen gleich sein
   (`docs/formats.md`). Eine Formatänderung dort eintragen.
6. **Plattform-Eigenheiten** (z. B. Siri nur iOS, Signatur-Ablauf nur bei kostenloser Apple-ID) in der
   Feature-Datei unter „Plattform-Unterschiede“ festhalten, damit beim Sync niemand versucht, sie 1:1 zu kopieren.

7. **Ausnahme von „offline, nur lokal, kein Netz beim Tracking“** (Gregs Wunsch vom 22.12.2026): Die Freunde-Funktion (bis 30.12.2026 „Live-Crew“) schickt
   Name, Position und (auf Gregs Wunsch, beides abschaltbar) Winterwerte, seit 5.08 auch Bestzeiten je Piste, und seit 30.12.2026 das Profilbild verschlüsselt an den eigenen
   Server, auch im Hintergrund während eines Skitags, aber nur, wenn man Freunde hinzugefügt hat und das Teilen an ist. Zweite Ausnahme (Testfeature, Gregs Wunsch vom 29.12.2026): Die KI-Technikanalyse vergleicht
   beim Öffnen ihrer Seite die Uhr und schickt auf Antippen Video und Messwerte an Gemini (`docs/features/ai-technique.md`).
   Gefilmte Clips gehen verschlüsselt über den Crew-Server an den gewählten Freund. Nur mit Freunden sieht die App auch beim Öffnen nach, ob ein Clip wartet
   (Gregs Wunsch vom 29.12.2026).
   Alles andere muss weiter ganz ohne Netz funktionieren.
8. **Eine gemeinsame Versionsnummer für beide Apps** (Gregs Wunsch vom 31.12.2026): Jede Änderung nimmt die höchste Nummer beider Apps + 1.
   Auf beiden Apps gebaut = beide dieselbe Nummer, nur auf einer = die andere überspringt sie. Greg gegenüber immer Version und Build nennen,
   für beide Apps gleich, z. B. „5.04 (Build 153)“. Einzelheiten: `SYNC.md` → „Versionsnummern“.

## Antworten an Greg und selbstständiges Arbeiten (Gregs Wunsch vom 23.12.2026)

**Antworten übersichtlich und strukturiert**, besonders am Ende eines Auftrags:

1. Zuerst in ein bis zwei Sätzen das Ergebnis: Was ist fertig, was nicht?
2. Dann ein eigener, deutlich markierter Abschnitt **„👉 Das musst du machen“** mit nummerierten, kurzen Schritten
   (ein Handgriff pro Schritt, mit genauem Ort oder Knopf). Gibt es nichts zu tun, steht dort ausdrücklich „Nichts“.
3. Wichtiges (Fristen, Datenverlust, Kosten, Fehlgeschlagenes) als **„⚠️ Wichtig“** hervorheben, nicht im Fließtext
   verstecken. Nur wirklich Wichtiges markieren, sonst fällt es nicht mehr auf.
4. Erst danach Einzelheiten, kurz und in einfachen Worten.

**Greg so selten wie möglich etwas machen lassen.** Er vertraut Claude:

- Alles, was Claude selbst erledigen kann (bauen, testen, installieren, Signatur erneuern, committen, pushen, nachsehen),
  selbst erledigen, statt eine Anleitung zu schreiben oder um Erlaubnis zu fragen.
- Bei kleinen Entscheidungen die sinnvollste Lösung nehmen und am Ende kurz nennen.
- Nur fragen oder um etwas bitten, wenn es ohne Greg nicht geht (Passwort, iPhone anschließen oder entsperren,
  Geschmacksfrage) oder wenn etwas Geld kostet, Daten löscht oder sich nicht rückgängig machen lässt.
  Mehrere Bitten in einer Nachricht sammeln.

## Sync: eine Plattform auf den Stand der anderen bringen

Auslöser: Greg sagt z. B. „bring Android auf den iOS-Stand“ (Quelle iOS, Ziel Android) oder umgekehrt.

1. **Stand ermitteln:** `scripts/sync-status.sh android` (bzw. `ios`). Das Skript holt bei einem flachen Klon die
   Historie nach, liest den Sync-Punkt aus `SYNC.md` und listet alle Commits unter `ios/` (bzw. `android/`) seit
   diesem Punkt plus die geänderten Feature-Beschreibungen.
2. **Verstehen:** Für jeden Commit `git show <commit> -- ios/` und die passende Datei in `docs/features/` lesen.
   Die Quellplattform ist die Referenz für Verhalten, Schwellwerte und Algorithmen.
3. **Einordnen**, je Commit bzw. Funktion eins davon:
   - *übernehmen* → in der Zielplattform umsetzen, idiomatisch (Compose statt SwiftUI usw.), nicht Zeile für Zeile;
   - *plattformspezifisch* → nicht übernehmen, in `SYNC.md` unter „Bewusst nicht übernommen“ mit Grund;
   - *unklar oder groß* → Greg fragen, bevor gebaut wird.
4. **Umsetzen** in kleinen Commits, je Funktion einer: `[sync] android: <was> (from ios <kurz-sha>)`.
   Tests der Zielplattform müssen grün sein; Replays aus `ios/Skitracker/Resources/Replays/` müssen auf beiden
   Plattformen dieselben Ergebnisse liefern.
5. **Abschließen** (eigener Commit `[sync] Update SYNC.md (ios -> android up to <kurz-sha>)`):
   - Sync-Punkt in `SYNC.md` auf den **letzten Commit der Quelle setzen, der vollständig erledigt ist**
     (übernommen oder bewusst ausgelassen). Ein Teil-Sync ist erlaubt: dann steht der Punkt vor dem ersten
     offenen Commit, und das Offene steht unter „Offen“.
   - Zeile im Verlauf ergänzen (Datum, Bereich, Versionen beider Apps).
   - Stand in `docs/features/README.md` aktualisieren.
   - Versionsnummer der Zielplattform auf die nächste gemeinsame Nummer erhöhen (Regel 8).
6. Greg kurz sagen, was übernommen, was ausgelassen und was offen ist.

Der Sync-Punkt ist immer ein Commit auf `main`. Weil beide Apps im selben Repo liegen, reicht
`git log <punkt>..HEAD -- ios/`, um genau zu sehen, was seither auf iOS passiert ist.

## Auf welchem Rechner was geht

- **GitHub Actions** baut bei jedem Push auf `main` mit Änderungen an der App (oder von Hand, „Run workflow“): `.github/workflows/android.yml`
  (`:core`-Tests und APK mit Gregs Schlüssel) und `ios.yml` (unsigniertes IPA, Xcode 26.6). Jede neue Build-Nummer
  wird dort auch gleich als Release veröffentlicht (Gregs Wunsch vom 29.12.2026), siehe `docs/features/app-update.md`.
- **Crew-Server**: GitHub Actions (`server.yml`) testet und veröffentlicht ihn bei jeder Änderung in `server/`, siehe `server/README.md`.
- **iOS** testen nur auf Gregs Mac (Xcode, iPhone per Kabel/WLAN), bauen dort oder über GitHub Actions. Details in `ios/CLAUDE.md`.
- **Android**: `:core`-Tests laufen überall mit JDK 17+ (`cd android && ./gradlew :core:test`). Die App selbst
  braucht das Android-SDK (Android Studio). Details in `android/CLAUDE.md`.
- Ein Agent in der Cloud kann Doku, Kotlin-Logik und Sync-Vorbereitung machen und nach dem Push am GitHub-Lauf sehen, ob die
  iOS-App kompiliert. Tests am iPhone brauchen den Mac.
