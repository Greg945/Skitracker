import SwiftUI

// MARK: - Design-Tokens „Plakat 1936“
//
// Ein Skiplakat der 1930er: sechs flache Farben, keine Verläufe, keine Ränder, keine Schatten, keine runden Ecken.
// - Nachtblau: Schrift, Auswahl, Lifte. - Rot: Hauptknopf, Abfahrten, das Besondere. - Eis: Himmel, ruhige Flächen, Bestwerte.
// - Gletscherblau und Tannengrün: Landschaft. - Papier: Tafeln.
// - Regel: Gewählt ist immer Nachtblau. Was man antippen kann, trägt unten einen nachtblauen Balken.
// Auf Rot, Nachtblau und Tannengrün steht Weiß, auf Eis Nachtblau. Pistenfarben bleiben echt (blau, rot, schwarz).

enum Theme {
    // Plakatfarben
    static let night = Color(hex: 0x14284F)
    static let red = Color(hex: 0xD42A34)
    static let redDeep = Color(hex: 0xA51A28)
    static let ice = Color(hex: 0xA9CBE0)
    static let iceSoft = Color(hex: 0xDCEBF4)
    static let glacier = Color(hex: 0x5F8FB8)
    /// Gletscherblau, dunkel genug für weiße Schrift.
    static let glacierDeep = Color(hex: 0x3F6F9E)
    static let fir = Color(hex: 0x1C5247)
    static let paper = Color(hex: 0xFBFDFF)

    // Rollen der App (Namen wie in der Vorlage, damit jede Ansicht ohne Änderung folgt)
    static let cobalt = night
    static let cobaltDeep = Color(hex: 0x0C1A36)
    static let cobaltSoft = iceSoft
    static let violet = red
    static let violetDeep = redDeep
    static let violetSoft = Color(hex: 0xF8DCDC)
    static let marker = ice
    static let markerSoft = Color(hex: 0xCFE2EE)
    static let markerInk = fir
    static let sun = red
    /// Besonnte Pistenstücke auf Karte und Pistenplan: nicht rot, sonst sähen sie aus wie rote Pisten.
    static let sunMark = Color(hex: 0x7FB8DE)

    // Flächen
    static let page = Color(hex: 0xE6EFF5)
    static let surface = paper
    static let surfaceRaised = paper
    static let field = iceSoft
    static let row = paper
    static let stroke = Color(hex: 0x14284F, opacity: 0.14)
    /// Plakate haben keine Umrisse.
    static let outline = Color.clear
    static let shadow = Color.clear
    static let hardShadow = Color.clear
    static let snowShade = ice
    static let rock = glacier

    // Text
    static let textPrimary = night
    static let textSecondary = Color(hex: 0x45567A)
    static let textTertiary = Color(hex: 0x52627F)
    /// Hilfslinien und ruhige Flächen, nie Schrift.
    static let quiet = Color(hex: 0x8FA3B8)
    static let onInk = Color.white
    static let onAccent = Color.white

    static let ink = night
    static let accent = night
    /// Links und Werte zum Antippen.
    static let accentText = Color(hex: 0x2B5C8E)
    static let run = red
    static let lift = night
    static let pause = ice
    static let queue = glacier
    static let walk = fir
    static let success = Color(hex: 0x1F6B4B)
    static let warning = redDeep
    static let danger = red
    static let record = markerInk

    /// Pistenfarben (echt, wie auf dem Pistenplan).
    static let pisteBlue = Color(hex: 0x2A6FDB)
    static let pisteRed = Color(hex: 0xD92A2A)
    static let pisteBlack = Color(hex: 0x1B1B1B)
    static let pisteOrange = Color(hex: 0xE8890C)
    static let pisteGrey = Color(hex: 0x7D7D7D)

    /// Messkanäle im Sensor-Labor (x, y, z, Betrag, …), gut unterscheidbar auf Hell.
    static let channelColors: [Color] = [Color(hex: 0xD9363E), Color(hex: 0x3F8A00), Color(hex: 0x2A6FDB),
                                         Color(hex: 0xE35D00), Color(hex: 0x8A55D9), Color(hex: 0x1C93A0)]
    static func channel(_ index: Int) -> Color { channelColors[index % channelColors.count] }

    /// Tafelfarben im Wechsel, damit Listen aus Karten abwechslungsreich wirken (Papier, Kobalt, Violett, Mint).
    /// Schrift darauf: `onFill(_:)`.
    static let fills: [Color] = [surface, cobaltSoft, violetSoft, markerSoft]
    static func fill(_ index: Int) -> Color { fills[index % fills.count] }
    /// Lesbare Schrift auf einer Füllung: weiß auf Kobalt, Violett, Tinte und den dunklen Pistenfarben, sonst Tinte (auch auf Orange).
    static func onFill(_ fill: Color) -> Color {
        [cobalt, cobaltDeep, violet, violetDeep, fir, glacierDeep, ink, pisteBlue, pisteRed, pisteBlack].contains(fill) ? .white : textPrimary
    }
}

enum Spacing {
    static let xxs: CGFloat = 2, xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12
    static let l: CGFloat = 16, xl: CGFloat = 24, xxl: CGFloat = 32
}

enum Radius {
    static let s: CGFloat = 0, m: CGFloat = 0, l: CGFloat = 0, xl: CGFloat = 0
}

/// Bewegung: kurz für Rückmeldung, Feder für Erscheinen und Antippen (verspielt, mit leichtem Nachfedern).
enum Motion {
    /// „Bewegung reduzieren“ in den iPhone-Einstellungen: nur kurz überblenden, nichts federt.
    static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }
    private static func unlessReduced(_ animation: Animation) -> Animation { isReduced ? .easeOut(duration: 0.15) : animation }

    static let quick = Animation.easeOut(duration: 0.18)
    static var enter: Animation { unlessReduced(.spring(response: 0.38, dampingFraction: 0.78)) }
    static var press: Animation { unlessReduced(.spring(response: 0.22, dampingFraction: 0.6)) }
    static var bouncy: Animation { unlessReduced(.spring(response: 0.45, dampingFraction: 0.62)) }
}

/// Balken unter allem, was man antippen kann.
enum Sticker {
    static let border: CGFloat = 0
    static let bar: CGFloat = 4
    static let offset: CGFloat = 0
}

// MARK: - Textstile

struct AppTextStyle {
    var font: Font
    var tracking: CGFloat = 0
    var textCase: Text.Case?

    var original: AppTextStyle { var s = self; s.textCase = nil; return s }

    /// Live-Tempo auf der Tafel.
    static let speed = AppTextStyle(font: .custom(PosterFont.family, size: 96, relativeTo: .largeTitle).weight(.heavy), tracking: -4)
    /// Große Zahl in Köpfen (Höhenmeter des Tages, der Saison).
    static let hero = AppTextStyle(font: .custom(PosterFont.family, size: 74, relativeTo: .largeTitle).weight(.heavy), tracking: -2.5)
    static let display = AppTextStyle(font: .custom(PosterFont.family, size: 46, relativeTo: .largeTitle).weight(.heavy), tracking: -1)
    /// Kennzahl in Tafeln
    static let metric = AppTextStyle(font: .poster(.title, .heavy), tracking: -0.5)
    static let metricSmall = AppTextStyle(font: .poster(.title2, .heavy), tracking: -0.3)
    static let title = AppTextStyle(font: .poster(.title2, .heavy), tracking: -0.3)
    static let headline = AppTextStyle(font: .system(.headline, weight: .bold))
    static let body = AppTextStyle(font: .body)
    static let caption = AppTextStyle(font: .caption)
    /// Kleines Etikett über einem Wert oder Block: normale Schreibung, halbfett, ruhig.
    static let eyebrow = AppTextStyle(font: .system(.footnote, weight: .semibold))
    /// Einheit neben einer großen Zahl.
    static let unit = AppTextStyle(font: .system(.subheadline, weight: .semibold))
}

extension View {
    func appText(_ style: AppTextStyle) -> some View {
        font(style.font).tracking(style.tracking).textCase(style.textCase)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}
