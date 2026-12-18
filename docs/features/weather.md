# Wetter

**Stand:** iOS ✅ seit 1.0 · Android ⏳

## Was es tut
Zeigt das Wetter an tiefster Talstation und höchster Bergstation.

## Verhalten
- Open-Meteo (ohne Schlüssel, CC BY 4.0), 3 Tage, stündlich neu, Cache-Datei; ohne Netz letzter Stand.
- Karte auf Berg (Landschaft) bzw. Heute.
- Nie während der Aufzeichnung abrufen, wenn das den Akku belastet; kein WeatherKit.

## Referenz-Code
- iOS: `Core/Weather/Weather.swift`, `Infrastructure/Weather/`, `Features/Weather/WeatherCard.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/weather/`, `app/.../infrastructure/WeatherService.kt`, `app/.../features/weather/WeatherViews.kt`
