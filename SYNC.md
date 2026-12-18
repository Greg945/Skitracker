# Sync-Stand iOS ⇄ Android

Hier steht, bis zu welchem Commit die eine App die Änderungen der anderen übernommen hat.
Ablauf: siehe [`CLAUDE.md`](CLAUDE.md) → „Sync“. Was fehlt, zeigt `scripts/sync-status.sh android` bzw. `… ios`.

**Sync-Punkt** = der letzte Commit der Quellplattform, der vollständig erledigt ist (übernommen oder bewusst
ausgelassen). Alles danach unter `ios/` bzw. `android/` ist noch offen.

## Aktuelle Sync-Punkte

| Richtung | Sync-Punkt | Stand Quelle | Stand Ziel | Bemerkung |
|---|---|---|---|---|
| iOS → Android | `none` | iOS 2.0 (Build 9) | Android 0.1 (Build 1) | Noch nichts portiert. Erster Sync = komplette Portierung anhand `docs/features/`, Reihenfolge siehe unten. |
| Android → iOS | `facb3f9` | – | – | Startpunkt: Android-Grundgerüst, nichts zu übernehmen. |

<!-- Maschinenlesbar für scripts/sync-status.sh. Beim Sync hier den vollen Commit eintragen. -->
<!-- sync-point ios->android: none -->
<!-- sync-point android->ios: facb3f9467824d96f0f3f60b00cd5ebaf8fa3533 -->

## Offen (bei einem Teil-Sync bekannt, aber noch nicht übernommen)

_Nichts._

## Bewusst nicht übernommen

| Funktion / Commit | Von → Nach | Grund |
|---|---|---|
| Signatur-Ablauf (`docs/features/signature-expiry.md`) | iOS → Android | Gibt es auf Android nicht, APKs laufen unbegrenzt. |

## Erster Sync iOS → Android: vorgeschlagene Reihenfolge

Jeder Schritt ist für sich nutzbar und ein eigener Commit. Nach jedem Schritt den Stand in
`docs/features/README.md` setzen. Der Sync-Punkt springt erst am Ende auf den iOS-Stand, mit dem begonnen wurde
(den Commit zu Beginn notieren: `git log -1 --format=%H -- ios/`).

1. `:core`: Domain, Geo, Sensor-Ereignisse, Replay-Parser, TrackPoint-Codec (Tests mit den iOS-Replays).
2. `:core`: TrackingEngine, SegmentDetector, DayAnalyzer, MapMatcher (Golden-Tests: gleiche Zahlen wie iOS).
3. App: Speicher (Room), Backup (iPhone-Backup muss lesbar sein), Tracking als Vordergrunddienst, Heute-Tab.
4. App: Karte (MapLibre, gleiche PMTiles), Saison und Tagesdetail, Pisten/Lift-Detail.
5. Rest: Analyse, Technik, Akku/Automatik, Wetter, Sturz-Hinweis, Teilen, Tag abspielen, Kurzbefehle, Entwickler-Werkzeuge.

## Verlauf

| Datum | Richtung | Bis Commit | Versionen danach | Inhalt |
|---|---|---|---|---|
| 18.12.2026 | – | `facb3f9` | iOS 2.0 (9), Android 0.1 (1) | Repo aufgeteilt in `ios/` und `android/`, Sync-System eingerichtet. |
