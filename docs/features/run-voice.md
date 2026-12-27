# Abfahrt im Lift ansagen

**Stand:** iOS ✅ seit 4.31 (noch nicht am iPhone gehört) · Android ✅ seit 4.31 (noch nicht am Handy gehört)

## Was es tut
Sagt im Lift die Werte der letzten Abfahrt an, damit das iPhone in der Tasche bleiben kann.

## Verhalten
- Schalter „Abfahrt im Lift ansagen“ unter Einstellungen → Am Berg, Standard **aus**.
- Beispiel: „Abfahrt 5: 4,2 Kilometer, 620 Höhenmeter, Spitze 68 Kilometer pro Stunde. Deine schnellste heute.“ Der letzte Satz kommt nur,
  wenn die Spitze mehr als 0,3 m/s über allen Abfahrten davor liegt, bei der ersten nie.
- Zeitpunkt: 20 s, nachdem die Akku-Steuerung den Lift erkannt hat. Bestätigt die Abschnittserkennung den Lift da noch nicht, folgen bis
  zu fünf weitere Versuche im selben Abstand. In den Replays kommt die Ansage 70 bis 82 s nach dem Einsteigen.
- Jede Abfahrt einmal. Nichts beim Umsteigen von Lift zu Lift, bei Talfahrten mit der Bahn, unter 30 Höhenmetern und im Testmodus Gehen.
- Musik wird während der Ansage leiser. Eine Anweisung der Navi hat Vorrang.
- Braucht kein Netz und keine zusätzlichen Sensoren.

## Referenz-Code
- iOS: `Core/Analysis/RunAnnouncement.swift` (Regel und Text), `TrackingService.checkAnnouncement`, `Services/VoiceGuide.swift`

## Plattform-Unterschiede
- iOS: spricht im Hintergrund über den Hintergrundmodus `audio`, den schon die Navi nutzt.
- Android: spricht mit der Sprachausgabe des Systems (TextToSpeech), solange der Vordergrund-Dienst der Aufzeichnung läuft. Musik wird
  dabei leiser und danach wieder normal laut, ebenso bei den Navi-Ansagen (seit 4.93, wie iOS).

## Tests
`RunAnnouncementTests`: Text, schnellste Abfahrt, Umsteigen, Talfahrt, kurze Rutscher.
