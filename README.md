# Skitracker

Ski-Tracking-App für iPhone und Android: zeichnet Skitage auf, erkennt jede Abfahrt und Liftfahrt, ordnet sie den
Pisten und Liften zu und zeigt alles auf einer Offline-Karte (Silvretta Arena Ischgl–Samnaun).

| Ordner | Inhalt |
|---|---|
| [`ios/`](ios/) | iOS-App (Swift, SwiftUI) – in Xcode `ios/Skitracker.xcodeproj` öffnen |
| [`android/`](android/) | Android-App (Kotlin, Jetpack Compose) – in Android Studio den Ordner `android/` öffnen |
| [`docs/features/`](docs/features/) | Was jede Funktion tut, für beide Plattformen, mit Stand je Plattform |
| [`docs/formats.md`](docs/formats.md) | Gemeinsame Dateiformate (Backup, Replay, Trackpunkte, Skigebiets-Pakete) |
| [`SYNC.md`](SYNC.md) | Bis zu welchem Stand die eine App die Änderungen der anderen übernommen hat |
| [`scripts/sync-status.sh`](scripts/sync-status.sh) | Zeigt, was seit dem letzten Sync fehlt |
| [`scripts/compare_tracks.py`](scripts/compare_tracks.py) | Vergleicht Höhe und Tempo mehrerer Aufnahmen (Skitracker, Sensor Logger) mit bekannten Stationshöhen |

Beide Apps werden getrennt weiterentwickelt und von Zeit zu Zeit abgeglichen. Wie das geht, steht in
[`CLAUDE.md`](CLAUDE.md).
