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
        let surfaces: [(String, Color)] = [("surface", Theme.surface), ("page", Theme.page), ("field", Theme.field)]
        for (name, text) in texts {
            for (place, surface) in surfaces {
                let value = contrast(text, surface)
                #expect(value >= 4.5, "\(name) auf \(place): \(value)")
            }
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
