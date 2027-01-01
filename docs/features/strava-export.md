# Skitag zu Strava

**Stand:** iOS ✅ seit 4.95 · Android ✅ seit 5.06, noch nicht am Gerät

## Was es tut
Macht aus einem Skitag eine Aktivitätsdatei und öffnet Stravas Seite zum Hochladen. Die App lädt selbst nichts hoch und kennt kein Strava-Konto.

## Verhalten
- Skitag → „Teilen“ → „Zu Strava“ (auch über „Teilen“ nach dem Beenden). Nicht für den Testmodus Gehen.
- Auswahl **Ski / Snowboard**, wird gemerkt (Standard Ski). Danach zeigt Strava die richtige Sportart ohne Nachfragen.
- Die Datei entsteht beim Öffnen der Seite ohne Netz und liegt in „Dateien → Skitracker → Strava“ (Android: „Downloads → Skitracker → Strava“) als `Skitag_JJJJ-MM-TT_HHMM.fit` (Beginn des Tages).
  Noch einmal öffnen überschreibt sie. Sie bleibt liegen, bis man sie löscht (rund 60 KB je 3000 Punkte).
- „Strava öffnen“ öffnet `https://www.strava.com/upload/select` im Browser. Dort meldet man sich an und wählt die Datei. Erst dabei braucht es Netz.
- „Datei teilen“ gibt die Datei weiter, z. B. an den Computer oder an eine andere App.
- Ohne mindestens zwei Trackpunkte oder ohne Speicherplatz steht dort, dass die Datei nicht entstanden ist.
- **Inhalt:** ein Punkt je Sekunde mit Ort, Höhe, Tempo und fortlaufender Strecke, dazu Strecke, Höhenmeter und Höchsttempo des Tages wie in der App.
  Der ganze Tag ist eine Aktivität, Lifte und Pausen inklusive. Strava kann Höhenmeter und Zeiten trotzdem selbst neu rechnen.

## Warum so
- **Kein direktes Hochladen** (Gregs Entscheidung vom 28.12.2026, es soll nichts kosten): Stravas Schnittstelle verlangt seit Juni 2026 ein bezahltes Strava-Abo des Entwicklers, erlaubt ohne Prüfung höchstens
  10 Nutzer und braucht einen geheimen Schlüssel, der nicht in dieses öffentliche Repo darf (er müsste auf den Server).
- **Nicht möglich:** Über Apple Health übernimmt Strava nur Aktivitäten aus Apples Trainings-App, IFTTT und Zapier nehmen keine Datei an.
- **FIT statt GPX:** Strava liest die Sportart aus `session.sport` (13 = Alpinski, 14 = Snowboard). Für GPX nennt Strava keine Werte, TCX kennt kein Ski.
  Der GPX-Export unter Skitag → Daten (`recording-log.md`) bleibt für andere Programme.

## Referenz-Code
- iOS: `Core/Analysis/FITActivity.swift` (Datei), `Features/Share/StravaExportView.swift` (Seite)
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/analysis/FitActivity.kt` (Datei), `app/.../infrastructure/StravaFiles.kt` (Ablage),
  `app/.../features/share/StravaExportScreen.kt` (Seite)

## Plattform-Unterschiede
Android legt die Datei im Download-Ordner ab, weil der Browser sie dort findet. Sie übersteht dort auch ein Löschen der App; danach gehört sie nicht mehr
der App, und für denselben Tag entsteht eine zweite Datei mit „(1)“. Die Seite nennt immer den richtigen Namen.

## Tests
`FITActivityTests` und `FitActivityTest` (Kopf, Prüfsummen, Sportart, Werte, mehrere Punkte je Sekunde, zu wenige Punkte). Eine Datei aus `ischgl_real_day` hat Garmins
offizieller Leser (`garmin-fit-sdk`) ohne Fehler gelesen. Offen: Hochladen mit einem echten Strava-Konto.
