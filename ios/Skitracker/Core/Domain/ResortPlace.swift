import Foundation

/// Ort am Berg, zu dem man mit Ski hinfährt: Hütte, WC oder Pistenrettung (`<id>.pois.json`, aus OpenStreetMap).
nonisolated struct ResortPlace: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable { case hut, toilet, rescue }

    var id: String
    var kind: Kind
    var name: String?
    var lat: Double
    var lon: Double

    var point: GeoPoint { GeoPoint(latitude: lat, longitude: lon) }
    var title: String {
        if let name { return name }
        return switch kind {
        case .hut: String(localized: "Hütte")
        case .toilet: String(localized: "WC")
        case .rescue: String(localized: "Pistenrettung")
        }
    }
    var systemImage: String {
        switch kind {
        case .hut: "fork.knife"
        case .toilet: "toilet.fill"
        case .rescue: "cross.case.fill"
        }
    }

    struct File: Codable, Sendable {
        var asOf: String
        var places: [ResortPlace]
    }
}
