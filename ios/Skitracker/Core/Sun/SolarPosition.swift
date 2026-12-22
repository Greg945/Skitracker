import Foundation

/// Sonnenstand an einem Ort (Näherung des Astronomical Almanac, Fehler unter 0,05° zwischen 1950 und 2050).
nonisolated struct SolarPosition: Hashable, Sendable {
    /// Grad, 0 = Nord, 90 = Ost.
    var azimuth: Double
    /// Grad über dem ebenen Horizont, mit Lichtbrechung.
    var elevation: Double

    init(azimuth: Double, elevation: Double) {
        self.azimuth = azimuth
        self.elevation = elevation
    }

    init(date: Date, at p: GeoPoint) {
        // Tage seit J2000.0 (1.1.2000, 12 Uhr UTC)
        let n = (date.timeIntervalSince1970 - 946_728_000) / 86_400
        let meanLongitude = 280.460 + 0.9856474 * n
        let anomaly = (357.528 + 0.9856003 * n).radians
        let ecliptic = (meanLongitude + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)).radians
        let obliquity = (23.439 - 0.0000004 * n).radians
        let rightAscension = atan2(cos(obliquity) * sin(ecliptic), cos(ecliptic))
        let declination = asin(sin(obliquity) * sin(ecliptic))
        let siderealDegrees = (18.697374558 + 24.06570982441908 * n) * 15 + p.longitude
        let hourAngle = siderealDegrees.truncatingRemainder(dividingBy: 360).radians - rightAscension
        let lat = p.latitude.radians
        let sinElevation = sin(lat) * sin(declination) + cos(lat) * cos(declination) * cos(hourAngle)
        let trueElevation = asin(max(-1, min(1, sinElevation))).degrees
        let az = atan2(-sin(hourAngle), tan(declination) * cos(lat) - sin(lat) * cos(hourAngle)).degrees
        azimuth = (az + 360).truncatingRemainder(dividingBy: 360)
        // Lichtbrechung nach Sæmundsson, nur nahe am Horizont von Bedeutung
        let refraction = trueElevation > -1
            ? 1.02 / tan((trueElevation + 10.3 / (trueElevation + 5.11)).radians) / 60 : 0
        elevation = trueElevation + refraction
    }

    /// Von Sonnenaufgang bis -untergang (ebener Horizont, auf 5 min genau) am Kalendertag von `date`;
    /// nil, wenn die Sonne an dem Tag nicht aufgeht.
    static func daylight(on date: Date, at p: GeoPoint, calendar: Calendar) -> DateInterval? {
        guard let day = calendar.dateInterval(of: .day, for: date) else { return nil }
        let step: TimeInterval = 300
        let up = stride(from: 0, to: day.duration, by: step).map { day.start.addingTimeInterval($0) }
            .filter { SolarPosition(date: $0, at: p).elevation > 0 }
        guard let first = up.first, let last = up.last, last > first else { return nil }
        return DateInterval(start: first, end: last)
    }
}
