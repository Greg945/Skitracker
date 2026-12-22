# Pisten-Videos

**Stand:** iOS ✅ seit 3.2 (Build 25) · Android ✅ seit 0.5 (Build 22)

## Was es tut
Zeigt im Pisten-Detail ein Video von einer Fahrt auf genau dieser Piste. Die Videos sind fest hinterlegt, der Nutzer
muss nichts hinzufügen.

## Verhalten
- Karte „Video der Piste“ direkt unter dem Kopf im [Pisten-Detail](element-detail.md), mit Pistennummer, Kanalname
  und, wenn bekannt, Länge des Ausschnitts. Pisten ohne Video und Lifte zeigen keine Karte.
- Erst beim Antippen wird etwas aus dem Netz geladen. Das Video spielt im offiziellen YouTube-Player in der Karte,
  beginnt am Anfang der Piste (`start`) und hält an ihrem Ende (`end`) an. Ohne `end` läuft es bis zum Schluss.
  Am Ende bleibt das letzte Bild stehen; erneutes Abspielen beginnt wieder bei `start`, nicht am Videoanfang.
- „Nochmal“ springt zum Anfang der Piste, „In YouTube öffnen“ öffnet das Video außerhalb der App.
- Zeigt das Video nur einen Teil der Piste, steht „Teilstück“ an der Karte.
- Ohne Netz: „Video braucht Internet“. Gelöscht oder gesperrt: „Video lässt sich hier nicht abspielen“. Beides mit
  „Erneut versuchen“.
- Verlässt die Karte den Bildschirm, wird der Player abgebaut und zeigt danach wieder das Startbild.
- Es wird nichts heruntergeladen oder gespeichert (YouTube-Regeln, Urheberrecht). YouTube kann Werbung zeigen.

## Auswahl der Videos
- Die Pistennummer muss im Titel oder in den Zeitmarken des Videos stehen. Bei Videos mit mehreren Pisten kommen
  `start` und `end` aus den Zeitmarken. Lieber kein Video als ein falsches.
- Daten: `ischgl.videos.json` (Format in [`../formats.md`](../formats.md)). Ab und zu
  `python3 ios/Tools/check_videos.py` laufen lassen: meldet gelöschte und gesperrte Videos.
- YouTube sperrt automatische Abrufe der Videoseiten schnell (Fehler 429). Zum Prüfen nur die oEmbed-Schnittstelle nehmen.
- Stand 22.12.2026: 61 von 77 nummerierten Pisten, alle Videos am iPhone an mehreren Stellen angesehen.
  „Teilstück“: 1a, 15, 20, 33, 37. Ohne Video: 3a, 5a, 12a, 26, 26a, 31, 40a, 41, 61, 68a, 68b, 69a, 70a, 80b, 80c, 81
  (nichts gefunden, Einbetten gesperrt, oder die Grenze zur Nachbarpiste war nicht sicher zu erkennen).

## Referenz-Code
- iOS: `Core/Domain/PisteVideo.swift`, `Infrastructure/Video/YouTubeClipPlayer.swift`,
  `Features/Map/PisteVideoCard.swift`, `ResortLoader.videos(_:)`
- Android: `core/.../core/domain/PisteVideo.kt` (mit der Player-Seite `playerHtml`), `AppAssets.videos(id)`,
  `app/.../features/element/PisteVideoCard.kt` (WebView)

## Plattform-Unterschiede
YouTube verlangt von Apps einen Referrer aus der App-ID, sonst kommt Fehler 153. iOS setzt ihn über die `baseURL` der
Player-Seite (`https://<bundle-id>`), Android lädt die Seite mit `loadDataWithBaseURL("https://com.greg.skitracker")`.
Die Meldungen des Players kommen auf Android über `addJavascriptInterface` (`Clip.post`), auf iOS über einen
`WKScriptMessageHandler`. Ob YouTube den Referrer auf Android annimmt, ist erst am Gerät geprüft, wenn es läuft.

## Tests
`PisteVideoTests` / Android `PisteVideoTest` (Datei lesbar, jede Nummer gibt es, Ausschnitte gültig), UI-Test
`testPisteVideoPlays` (nur iOS, braucht Netz).
