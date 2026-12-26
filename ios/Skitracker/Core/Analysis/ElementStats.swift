import Foundation

/// Deine Statistik zu einer einzelnen Piste oder einem Lift über alle Skitage
/// (für das Detailblatt beim Antippen auf der Karte).
nonisolated struct ElementStats: Sendable {
    /// Eine einzelne Fahrt auf diesem Element.
    struct Ride: Hashable, Sendable, Identifiable {
        var dayID: UUID
        var start: Date
        /// Zeit auf diesem Element (Piste: nur die zugeordneten Teile; Lift: ganze Fahrt), s.
        var duration: TimeInterval
        /// Strecke auf diesem Element, m.
        var distance: Double
        /// m/s
        var maxSpeed: Double
        /// Anstehen vor dem Lift, s (nur Lifte).
        var wait: TimeInterval?
        /// Die ganze Abfahrt bzw. Liftfahrt, zu der die Fahrt gehört.
        var segment: Segment
        var id: Date { start }

        /// Durchschnitt auf diesem Element, m/s.
        var averageSpeed: Double { duration > 0 ? distance / duration : 0 }
    }

    let key: String
    let isLift: Bool
    /// Länge der längsten durchgehenden Abfahrt der Piste (`PisteProfile.fullLength`), m. nil bei Liften und ohne Pistendaten.
    let fullLength: Double?
    /// Neueste zuerst.
    let rides: [Ride]

    /// So viel der ganzen Piste muss eine Fahrt für Bestzeit und Durchschnitte abdecken.
    static let fullShare = 0.8

    init(key: String, days: [RecordBook.DayInput], fullLength: Double? = nil) {
        self.key = key
        self.fullLength = fullLength
        isLift = key.hasPrefix("lift:")
        var rides: [Ride] = []
        for day in days {
            for segment in day.segments {
                if let ride = Self.ride(key: key, isLift: isLift, segment: segment, dayID: day.id, in: day.segments) {
                    rides.append(ride)
                }
            }
        }
        self.rides = rides.sorted { $0.start > $1.start }
    }

    private static func ride(key: String, isLift: Bool, segment: Segment, dayID: UUID, in segments: [Segment]) -> Ride? {
        if isLift {
            guard segment.kind == .lift, segment.primaryKey == key else { return nil }
            return Ride(dayID: dayID, start: segment.start, duration: segment.duration, distance: segment.distance,
                        maxSpeed: segment.maxSpeed, wait: DaySummary.waitBefore(segment, in: segments) ?? 0,
                        segment: segment)
        }
        guard segment.kind == .run else { return nil }
        let parts = (segment.matches ?? []).filter { $0.key == key }
        guard !parts.isEmpty else { return nil }
        let distance = parts.map(\.distance).reduce(0, +)
        // Ältere Analysen haben keine Dauer je Teil: dann anteilig nach Strecke schätzen.
        let duration = parts.reduce(0.0) { total, p in
            total + (p.duration ?? (segment.distance > 0 ? segment.duration * p.distance / segment.distance : 0))
        }
        let maxSpeed = parts.compactMap(\.maxSpeed).max() ?? segment.maxSpeed
        return Ride(dayID: dayID, start: segment.start, duration: duration, distance: distance,
                    maxSpeed: maxSpeed, wait: nil, segment: segment)
    }

    var count: Int { rides.count }
    /// An wie vielen verschiedenen Tagen.
    var dayCount: Int { Set(rides.map(\.dayID)).count }
    var lastRide: Ride? { rides.first }
    var firstRide: Ride? { rides.last }
    var topSpeed: Ride? { rides.max { $0.maxSpeed < $1.maxSpeed } }
    var totalDistance: Double { rides.map(\.distance).reduce(0, +) }
    var totalTime: TimeInterval { rides.map(\.duration).reduce(0, +) }

    /// Schnellste Fahrt nach Durchschnitt, nur aus `comparableRides`, damit ein kurzes gestreiftes Stück keinen
    /// Fantasie-Bestwert liefert.
    var fastestAverage: Ride? {
        comparableRides.max { $0.averageSpeed < $1.averageSpeed }
    }

    /// Kürzeste Zeit auf dem Element (gleicher Filter wie `fastestAverage`).
    var fastestTime: Ride? {
        comparableRides.min { $0.duration < $1.duration }
    }

    /// Durchschnittliche Zeit auf dem Element, s.
    var averageTime: TimeInterval? {
        let r = comparableRides
        return r.isEmpty ? nil : r.map(\.duration).reduce(0, +) / Double(r.count)
    }

    /// Fahrten, die sich vergleichen lassen: über mindestens `fullShare` der ganzen Piste. Ohne bekannte Länge über mindestens
    /// die Hälfte der üblichen Strecke (Median).
    private var comparableRides: [Ride] {
        if let fullLength { return rides.filter { $0.distance >= fullLength * Self.fullShare && $0.duration > 0 } }
        let typical = rides.map(\.distance).sorted().dropFirst(rides.count / 2).first ?? 0
        return rides.filter { $0.distance >= typical * 0.5 && $0.duration > 0 }
    }

    // MARK: Lifte

    var waits: [TimeInterval] { rides.compactMap(\.wait) }
    var averageWait: TimeInterval? { waits.isEmpty ? nil : waits.reduce(0, +) / Double(waits.count) }
    var longestWait: TimeInterval? { waits.max() }
    var averageRideTime: TimeInterval? { rides.isEmpty ? nil : totalTime / Double(rides.count) }
    var totalAscent: Double { rides.map(\.segment.ascent).reduce(0, +) }
}
