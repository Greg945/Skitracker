import AppIntents
import SwiftUI

/// Farben wie in der App (`Theme`), hier eigenständig, weil die Erweiterung klein bleiben soll.
enum Ink {
    static let navy = Color(red: 0x14 / 255, green: 0x28 / 255, blue: 0x4F / 255)
    static let mint = Color(red: 0xA9 / 255, green: 0xCB / 255, blue: 0xE0 / 255)
    static let grey = Color(red: 0x45 / 255, green: 0x56 / 255, blue: 0x7A / 255)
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

extension SkiDayActivity.PisteColor {
    var fill: Color {
        switch self {
        case .blue: Color(red: 0x2A / 255, green: 0x6F / 255, blue: 0xDB / 255)
        case .red: Color(red: 0xD9 / 255, green: 0x2A / 255, blue: 0x2A / 255)
        case .black: Color(red: 0x1B / 255, green: 0x1B / 255, blue: 0x1B / 255)
        case .orange: Color(red: 0xE8 / 255, green: 0x89 / 255, blue: 0x0C / 255)
        case .grey: Color(red: 0x7D / 255, green: 0x7D / 255, blue: 0x7D / 255)
        }
    }
    var text: Color { self == .orange ? Ink.navy : .white }
}

/// Fünf Sterne zum Antippen, groß genug für Handschuhe.
struct RatingStars: View {
    let rating: SkiDayActivity.Rating
    /// Umriss der leeren Sterne: dunkel auf Weiß, hell in der Dynamic Island.
    var outline = Ink.navy

    var body: some View {
        HStack(spacing: 0) {
            ForEach(1...5, id: \.self) { n in
                let filled = n <= rating.stars ?? 0
                Button(intent: RatePisteIntent(piste: rating.piste, stars: n)) {
                    Image(systemName: "star")
                        .foregroundStyle(outline)
                        .background { if filled { Image(systemName: "star.fill").foregroundStyle(Ink.mint) } }
                        .font(.system(size: 28, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(n == 1 ? "1 Stern" : "\(n) Sterne")
            }
        }
    }
}

/// Nach der Abfahrt: „Wie war Piste 13?“ mit fünf Sternen. Das Tempo zählt im Lift nicht, nur das Höchsttempo bleibt.
struct LockScreenRatingView: View {
    let state: SkiDayActivity.ContentState
    let rating: SkiDayActivity.Rating

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Text(rating.number)
                    .font(.subheadline.weight(.heavy).width(.expanded))
                    .foregroundStyle(rating.color.text)
                    .padding(.horizontal, 8).frame(minWidth: 34, minHeight: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(rating.color.fill))
                Text(rating.stars == nil ? "Wie war die Piste?" : "Gespeichert")
                    .font(.headline.weight(.bold)).foregroundStyle(Ink.navy)
                Spacer(minLength: 0)
                Text("max. \(state.maxSpeed) km/h").font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(Ink.grey)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            RatingStars(rating: rating)
        }
        .padding(16)
    }
}

/// Links groß das Tempo, rechts das Höchsttempo als Mint-Sticker. Sonst nichts, außer nach einer Abfahrt die Sterne.
struct LockScreenView: View {
    let state: SkiDayActivity.ContentState
    let isStale: Bool

    var body: some View {
        if let rating = state.rating, !isStale { LockScreenRatingView(state: state, rating: rating) } else { speed }
    }

    private var speed: some View {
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
