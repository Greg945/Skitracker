import SwiftUI
import Testing
@testable import Skitracker

/// Lesbar auch in der Sonne: Schriftfarben brauchen mindestens 4,5 : 1 (WCAG AA) auf den Flächen, auf denen sie stehen.
@MainActor
struct ContrastTests {
    private func luminance(_ color: Color) -> Double {
        let c = color.resolve(in: EnvironmentValues())
        return 0.2126 * Double(c.linearRed) + 0.7152 * Double(c.linearGreen) + 0.0722 * Double(c.linearBlue)
    }

    private func contrast(_ a: Color, _ b: Color) -> Double {
        let l = [luminance(a), luminance(b)].sorted()
        return (l[1] + 0.05) / (l[0] + 0.05)
    }

    @Test func textIsReadableOnEverySurface() {
        let texts: [(String, Color)] = [("textPrimary", Theme.textPrimary), ("textSecondary", Theme.textSecondary), ("textTertiary", Theme.textTertiary),
                                        ("accentText", Theme.accentText), ("markerInk", Theme.markerInk), ("success", Theme.success),
                                        ("warning", Theme.warning)]
        let surfaces: [(String, Color)] = [("surface", Theme.surface), ("page", Theme.page), ("field", Theme.field),
                                           ("cobaltSoft", Theme.cobaltSoft), ("violetSoft", Theme.violetSoft), ("markerSoft", Theme.markerSoft)]
        for (name, text) in texts {
            // Grün steht nur auf hellen Flächen, nicht auf den hellroten und eisblauen Kacheln.
            for (place, surface) in name == "success" ? Array(surfaces.prefix(3)) : surfaces {
                let value = contrast(text, surface)
                #expect(value >= 4.5, "\(name) auf \(place): \(value)")
            }
        }
    }

    /// Dieselben Regeln gelten auf beiden Enden der Verläufe.
    @Test func textIsReadableAcrossGradients() {
        for fill in [Theme.cobalt, Theme.violet, Theme.ink, Theme.marker] + Theme.fills {
            for shade in Theme.shades(fill) { #expect(contrast(Theme.onFill(fill), shade) >= 4.5, "\(fill) \(shade)") }
        }
        for shade in Theme.shades(Theme.band) { #expect(contrast(Theme.textPrimary, shade) >= 4.5) }
        for tint in [Theme.success, Theme.warning] {
            for shade in Theme.shades(tint) { #expect(contrast(.white, shade) >= 3) }
        }
        let texts = [Theme.textPrimary, Theme.textSecondary, Theme.textTertiary, Theme.accentText, Theme.markerInk, Theme.warning]
        for surface in [Theme.surface, Theme.page, Theme.field, Theme.cobaltSoft, Theme.violetSoft, Theme.markerSoft] {
            for shade in Theme.shades(surface) {
                for text in texts { #expect(contrast(text, shade) >= 4.5, "\(text) auf \(shade)") }
            }
        }
    }

    /// Nur Flächenfarben verlaufen. Pistenfarben bleiben echt.
    @Test func pisteColorsStayFlat() {
        for color in [Theme.pisteBlue, Theme.pisteRed, Theme.pisteBlack, Theme.pisteOrange] { #expect(Theme.shades(color) == [color, color]) }
    }

    /// Auf dem Eishimmel hinter Köpfen steht nur Tinte.
    @Test func inkIsReadableOnTheBand() {
        #expect(contrast(Theme.textPrimary, Theme.band) >= 4.5)
    }

    /// Weiße Symbole auf den Farbfeldern von `IconBadge`: mindestens 3 : 1 (Grafik).
    @Test func iconsAreReadableOnBadges() {
        for tint in [Theme.accent, Theme.run, Theme.lift, Theme.success, Theme.warning, Theme.danger, Theme.textSecondary, Theme.textTertiary] + Theme.channelColors {
            #expect(contrast(.white, tint) >= 3)
        }
    }

    /// Nummern stehen direkt auf der Pistenfarbe, auf dem Orange der Skirouten deshalb dunkel.
    @Test func numbersAreReadableOnEveryPiste() {
        for d in [PisteDifficulty.easy, .intermediate, .advanced, .freeride] {
            #expect(contrast(Theme.onFill(d.mapColor), d.mapColor) >= 4.5, "\(d)")
        }
        #expect(Theme.onFill(PisteDifficulty.freeride.mapColor) == Theme.textPrimary)
    }

    @Test func textIsReadableOnFills() {
        for fill in [Theme.cobalt, Theme.violet, Theme.ink, Theme.cobaltDeep, Theme.violetDeep] + Theme.fills + [Theme.marker] {
            #expect(contrast(Theme.onFill(fill), fill) >= 4.5)
        }
    }
}
