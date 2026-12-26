import SwiftUI

/// Zusätzliche Ebenen der Karte: geplante Route (Navigation), Freunde (Crew), Sonne auf den Pisten und die angetippte Piste.
struct MapOverlays: Equatable {
    var route: [GeoPoint] = []
    var friends: [FriendPin] = []
    /// Pistenstücke in der Sonne; nil = Ebene aus.
    var sun: SunSnapshot?
    /// Diese Linien sind auf der Karte blass: heute geschlossen oder gerade nicht gefragt.
    var faded: [[GeoPoint]] = []
    /// Hütten und WCs.
    var places: [ResortPlace] = []
    /// Angetippte Piste, Lift, Hütte oder WC.
    var highlight: MapHighlight?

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

extension ResortPlace.Kind {
    /// Farbe des Schildchens auf der Karte und des Schalters dazu.
    var color: Color {
        switch self {
        case .hut: Theme.pine
        case .toilet: Theme.cobaltDeep
        case .rescue: Theme.danger
        }
    }
}

extension Color {
    /// Farbe aus „#RRGGBB“.
    init(hexString: String) {
        let hex = UInt32(hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x7B4DFF
        self.init(hex: hex)
    }
}

extension AppEnvironment {
    /// Hütten und WCs, soweit im Kartenmenü eingeschaltet.
    var placesOnMap: [ResortPlace] {
        places.filter { $0.kind == .hut && mapSettings.showsHuts || $0.kind == .toilet && mapSettings.showsToilets }
    }

    /// Alle Freunde mit bekannter Position (deine Live-Crew und der Beispielfreund) und der Treffpunkt.
    var friendPins: [FriendPin] { livePins(crewLive.friends) + demoPins + meetingPins }

    private var meetingPins: [FriendPin] {
        guard let m = crewLive.meetingPoint, let p = m.point else { return [] }
        return [FriendPin(id: "meet", initial: "T", name: String(localized: "Treffpunkt"), point: p, color: "#14284F",
                          detail: m.time.map { String(localized: "\(SunText.time($0)) Uhr · \(m.title)") } ?? m.title)]
    }

    /// Linien der heute geschlossenen Anlagen, nur bei frischem Stand.
    func closedLines(_ resort: Resort) -> [[GeoPoint]] {
        guard let closed = status.fresh?.closedGroups, !closed.isEmpty else { return [] }
        return resort.pistes.filter { !$0.isArea && closed.contains($0.groupKey) }.map(\.line)
            + resort.lifts.filter { closed.contains($0.groupKey) }.map(\.line)
    }

    /// Freunde, die gerade wirklich im Skigebiet sind (nicht daheim, nicht von heute früh).
    var friendsOnMountain: [FriendPin] {
        let now = crewLive.clock
        return livePins(crewLive.friends.filter { f in
            guard let p = f.position, let age = f.age(at: now) else { return false }
            return age < 15 * 60 && defaultResort?.manifest.contains(p.point) == true
        }) + demoPins
    }

    private func livePins(_ friends: [CrewMember]) -> [FriendPin] {
        let now = crewLive.clock
        return friends.compactMap { f in
            guard let p = f.shownPosition(at: now) else { return nil }
            return FriendPin(id: f.id, initial: f.initial, name: f.name, point: p.point, color: f.color, detail: f.statusText(at: now))
        }
    }

    private var demoPins: [FriendPin] {
        guard crew.showDemoFriend, let p = crew.demoPosition else { return [] }
        let kmh = Int((p.speed * 3.6).rounded())
        return [FriendPin(id: "demo", initial: "A", name: "Alex", point: p.point, color: "#7A5CFF",
                          detail: p.onLift ? String(localized: "im Lift · \(p.title)") : String(localized: "\(kmh) km/h · \(p.title)"))]
    }
}

extension CrewMember {
    /// Was der Freund gerade macht, bei alten Positionen nur, wie alt sie sind.
    func statusText(at now: Date) -> String {
        guard let p = shownPosition(at: now), let age = age(at: now) else { return String(localized: "kein Standort") }
        guard isLive(at: now) else { return Self.ageText(age) }
        return switch p.activity {
        case .lift: String(localized: "im Lift")
        case .run: String(localized: "\(Int((p.speed * 3.6).rounded())) km/h")
        case .idle: String(localized: "macht Pause")
        }
    }

    static func ageText(_ age: TimeInterval) -> String {
        let minutes = max(1, Int(age / 60))
        return minutes < 60 ? String(localized: "vor \(minutes) min") : String(localized: "vor \(minutes / 60) h")
    }
}
