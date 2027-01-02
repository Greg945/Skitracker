# Wetter

**Stand:** iOS ✅ seit 1.0, Stundenwerte seit 4.0 · Android: siehe `README.md`, Stundenwerte ✅ seit 0.9 (Build 28) · zehn Tage auf beiden seit 5.08

## Was es tut
Zeigt das Wetter an tiefster Talstation und höchster Bergstation.

## Verhalten
- Open-Meteo (ohne Schlüssel, CC BY 4.0), 10 Tage, stündlich neu, Cache-Datei; ohne Netz letzter Stand. Auch die sonnigen Pisten nutzen es (`sun.md`).
- Heute: eine Zeile (Temperatur am Berg, Wind, Zustand als Symbol). Berg → Übersicht: ganze Karte, je Tag mit Neuschnee (ab 0,5 cm) oder sonst Sonnenstunden (Android seit 5.06).
- **Zehn Tage am Berg** (seit 5.08, vorher drei): eine Reihe zum Wischen mit „Heute“ bzw. Wochentag und Datum. Tage ab dem sechsten sind
  blasser, darunter steht, dass sie nur ein grober Trend sind. Ohne Netz fallen vergangene Tage weg.
- Stundenwerte behält die App trotzdem nur für die ersten 3 Tage (Stunden am Berg, sonnige Pisten, Temperatur am Band).
- **Stunden am Berg** (seit 4.0): die Skistunden 8–17 Uhr eines Tages, abends und nachts die von morgen, mit Temperatur
  und Böen. Dazu geringste Sicht, Nullgradgrenze und Neuschnee.
- **Hinweis** nur, wenn es etwas zu sagen gibt, in dieser Reihenfolge: Böen ab 60 km/h („Lifte können stehen“), Sicht
  unter 500 m, ab 3 cm Neuschnee.
- Während der Aufzeichnung nur abrufen, wenn Karte oder Wetter gerade sichtbar ist, höchstens stündlich; kein WeatherKit.

## Referenz-Code
- iOS: `Core/Weather/Weather.swift`, `Infrastructure/Weather/`, `Features/Weather/WeatherCard.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/weather/`, `app/.../infrastructure/WeatherService.kt`, `app/.../features/weather/WeatherViews.kt`
