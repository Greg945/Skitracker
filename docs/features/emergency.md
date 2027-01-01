# Notfall

**Stand:** iOS ✅ seit 4.9 · Android ✅ seit 4.9 (Build 46)

## Was es tut
Zeigt sofort, was man am Telefon durchgeben muss: wo man ist, in Worten und Koordinaten, und wen man anruft.

## Verhalten
- Öffnen: rotes Kreuz auf „Heute“ (auch ohne Aufnahme; im Vollbild erst nach dem Schließen, seit 4.94) oder Siri/Kurzbefehl „Notfall“. Im [Sturz-Hinweis](fall-detection.md)
  stehen dieselben Angaben für den Ort des Sturzes.
- **Ort in Worten**, ohne Netz berechnet: „Auf Piste 12“ bis 40 m von der Mittellinie, bis 300 m „80 m neben Piste 12“ (nur Pisten mit
  Nummer oder Namen). Dazu Abstand und Richtung zur nächsten Liftstation bis 3 km.
- Koordinaten dezimal und in Grad/Minuten/Sekunden, Höhe, Genauigkeit und Alter der Position. Verschicken oder kopieren als fertiger Text.
- **Höhe** über dem Meer, wie in der Aufnahme. Bis Android 5.06 stand ohne laufende Aufnahme die Höhe über dem Ellipsoid da, rund 47 m zu hoch
  (Gerätetest am Redmi, 1.1.2027). iOS war nicht betroffen.
- **Nummern** aus dem Skigebiets-Paket (`emergency`): Pistenrettung Ischgl +43 5444 606 600, Samnaun +41 81 861 86 51. Die des
  Teilgebiets, in dem man steht, kommt zuerst; danach 112, 140 (Bergrettung AT), 1414 (Rega CH).
  Quellen: ischgl.gv.at/Notrufnummern und Liftinfos Samnaun 2025/26 (gelesen am 24.12.2026). Vor jedem Winter prüfen.
- Position aus der Aufnahme oder vom Kompass, die frischere zählt. Nie aus einem Replay.
- **Alter** als Dauer („vor 40 s“, „vor 5 min“, „vor 14 h 14 min“), nie wie eine Uhrzeit. Ist der Standort älter als 10 min, steht oben
  eine rote Warnung, dass er nicht zeigt, wo man jetzt ist, und der verschickte Text trägt das Alter hinter der Uhrzeit
  (seit Android 4.28, Gregs Test am Redmi; iOS seit 4.90). Im Sturz-Hinweis fehlt die Warnung, dort ist der Ort des Sturzes gemeint.
- Ohne Standort: Hinweis, die Pistennummer vom Schild durchzugeben, Nummern bleiben. Die App ruft nie selbst an.

## Referenz-Code
- iOS: `Core/Safety/EmergencyLocator.swift`, `Features/Safety/EmergencyView.swift`, `App/Intents/SkiDayIntents.swift`

## Plattform-Unterschiede
Siri nur auf iOS. Android hat stattdessen den Kurzbefehl „Notfall“ (lange auf das App-Symbol drücken).
Der Knopf „Anrufen“ öffnet auf Android die Telefon-App mit der Nummer, gewählt wird dort.

## Tests
`EmergencyLocatorTests` (Android `EmergencyLocatorTest`): Beschreibung, Reihenfolge der Nummern, Koordinaten. Offen am Gerät: Anrufen, Siri-Phrase.
