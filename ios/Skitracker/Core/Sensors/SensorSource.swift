import Foundation

/// Eine Quelle für Sensordaten. Jede Quelle gibt es live (iPhone) und als Replay
/// (Simulator/Tests). Die Tracking-Logik sieht nur diesen Strom.
protocol SensorSource: AnyObject {
    /// Kurzer Name für Diagnose-Anzeigen.
    var name: String { get }
    /// Ob die Quelle auf diesem Gerät überhaupt Daten liefern kann.
    var isAvailable: Bool { get }
    /// Startet die Quelle. Der Strom endet, wenn die Quelle fertig ist oder `stop()` gerufen wird.
    func events() -> AsyncStream<SensorEvent>
    func stop()
}

/// Eine Quelle, deren GPS-Genauigkeit und -Rate die `PowerPolicy` während der Aufzeichnung ändert.
protocol LocationConfigurable: AnyObject {
    var configuration: LocationConfiguration { get set }
}

/// Eine Quelle, die die Aufzeichnung anhalten kann, wenn ihre Daten gerade nicht gebraucht werden
/// (Bewegungssensoren im Lift und in Pausen).
protocol MotionPausable: AnyObject {
    var isPaused: Bool { get set }
}

/// Eine Quelle der Bewegungssensoren, deren Rate und Rohdaten-Ausgabe der `SensorPlan` bestimmt.
protocol MotionConfigurable: MotionPausable {
    var motionLevel: SensorPlan.MotionLevel { get set }
}

/// Wie genau und wie oft GPS messen soll. Wird von der `PowerPolicy` gesetzt.
nonisolated struct LocationConfiguration: Hashable, Codable, Sendable {
    enum Accuracy: String, Codable, Sendable, CaseIterable {
        /// Beste Genauigkeit plus Bewegungssensoren (Apple: „BestForNavigation“). Glattere
        /// Geschwindigkeit und Kurs, braucht etwas mehr Strom.
        case navigation
        case best          // beste verfügbare Genauigkeit
        case tenMeters
        case hundredMeters
    }

    var accuracy: Accuracy
    /// Mindestbewegung in Metern bis zum nächsten Punkt (0 = jede Messung).
    var distanceFilter: Double

    /// In Fahrt kein Mindestabstand: Er spart am GPS-Empfänger nichts, aber wer steht (oder nach einem Sturz liegt),
    /// liefert dann keine Punkte mehr. Tacho, Pausen und Sturz-Hinweis brauchen sie.
    static let balanced = LocationConfiguration(accuracy: .best, distanceFilter: 0)
    static let precise = LocationConfiguration(accuracy: .navigation, distanceFilter: 0)
    static let batterySaver = LocationConfiguration(accuracy: .tenMeters, distanceFilter: 0)
    static let idle = LocationConfiguration(accuracy: .hundredMeters, distanceFilter: 50)
}

/// Mindestabstand zwischen zwei GPS-Punkten, in der App statt in iOS: Seit iOS 16.4 kann iOS eine App im Hintergrund anhalten, die
/// auch größere Ortswechsel überwacht (`RecordingGuard`) und dabei grobe Genauigkeit mit `CLLocationManager.distanceFilter` verlangt.
/// https://developer.apple.com/forums/thread/726945
nonisolated struct DistanceGate: Sendable {
    private var last: GeoPoint?

    /// Ob der Punkt weit genug vom zuletzt durchgelassenen liegt. `minimum` 0 = jeder.
    mutating func passes(_ point: GeoPoint, minimum: Double) -> Bool {
        if minimum > 0, let last, GeoMath.distance(last, point) < minimum { return false }
        last = point
        return true
    }
}
