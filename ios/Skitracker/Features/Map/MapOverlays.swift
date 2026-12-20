import SwiftUI

/// Zusätzliche Ebenen über der Karte: geplante Route (Navigation) und Freunde (Crew).
struct MapOverlays: Equatable {
    var route: [GeoPoint] = []
    var friends: [FriendPin] = []

    static let none = MapOverlays()
}

/// Ein Freund auf der Karte: Kreis in seiner Farbe mit Anfangsbuchstabe, darunter Name und was er macht.
struct FriendPin: Equatable, Identifiable {
    var id: String
    var initial: String
    var name: String
    var point: GeoPoint
    /// „#7A5CFF“
    var color: String
    var detail: String
}

extension Color {
    /// Farbe aus „#RRGGBB“.
    init(hexString: String) {
        let hex = UInt32(hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x7B4DFF
        self.init(hex: hex)
    }
}

extension AppEnvironment {
    /// Freunde mit bekannter Position (derzeit nur der Beispielfreund, der live mitfährt).
    var friendPins: [FriendPin] {
        guard crew.showDemoFriend, let p = crew.demoPosition else { return [] }
        let kmh = Int((p.speed * 3.6).rounded())
        return [FriendPin(id: "demo", initial: "A", name: "Alex", point: p.point, color: "#7A5CFF",
                          detail: p.onLift ? String(localized: "im Lift · \(p.title)") : String(localized: "\(kmh) km/h · \(p.title)"))]
    }
}
