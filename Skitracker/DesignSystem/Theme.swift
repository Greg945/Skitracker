import SwiftUI

// MARK: - Design-Tokens „Pulverschnee“
//
// Helles Wintermorgen-Thema: Himmelblau, Schnee-Weiß, Lavendel im Schatten, Tinte für Text.
// Die Farbe sitzt in der gezeichneten Berglandschaft (`AlpineScene`), im Tagesrelief und auf dem
// einen Hauptknopf (Rosa → Violett). Flächen, Text und Ränder bleiben ruhig.
// Alle Farben, Abstände, Radien und Textstile kommen von hier. Views setzen keine eigenen Werte.

enum Theme {
    // Landschaft (nur `AlpineScene`, `DayRelief` und Seitenhintergrund)
    static let skyHigh = Color(hex: 0x98B9EE)
    static let skyLow = Color(hex: 0xD3DEF8)
    static let haze = Color(hex: 0xF1DAEA)
    static let snow = Color.white
    static let snowShade = Color(hex: 0xDCDEF6)
    static let rockLight = Color(hex: 0xA9AEEE)
    static let rock = Color(hex: 0x767CD9)
    static let rockDark = Color(hex: 0x5157B8)
    static let farRange = Color(hex: 0xBCC5F2)
    static let pine = Color(hex: 0x2D4A80)
    static let pineLight = Color(hex: 0x4569A8)

    // Flächen
    static let page = Color(hex: 0xF3F4FB)
    /// Milchige Tafel über Karte und Landschaft.
    static let surface = Color.white.opacity(0.9)
    /// Weiße Innenfläche einer Tafel.
    static let surfaceRaised = Color.white
    /// Feld innerhalb einer weißen Fläche (Zellen, Eingaben).
    static let field = Color(hex: 0xEEF0FA)
    static let row = Color.white
    static let stroke = Color(hex: 0x1F2347, opacity: 0.08)
    static let frostStroke = Color.white.opacity(0.9)
    static let shadow = Color(hex: 0x2A2F6B, opacity: 0.10)

    // Text
    static let textPrimary = Color(hex: 0x1F2347)
    static let textSecondary = Color(hex: 0x5D6187)
    static let textTertiary = Color(hex: 0x8F93B3)
    static let onInk = Color.white

    // Rollen
    /// Dunkle runde Knöpfe.
    static let ink = Color(hex: 0x1F2347)
    /// Auswahl, Links, Fortschritt.
    static let accent = Color(hex: 0x6A55D9)
    static let run = Color(hex: 0x3B6FE0)
    static let lift = Color(hex: 0xDB4F94)
    static let pause = Color(hex: 0x9AA0BF)
    static let queue = Color(hex: 0xD9474F)
    static let walk = Color(hex: 0x2E9E74)
    static let success = Color(hex: 0x2E9E74)
    static let warning = Color(hex: 0xB97511)
    static let danger = Color(hex: 0xD23F4B)
    static let record = Color(hex: 0xC27C0E)

    /// Hauptknopf (einziger Farbverlauf in der Bedienung).
    static let cta = LinearGradient(colors: [Color(hex: 0xEE5E9C), Color(hex: 0xA25BE3)],
                                    startPoint: .leading, endPoint: .trailing)

    /// Messkanäle im Sensor-Labor (x, y, z, Betrag, …), gut unterscheidbar auf Hell.
    static let channelColors: [Color] = [Color(hex: 0xD9474F), Color(hex: 0x2E9E74), Color(hex: 0x3B6FE0),
                                         Color(hex: 0xC27C0E), Color(hex: 0x8A55D9), Color(hex: 0x1C93A0)]
    static func channel(_ index: Int) -> Color { channelColors[index % channelColors.count] }
}

enum Spacing {
    static let xxs: CGFloat = 2, xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12
    static let l: CGFloat = 16, xl: CGFloat = 24, xxl: CGFloat = 32
}

enum Radius {
    static let s: CGFloat = 10, m: CGFloat = 14, l: CGFloat = 20, xl: CGFloat = 28
}

/// Eine Kurve, zwei Dauern: kurz für Rückmeldung, etwas länger für Erscheinen.
enum Motion {
    static let quick = Animation.easeOut(duration: 0.18)
    static let enter = Animation.easeOut(duration: 0.32)
}

// MARK: - Textstile

struct AppTextStyle {
    var font: Font
    var tracking: CGFloat = 0
    var textCase: Text.Case?

    var original: AppTextStyle { var s = self; s.textCase = nil; return s }

    /// Live-Tempo auf der Tafel: groß, leicht, schräg wie in Fahrt.
    static let speed = AppTextStyle(font: .system(size: 84, weight: .light).italic(), tracking: -1)
    /// Große Zahl in Köpfen (Höhenmeter des Tages, der Saison).
    static let hero = AppTextStyle(font: .system(size: 56, weight: .light), tracking: -0.5)
    static let display = AppTextStyle(font: .system(.largeTitle).weight(.regular))
    /// Kennzahl in Tafeln
    static let metric = AppTextStyle(font: .system(.title2).weight(.medium))
    static let metricSmall = AppTextStyle(font: .system(.title3).weight(.medium))
    static let title = AppTextStyle(font: .system(.title2).weight(.semibold))
    static let headline = AppTextStyle(font: .headline)
    static let body = AppTextStyle(font: .body)
    static let caption = AppTextStyle(font: .caption)
    /// Kleine Beschriftung über einem Wert oder Block (Satzanfang groß, keine Versalien).
    static let eyebrow = AppTextStyle(font: .footnote.weight(.medium))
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
