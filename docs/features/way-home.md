# Letzter Heimweg

**Stand:** iOS ✅ seit 4.0 · Android ✅ seit 0.8 (Build 27), Anzeige auf Heute ✅

## Was es tut
Sagt am Berg, bis wann man spätestens losfahren muss, um mit den letzten Liften noch nach Hause zu kommen.

## Verhalten
- Berg → Übersicht und in der großen Live-Tafel auf Heute: „Spätestens 15:20 los nach Ischgl“, darunter „Sonst schließt C1
  Höllbodenbahn“. Knopf startet die Navigation ins Tal. Geht es ohne Lift, steht das da.
- Zuhause ist Ischgl oder Samnaun (Einstellungen → Am Berg, Standard Ischgl).
- Rechnet rückwärts durch das Navigationsnetz: Von jeder Stelle die späteste Zeit, mit der das Tal noch erreichbar ist.
  Einsteigen geht nur bis Betriebsschluss; Gondeln und Pendelbahnen zählen auch bergab.
- Reserve (`WayHome.Tuning`): 10 min je Lift, Fahrzeiten × 1,3, Pisten nur bis 17:00. Das Können aus der Navi gilt auch hier.
- Betriebszeiten vom heutigen Stand (`resort-status.md`), sonst die üblichen aus dem Paket. Welche es sind, steht dabei.
- Mitteilung „Zeit für den Heimweg“ 30 min vorher, nur während einer Aufzeichnung, einmal am Tag, abschaltbar. Seit iOS 4.45 und Android 4.45 auch
  noch bis 20 min nach der spätesten Zeit („Fahr jetzt gleich los“): Wer kurz vor Schluss auf die andere Bergseite fährt, bekam sonst nichts.
- Nur im Skigebiet und höchstens 300 m vom Pistennetz; sonst steht nichts da. Auch nichts, wenn man schon im Ort ist
  (500 m um eine Talstation).
- Auf der Liftfahrt gilt der Stand von der Talstation weiter, neu gerechnet wird erst oben.
- „Geht heute nicht mehr“ steht nur da, wenn es im Netz wirklich keinen Weg gibt. Reicht nur das gewählte Können nicht,
  heißt es „nur über schwarze Pisten oder Skirouten“.
- Der Knopf führt zur schnellsten Talstation im Ort, nie nur zu einer Mittelstation.
- Es bleibt eine Schätzung: Kurzfristige Sperren durch Wind kennt sie erst mit dem nächsten Stand.

## Referenz-Code
- iOS: `Core/Routing/WayHome.swift`, `Services/WayHomeService.swift`, `WayHomeRow` in
  `Features/Mountain/MountainStatusViews.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/routing/WayHome.kt`, `core/.../core/status/StatusServices.kt` (`WayHomeService`), `WayHomeRow` in `app/.../features/mountain/StatusViews.kt`

## Plattform-Unterschiede
Keine geplant.

## Tests
iOS `StatusTests`, Android `StatusTest` mit dem Ischgl-Paket, auch: kein Fehlalarm mitten im Lift, Ziel ist das Tal.
