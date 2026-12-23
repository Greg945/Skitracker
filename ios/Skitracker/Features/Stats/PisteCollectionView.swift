import SwiftUI

/// Name und Farbe der Pistengruppen.
extension PisteCollection.Level {
    var title: String {
        switch self {
        case .blue: "Blau"
        case .red: "Rot"
        case .black: "Schwarz"
        case .route: "Skirouten"
        }
    }

    var color: Color {
        switch self {
        case .blue: PisteDifficulty.easy.mapColor
        case .red: PisteDifficulty.intermediate.mapColor
        case .black: PisteDifficulty.advanced.mapColor
        case .route: PisteDifficulty.freeride.mapColor
        }
    }
}
