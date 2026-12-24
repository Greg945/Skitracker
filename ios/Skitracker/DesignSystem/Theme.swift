import SwiftUI

// MARK: - Design-Tokens „Kobalt & Violett“
//
// Skizzenbuch am Berg: zwei Hauptfarben, eine Kontrastfarbe, Papier und Tinte.
// - Kobalt (Blau): Hauptknopf, Auswahl, gewählter Unter-Tab, Fortschritt.
// - Violett: Abfahrten, zweite Tafelfarbe, Abwechslung.
// - Marker (Gletscher-Mint): Kontrast für Markierungen, Bestwerte, Sticker. Nur als Füllung mit Tinte darauf,
//   nie als Schrift auf Papier; als Schrift `markerInk`.
// - Regel: Gewählt ist immer Kobalt. Mint heißt „besonders gut“ (Bestwert, neu), nie „gewählt“.
//   Den harten Schatten hat nur, was man antippen kann.
// Tinte ist ein dunkles Navy für Text, Ränder, Lifte und dunkle Flächen. Auf Kobalt und Violett steht Weiß.
// Pistenfarben bleiben echt (blau, rot, schwarz). Alle Farben, Abstände, Radien, Textstile kommen von hier.

enum Theme {
    // Hauptfarben
    static let cobalt = Color(hex: 0x3A5BF0)
    static let cobaltDeep = Color(hex: 0x2540C8)
    static let cobaltSoft = Color(hex: 0xDDE3FF)
    static let violet = Color(hex: 0x7B4DFF)
    static let violetDeep = Color(hex: 0x5A2FD6)
    static let violetSoft = Color(hex: 0xEAE1FF)
    // Kontrast
    static let marker = Color(hex: 0x3EE0A8)
    static let markerSoft = Color(hex: 0xC9F7E6)
    /// Marker dunkel genug für Linien und Text auf Papier.
    static let markerInk = Color(hex: 0x0E7A57)

    // Landschaft (nur `AlpineScene`, `DayRelief`, Skizzen und Köpfe): violetter Himmel, Kobalt-Berge, Mint-Sonne.
    static let skyHigh = Color(hex: 0x8A6BFF)
    static let skyLow = Color(hex: 0xC8B9FF)
    static let haze = Color(hex: 0xEFEAFF)
    static let snow = Color.white
    static let snowShade = Color(hex: 0xD6DDFF)
    static let rockLight = Color(hex: 0x5F7BFF)
    static let rock = Color(hex: 0x3A5BF0)
    static let rockDark = Color(hex: 0x2238B0)
    static let farRange = Color(hex: 0xA996FF)
    static let pine = Color(hex: 0x14182E)
    static let pineLight = Color(hex: 0x323A5E)
    static let sun = marker

    // Flächen
    static let page = Color(hex: 0xF7F6FF)
    /// Tafel (Sticker): weiß mit Tinte-Rand.
    static let surface = Color.white
    /// Weiße Innenfläche einer Tafel.
    static let surfaceRaised = Color.white
    /// Feld innerhalb einer weißen Fläche (Zellen, Eingaben).
    static let field = Color(hex: 0xEFEDFF)
    static let row = Color.white
    static let stroke = Color(hex: 0x14182E, opacity: 0.10)
    /// Kräftiger Sticker-Rand.
    static let outline = Color(hex: 0x14182E)
    static let frostStroke = Color(hex: 0x14182E, opacity: 0.85)
    static let shadow = Color(hex: 0x14182E, opacity: 0.12)
    /// Harter Versatz-Schatten der Sticker.
    static let hardShadow = Color(hex: 0x14182E)

    // Text
    static let textPrimary = Color(hex: 0x14182E)
    static let textSecondary = Color(hex: 0x555A72)
    /// Nebensächliches, aber lesbar: mindestens 4,5 : 1 auf Weiß, Papier und `field`.
    static let textTertiary = Color(hex: 0x666B83)
    /// Hilfslinien und ruhige Flächen, nie Schrift (nur 2,9 : 1).
    static let quiet = Color(hex: 0x9398AD)
    static let onInk = Color.white
    static let onAccent = Color.white

    // Rollen
    /// Dunkle Knöpfe und Flächen.
    static let ink = Color(hex: 0x14182E)
    /// Auswahl, Fortschritt, Hauptfarbe (Füllungen und große Schrift).
    static let accent = cobalt
    /// Akzent als kleine Schrift auf Weiß (Links, Werte).
    static let accentText = Color(hex: 0x2B45D6)
    static let run = violet
    static let lift = Color(hex: 0x14182E)
    static let pause = Color(hex: 0xB3B7C7)
    /// Anstehen: Beere, damit es nicht wie eine rote Piste oder eine Warnung aussieht.
    static let queue = Color(hex: 0xB8408F)
    static let walk = Color(hex: 0x2E8A57)
    static let success = Color(hex: 0x267A4B)
    /// Achtung, aber kein Notfall: dunkle Beere (kein Orange, das gehört den Skirouten).
    static let warning = Color(hex: 0x9A2F7A)
    static let danger = Color(hex: 0xD9363E)
    /// Bestwerte als Schrift (dunkler Marker); als Fläche `marker`.
    static let record = markerInk

    /// Pistenfarben (echt, wie auf dem Pistenplan).
    static let pisteBlue = Color(hex: 0x2A6FDB)
    static let pisteRed = Color(hex: 0xD92A2A)
    static let pisteBlack = Color(hex: 0x1B1B1B)
    static let pisteOrange = Color(hex: 0xE8890C)
    static let pisteGrey = Color(hex: 0x7D7D7D)

    /// Hauptknopf: Kobalt, leicht nach Tief verlaufend.
    static let cta = LinearGradient(colors: [cobalt, cobaltDeep], startPoint: .leading, endPoint: .trailing)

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
        [cobalt, cobaltDeep, violet, violetDeep, ink, pisteBlue, pisteRed, pisteBlack].contains(fill) ? .white : textPrimary
    }
}

enum Spacing {
    static let xxs: CGFloat = 2, xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12
    static let l: CGFloat = 16, xl: CGFloat = 24, xxl: CGFloat = 32
}

enum Radius {
    static let s: CGFloat = 12, m: CGFloat = 16, l: CGFloat = 22, xl: CGFloat = 30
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

/// Sticker-Maße: Randstärke und Versatz des harten Schattens.
enum Sticker {
    static let border: CGFloat = 1.5
    static let offset: CGFloat = 3
}

// MARK: - Textstile

struct AppTextStyle {
    var font: Font
    var tracking: CGFloat = 0
    var textCase: Text.Case?

    var original: AppTextStyle { var s = self; s.textCase = nil; return s }

    /// Live-Tempo: riesig, schwarz, breit.
    static let speed = AppTextStyle(font: .system(size: 88, weight: .black).width(.expanded), tracking: -2)
    /// Große Zahl in Köpfen (Höhenmeter des Tages, der Saison).
    static let hero = AppTextStyle(font: .system(size: 60, weight: .black).width(.expanded), tracking: -1.5)
    static let display = AppTextStyle(font: .system(.largeTitle, weight: .black).width(.expanded), tracking: -0.5)
    /// Kennzahl in Tafeln
    static let metric = AppTextStyle(font: .system(.title, weight: .bold).width(.expanded), tracking: -0.5)
    static let metricSmall = AppTextStyle(font: .system(.title3, weight: .bold).width(.expanded))
    static let title = AppTextStyle(font: .system(.title2, weight: .bold).width(.expanded), tracking: -0.3)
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
