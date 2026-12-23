import SwiftUI

/// Farben wie in der App (`Theme`), hier eigenständig, weil die Erweiterung klein bleiben soll.
enum Ink {
    static let navy = Color(red: 0x14 / 255, green: 0x18 / 255, blue: 0x2E / 255)
    static let mint = Color(red: 0x3E / 255, green: 0xE0 / 255, blue: 0xA8 / 255)
    static let grey = Color(red: 0x55 / 255, green: 0x5A / 255, blue: 0x72 / 255)
}

struct Speed: View {
    let value: Int
    var size: CGFloat
    var color: Color
    var unit: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(value)")
                .font(.system(size: size, weight: .black).width(.expanded))
                .foregroundStyle(color)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(value)))
            Text("km/h").font(.subheadline.weight(.bold)).foregroundStyle(unit)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// Links groß das Tempo, rechts das Höchsttempo als Mint-Sticker. Sonst nichts.
struct LockScreenView: View {
    let state: SkiDayActivity.ContentState
    let isStale: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Label(isStale ? "Kein neuer Wert" : state.activity.title, systemImage: state.activity.systemImage)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Ink.grey)
                Speed(value: state.speed, size: 54, color: Ink.navy, unit: Ink.grey)
                    .opacity(isStale ? 0.4 : 1)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 4) {
                Text("Höchsttempo").font(.footnote.weight(.bold)).foregroundStyle(Ink.grey)
                Text("\(state.maxSpeed) km/h")
                    .font(.title3.weight(.heavy).width(.expanded))
                    .monospacedDigit()
                    .foregroundStyle(Ink.navy)
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(Capsule().fill(Ink.mint).overlay(Capsule().strokeBorder(Ink.navy, lineWidth: 1.5)))
            }
            .fixedSize()
        }
        .padding(16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Geschwindigkeit \(state.speed) Kilometer pro Stunde, Höchsttempo \(state.maxSpeed)")
    }
}
