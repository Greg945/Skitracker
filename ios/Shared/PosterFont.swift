import CoreText
import SwiftUI
import UIKit

// MARK: - Schrift „Jost“
//
// Geometrische Grotesk nach Vorbild der 1920er (SIL Open Font License 1.1, Text in `Jost-OFL.txt`).
// Die ganze App benutzt sie: `Font.body`, `.caption`, `.system(…)` sind hier überschrieben, damit jede Ansicht ohne Änderung
// folgt. Alles skaliert mit der Schriftgröße in den iPhone-Einstellungen. Jost läuft kleiner als San Francisco, deshalb ist
// jede Stufe rund einen Punkt größer.

nonisolated enum PosterFont {
    /// Beim ersten Zugriff einmal anmelden (kein Eintrag im Info.plist nötig).
    static let family: String = {
        if let url = Bundle.main.url(forResource: "Jost", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return "Jost"
    }()

    static func size(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .extraLargeTitle2: 30
        case .extraLargeTitle: 38
        case .largeTitle: 38
        case .title: 30
        case .title2: 24
        case .title3: 21
        case .headline, .body: 18
        case .callout: 17
        case .subheadline: 16
        case .footnote: 14
        case .caption: 13
        case .caption2: 12
        @unknown default: 18
        }
    }

    /// Für Stellen, die UIKit zeichnet (Navigationstitel).
    @MainActor
    static func uiFont(_ size: CGFloat, _ weight: UIFont.Weight, _ style: UIFont.TextStyle) -> UIFont {
        let d = UIFontDescriptor(fontAttributes: [.family: family, .traits: [UIFontDescriptor.TraitKey.weight: weight]])
        return UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(descriptor: d, size: size))
    }
}

nonisolated extension Font {
    static func poster(_ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font {
        .custom(PosterFont.family, size: PosterFont.size(style), relativeTo: style).weight(weight)
    }

    static var largeTitle: Font { poster(.largeTitle) }
    static var title: Font { poster(.title) }
    static var title2: Font { poster(.title2) }
    static var title3: Font { poster(.title3) }
    static var headline: Font { poster(.headline, .semibold) }
    static var body: Font { poster(.body) }
    static var callout: Font { poster(.callout) }
    static var subheadline: Font { poster(.subheadline) }
    static var footnote: Font { poster(.footnote) }
    static var caption: Font { poster(.caption, .medium) }
    static var caption2: Font { poster(.caption2, .medium) }

    static func system(_ style: Font.TextStyle, design: Font.Design? = nil, weight: Font.Weight? = nil) -> Font {
        poster(style, weight ?? .regular)
    }

    /// Feste Größe (Kreise, Teilen-Bild, Symbole).
    static func system(size: CGFloat, weight: Font.Weight? = nil, design: Font.Design? = nil) -> Font {
        .custom(PosterFont.family, fixedSize: size).weight(weight ?? .regular)
    }
}
