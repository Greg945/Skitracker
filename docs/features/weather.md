# Wetter

**Stand:** iOS ✅ seit 1.0, Stundenwerte seit 4.0 · Android: siehe `README.md`, Stundenwerte ✅ seit 0.9 (Build 28)

## Was es tut
Zeigt das Wetter an tiefster Talstation und höchster Bergstation.

## Verhalten
- Open-Meteo (ohne Schlüssel, CC BY 4.0), 3 Tage, stündlich neu, Cache-Datei; ohne Netz letzter Stand. Auch die sonnigen Pisten nutzen es (`sun.md`).
- Heute: eine Zeile (Temperatur am Berg, Wind, Zustand). Berg → Übersicht: ganze Karte, je Tag mit Neuschnee (ab 0,5 cm) oder sonst Sonnenstunden (Android seit 5.06).
- **Stunden am Berg** (seit 4.0): die Skistunden 8–17 Uhr eines Tages, abends und nachts die von morgen, mit Temperatur
  und Böen. Dazu geringste Sicht, Nullgradgrenze und Neuschnee.
- **Hinweis** nur, wenn es etwas zu sagen gibt, in dieser Reihenfolge: Böen ab 60 km/h („Lifte können stehen“), Sicht
  unter 500 m, ab 3 cm Neuschnee.
- Während der Aufzeichnung nur abrufen, wenn Karte oder Wetter gerade sichtbar ist, höchstens stündlich; kein WeatherKit.

## Referenz-Code
- iOS: `Core/Weather/Weather.swift`, `Infrastructure/Weather/`, `Features/Weather/WeatherCard.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/weather/`, `app/.../infrastructure/WeatherService.kt`, `app/.../features/weather/WeatherViews.kt`
