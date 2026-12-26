import SwiftUI

// MARK: - Design-Tokens, Farben „Plakat 1936“
//
// Die Farben eines Skiplakats der 1930er im Sticker-Stil der App. Die Namen stammen aus „Kobalt & Violett“ und bezeichnen Rollen.
// - `cobalt` = Gletscherblau: Auswahl, gewählter Unter-Tab, Fortschritt.
// - `violet` = Plakatrot: Hauptknopf, Abfahrten, kräftige Tafeln.
// - `marker` = Eisblau: Markierungen, Bestwerte, Sticker. Nur als Füllung mit Tinte darauf, als Schrift `markerInk` (Tannengrün).
// - Regel: Gewählt ist immer Gletscherblau. Eis heißt „besonders gut“ (Bestwert, neu), nie „gewählt“.
//   Den harten Schatten hat nur, was man antippen kann.
// Tinte ist Nachtblau für Text, Ränder, Lifte und dunkle Flächen. Auf Gletscherblau und Rot steht Weiß.
// Pistenfarben bleiben echt (blau, rot, schwarz). Alle Farben, Abstände, Radien, Textstile kommen von hier.

enum Theme {
    // Hauptfarben
    static let cobalt = Color(hex: 0x3F6F9E)
    static let cobaltDeep = Color(hex: 0x2B5C8E)
    static let cobaltSoft = Color(hex: 0xC2DDEE)
    static let violet = Color(hex: 0xD42A34)
    static let violetDeep = Color(hex: 0xA51A28)
    static let violetSoft = Color(hex: 0xF7C9C6)
    // Kontrast
    static let marker = Color(hex: 0xA9CBE0)
    static let markerSoft = Color(hex: 0xBAD8EA)
    /// Marker dunkel genug für Linien und Text auf Papier.
    static let markerInk = Color(hex: 0x1C5247)

    // Landschaft (nur `AlpineScene`, `DayRelief`, Skizzen und Köpfe): Eishimmel, Gletscherberge, rote Sonne.
    static let skyHigh = Color(hex: 0x5F8FB8)
    static let skyLow = Color(hex: 0xA9CBE0)
    static let haze = Color(hex: 0xE6EFF5)
    static let snow = Color.white
    static let snowShade = Color(hex: 0xC5DCEA)
    static let rockLight = Color(hex: 0x5F8FB8)
    static let rock = Color(hex: 0x3F6F9E)
    static let rockDark = Color(hex: 0x14284F)
    static let farRange = Color(hex: 0x8FB3CF)
    static let pine = Color(hex: 0x1C5247)
    static let pineLight = Color(hex: 0x3B7466)
    static let sun = violet
    /// Besonnte Pistenstücke auf Karte und Pistenplan: nicht rot, sonst sähen sie aus wie rote Pisten.
    static let sunMark = Color(hex: 0x7FB8DE)

    // Flächen
    static let page = Color(hex: 0xE4F0F8)
    /// Farbfeld hinter dem Kopf jedes Haupt-Tabs und oben auf jeder Seite: Eishimmel des Plakats. Schrift darauf immer Tinte.
    static let band = Color(hex: 0x93C1DF)
    /// Tafel (Sticker): weiß mit Tinte-Rand.
    static let surface = Color.white
    /// Weiße Innenfläche einer Tafel.
    static let surfaceRaised = Color.white
    /// Feld innerhalb einer weißen Fläche (Zellen, Eingaben).
    static let field = Color(hex: 0xD8E8F3)
    static let row = Color.white
    static let stroke = Color(hex: 0x14284F, opacity: 0.10)
    /// Kräftiger Sticker-Rand.
    static let outline = Color(hex: 0x14284F)
    static let frostStroke = Color(hex: 0x14284F, opacity: 0.85)
    static let shadow = Color(hex: 0x14284F, opacity: 0.12)
    /// Harter Versatz-Schatten der Sticker.
    static let hardShadow = Color(hex: 0x14284F)

    // Text
    static let textPrimary = Color(hex: 0x14284F)
    static let textSecondary = Color(hex: 0x45567A)
    /// Nebensächliches, aber lesbar: mindestens 4,5 : 1 auf Weiß, Papier und `field`.
    static let textTertiary = Color(hex: 0x4A5A78)
    /// Hilfslinien und ruhige Flächen, nie Schrift (nur 2,9 : 1).
    static let quiet = Color(hex: 0x8FA3B8)
    static let onInk = Color.white
    static let onAccent = Color.white

    // Rollen
    /// Dunkle Knöpfe und Flächen.
    static let ink = Color(hex: 0x14284F)
    /// Auswahl, Fortschritt, Hauptfarbe (Füllungen und große Schrift).
    static let accent = cobalt
    /// Akzent als kleine Schrift auf Weiß (Links, Werte).
    static let accentText = Color(hex: 0x2B5C8E)
    static let run = violet
    static let lift = Color(hex: 0x14284F)
    static let pause = Color(hex: 0xA9CBE0)
    /// Anstehen: Gletscherblau.
    static let queue = Color(hex: 0x5F8FB8)
    static let walk = Color(hex: 0x1C5247)
    static let success = Color(hex: 0x1F6B4B)
    /// Achtung, aber kein Notfall: dunkles Rot (kein Orange, das gehört den Skirouten).
    static let warning = Color(hex: 0xA51A28)
    static let danger = Color(hex: 0xD42A34)
    /// Bestwerte als Schrift (dunkler Marker); als Fläche `marker`.
    static let record = markerInk

    /// Pistenfarben (echt, wie auf dem Pistenplan).
    static let pisteBlue = Color(hex: 0x2A6FDB)
    static let pisteRed = Color(hex: 0xD92A2A)
    static let pisteBlack = Color(hex: 0x1B1B1B)
    static let pisteOrange = Color(hex: 0xE8890C)
    static let pisteGrey = Color(hex: 0x7D7D7D)

    // MARK: Verläufe „Gletscherlicht“

    /// Die zwei Stufen, zwischen denen eine Flächenfarbe leicht verläuft: Blau in Eistürkis, Rot leuchtet leicht auf, Weiß wird ein Hauch Eis.
    /// Alle anderen Farben (Pisten, Avatare) bleiben einfarbig. Schrift muss auf beiden Stufen lesbar sein (`ContrastTests`).
    static func shades(_ fill: Color) -> [Color] {
        switch fill {
        case cobalt: [Color(hex: 0x2F5C93), Color(hex: 0x3B7AA1)]
        case violet: [Color(hex: 0xBE1F30), Color(hex: 0xD93A44)]
        case ink: [Color(hex: 0x14284F), Color(hex: 0x23406F)]
        case success: [Color(hex: 0x1F6B4B), Color(hex: 0x2A7D5E)]
        case warning: [Color(hex: 0xA51A28), Color(hex: 0xB92B38)]
        case cobaltSoft: [Color(hex: 0xDDF1F4), Color(hex: 0xBCD8EE)]
        case violetSoft: [Color(hex: 0xFBDDE0), Color(hex: 0xF6C6C0)]
        case markerSoft: [Color(hex: 0xD3EBF1), markerSoft]
        case marker: [Color(hex: 0xC6E3EE), Color(hex: 0x9CC3DE)]
        case field: [Color(hex: 0xE6F3F7), Color(hex: 0xD2E4F2)]
        case surface: [surface, Color(hex: 0xEEF8FA)]
        case page: [Color(hex: 0xF0F9FA), Color(hex: 0xDAE8F5)]
        case band: [Color(hex: 0x6FA6D2), Color(hex: 0xC3E5EC)]
        default: [fill, fill]
        }
    }

    /// Leichter Verlauf einer Flächenfarbe von links oben nach rechts unten.
    static func gradient(_ fill: Color) -> LinearGradient {
        LinearGradient(colors: shades(fill), startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Himmel und Seiten verlaufen von oben nach unten.
    static func sky(_ fill: Color) -> LinearGradient {
        LinearGradient(colors: shades(fill), startPoint: .top, endPoint: .bottom)
    }

    /// Messkanäle im Sensor-Labor (x, y, z, Betrag, …), gut unterscheidbar auf Hell.
    static let channelColors: [Color] = [Color(hex: 0xD9363E), Color(hex: 0x3F8A00), Color(hex: 0x2A6FDB),
                                         Color(hex: 0xE35D00), Color(hex: 0x8A55D9), Color(hex: 0x1C93A0)]
    static func channel(_ index: Int) -> Color { channelColors[index % channelColors.count] }

    /// Tafelfarben im Wechsel, damit Listen aus Karten abwechslungsreich wirken (Papier, Gletscherblau, Rot, Eis).
    /// Schrift darauf: `onFill(_:)`.
    static let fills: [Color] = [surface, cobaltSoft, violetSoft, markerSoft]
    static func fill(_ index: Int) -> Color { fills[index % fills.count] }
    /// Lesbare Schrift auf einer Füllung: weiß auf Gletscherblau, Rot, Tinte und den dunklen Pistenfarben, sonst Tinte (auch auf Orange).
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
