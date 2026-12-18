import Foundation

/// Pistenschwierigkeit, Werte wie OSM `piste:difficulty`.
/// In Österreich: easy = blau, intermediate = rot, advanced/expert = schwarz,
/// freeride = Skiroute.
nonisolated enum PisteDifficulty: String, Codable, Sendable, CaseIterable {
    case novice, easy, intermediate, advanced, expert, freeride, extreme
    case unknown

    init(osmValue: String?) {
        self = osmValue.flatMap(PisteDifficulty.init(rawValue:)) ?? .unknown
    }
}

/// Lifttyp, Werte wie OSM `aerialway=*`.
nonisolated enum LiftKind: String, Codable, Sendable, CaseIterable {
    case cableCar = "cable_car"
    case gondola
    case mixedLift = "mixed_lift"
    case chairLift = "chair_lift"
    case dragLift = "drag_lift"
    case tBar = "t-bar"
    case jBar = "j-bar"
    case platter
    case ropeTow = "rope_tow"
    case magicCarpet = "magic_carpet"
    case other

    init(osmValue: String?) {
        self = osmValue.flatMap(LiftKind.init(rawValue:)) ?? .other
    }
}
