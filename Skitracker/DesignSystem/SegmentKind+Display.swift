import SwiftUI

/// Anzeige von Abschnittsarten: Name, Symbol, Farbe. Überall gleich verwenden.
extension SegmentKind {
    var title: String {
        switch self {
        case .run: "Abfahrt"
        case .lift: "Liftfahrt"
        case .pause: "Pause"
        case .queue: "Anstehen"
        case .walk: "Gehen"
        case .other: "Sonstiges"
        }
    }

    /// Kurzer Satz für „was mache ich gerade“.
    var activityTitle: String {
        switch self {
        case .run: "Auf der Piste"
        case .lift: "Im Lift"
        case .pause: "Pause"
        case .queue: "Am Lift anstehen"
        case .walk: "Zu Fuß"
        case .other: "Unterwegs"
        }
    }

    var systemImage: String {
        switch self {
        case .run: "figure.skiing.downhill"
        case .lift: "cablecar"
        case .pause: "cup.and.saucer"
        case .queue: "hourglass"
        case .walk: "figure.walk"
        case .other: "questionmark"
        }
    }

    var color: Color {
        switch self {
        case .run: Theme.run
        case .lift: Theme.lift
        case .pause: Theme.pause
        case .queue: Theme.queue
        case .walk: Theme.walk
        case .other: Theme.textTertiary
        }
    }
}

/// Der Tag als farbiges Band: jede Farbe ein Abschnitt, Breite nach Dauer.
struct SegmentTimeline: View {
    let segments: [Segment]

    var body: some View {
        let total = max(1, segments.map(\.duration).reduce(0, +))
        GeometryReader { geo in
            HStack(spacing: 0) {
                ForEach(segments) { s in
                    Rectangle()
                        .fill(LinearGradient(colors: [s.kind.color, s.kind.color.opacity(0.7)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: geo.size.width * s.duration / total)
                }
            }
        }
        .frame(height: 18)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.15), lineWidth: 1))
        .shadow(color: Theme.run.opacity(0.35), radius: 8)
        .accessibilityLabel("Tagesablauf mit \(segments.count) Abschnitten")
    }
}

/// Legende zur Zeitleiste (nur Arten, die vorkommen).
struct SegmentLegend: View {
    let kinds: [SegmentKind]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(kinds, id: \.self) { kind in
                HStack(spacing: 4) {
                    Circle().fill(kind.color).frame(width: 8, height: 8)
                    Text(kind.title)
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(Theme.textSecondary)
    }
}
