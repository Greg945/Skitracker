import SwiftUI

// MARK: - Design-Tokens „Neon Glacier“
//
// Dunkles Nacht-Gletscher-Thema: tiefblauer Hintergrund mit Polarlicht-Schimmer,
// Eis-Cyan → Violett als Hauptverlauf, Orange → Pink für Lifte und Rekorde.
// Alle Farben, Abstände, Radien und Textstile kommen von hier. Views setzen keine eigenen Werte.

enum Theme {
    // Hintergrund
    static let backgroundTop = Color(hex: 0x0B1230)
    static let backgroundBottom = Color(hex: 0x03040C)
    static let glowCyan = Color(hex: 0x22D3EE)
    static let glowViolet = Color(hex: 0x8B5CF6)
    static let glowPink = Color(hex: 0xEC4899)

    // Flächen
    static let surface = Color.white.opacity(0.06)
    static let surfaceRaised = Color.white.opacity(0.10)
    static let row = Color(hex: 0x141A33).opacity(0.85)
    static let stroke = Color.white.opacity(0.10)

    // Text
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.62)
    static let textTertiary = Color.white.opacity(0.40)

    // Rollen
    static let accent = Color(hex: 0x38BDF8)
    static let run = Color(hex: 0x38BDF8)
    static let lift = Color(hex: 0xFB923C)
    static let pause = Color(hex: 0x94A3B8)
    static let queue = Color(hex: 0xF43F5E)
    static let walk = Color(hex: 0x34D399)
    static let success = Color(hex: 0x34D399)
    static let warning = Color(hex: 0xFBBF24)
    static let danger = Color(hex: 0xF43F5E)
    static let record = Color(hex: 0xFACC15)

    // Verläufe
    static let accentGradient = LinearGradient(colors: [Color(hex: 0x22D3EE), Color(hex: 0x3B82F6), Color(hex: 0x8B5CF6)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
    static let hotGradient = LinearGradient(colors: [Color(hex: 0xFB923C), Color(hex: 0xEC4899)],
                                            startPoint: .topLeading, endPoint: .bottomTrailing)
    static let goldGradient = LinearGradient(colors: [Color(hex: 0xFDE047), Color(hex: 0xF97316)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing)
    static let iceGradient = LinearGradient(colors: [Color(hex: 0xE0F2FE), Color(hex: 0x7DD3FC)],
                                            startPoint: .top, endPoint: .bottom)
    static let strokeGradient = LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.04)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
    /// Messkanäle im Sensor-Labor (x, y, z, Betrag, …), gut unterscheidbar auf Dunkel.
    static let channelColors: [Color] = [Color(hex: 0xF87171), Color(hex: 0x4ADE80), Color(hex: 0x60A5FA),
                                         Color(hex: 0xFACC15), Color(hex: 0xC084FC), Color(hex: 0x2DD4BF)]
    static func channel(_ index: Int) -> Color { channelColors[index % channelColors.count] }
    /// Ring/Tacho: kalt → heiß
    static let speedColors: [Color] = [Color(hex: 0x22D3EE), Color(hex: 0x3B82F6), Color(hex: 0x8B5CF6),
                                       Color(hex: 0xEC4899), Color(hex: 0xFB923C)]
}

enum Spacing {
    static let xxs: CGFloat = 2, xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12
    static let l: CGFloat = 16, xl: CGFloat = 24, xxl: CGFloat = 36
}

enum Radius {
    static let s: CGFloat = 10, m: CGFloat = 16, l: CGFloat = 22, xl: CGFloat = 30
}

// MARK: - Textstile

struct AppTextStyle {
    var font: Font
    var tracking: CGFloat = 0
    var textCase: Text.Case?

    var original: AppTextStyle { var s = self; s.textCase = nil; return s }

    /// Riesige Zahl im Tacho
    static let hero = AppTextStyle(font: .system(size: 64, weight: .heavy, design: .rounded))
    /// Große Zahl in Hero-Karten
    static let display = AppTextStyle(font: .system(.largeTitle, design: .rounded).weight(.heavy))
    /// Kennzahl in Kacheln
    static let metric = AppTextStyle(font: .system(.title2, design: .rounded).weight(.bold))
    static let metricSmall = AppTextStyle(font: .system(.headline, design: .rounded).weight(.bold))
    static let title = AppTextStyle(font: .system(.title2, design: .rounded).weight(.bold))
    static let headline = AppTextStyle(font: .system(.headline, design: .rounded))
    static let body = AppTextStyle(font: .body)
    static let caption = AppTextStyle(font: .caption)
    /// Kleine Überschrift in Großbuchstaben
    static let eyebrow = AppTextStyle(font: .caption2.weight(.bold), tracking: 1.2, textCase: .uppercase)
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
