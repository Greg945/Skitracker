import Foundation

/// Einheitliche Formatierung für die ganze App (metrisch, deutsch).
enum Format {
    /// m/s → „54,3 km/h“
    static func speed(_ metersPerSecond: Double?) -> String {
        guard let v = metersPerSecond else { return "–" }
        return (v * 3.6).formatted(.number.precision(.fractionLength(1))) + " km/h"
    }

    /// Meter → „850 m“ bzw. „12,4 km“
    static func distance(_ meters: Double) -> String {
        meters < 1000
            ? meters.formatted(.number.precision(.fractionLength(0))) + " m"
            : (meters / 1000).formatted(.number.precision(.fractionLength(1))) + " km"
    }

    /// Höhe → „2.310 m“
    static func altitude(_ meters: Double?) -> String {
        guard let m = meters else { return "–" }
        return m.formatted(.number.precision(.fractionLength(0))) + " m"
    }

    /// Flugzeit → „Sprung 0,6 s“
    static func jump(_ airtime: Double) -> String {
        String(localized: "Sprung") + " " + airtime.formatted(.number.precision(.fractionLength(1))) + " s"
    }

    /// Sekunden → „1:05:09“ bzw. „5:09“
    static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// Längere Zeiträume → „3 h 40 min“, „3 h“ bzw. „40 min“ (auf Minuten gerundet)
    static func hoursMinutes(_ seconds: TimeInterval) -> String {
        let total = Int((seconds / 60).rounded())
        let h = total / 60, m = total % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }
}
