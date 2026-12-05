import Foundation

/// Art eines Abschnitts im Skitag. Wird von der Segmentierung (Phase 2) erzeugt
/// und steht in Replays als Sollwert ("truth") für Tests.
nonisolated enum SegmentKind: String, Codable, Sendable, CaseIterable {
    case run      // Abfahrt
    case lift     // Liftfahrt
    case pause    // Pause, Hütte
    case queue    // Anstehen am Lift
    case walk     // Gehen
    case other
}
