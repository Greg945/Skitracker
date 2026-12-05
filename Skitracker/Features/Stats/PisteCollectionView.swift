import SwiftUI

/// „Ischgl komplett“: Fortschritt je Farbe, Abzeichen und alle nummerierten Pisten mit Haken.
struct PisteCollectionView: View {
    let collection: PisteCollection
    let records: RecordBook

    var body: some View {
        List {
            Section {
                VStack(spacing: 14) {
                    ZStack {
                        ProgressRing(progress: collection.progress, lineWidth: 12)
                        VStack(spacing: 0) {
                            Text("\(Int((collection.progress * 100).rounded())) %").font(.title.bold()).monospacedDigit()
                            Text("\(collection.drivenCount) von \(collection.items.count)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 140, height: 140)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("collection.progress")
                    HStack(spacing: 18) {
                        ForEach(PisteCollection.Level.allCases, id: \.self) { level in
                            let items = collection.items(level)
                            if !items.isEmpty {
                                VStack(spacing: 2) {
                                    Circle().fill(level.color).frame(width: 10, height: 10)
                                    Text("\(items.filter(\.driven).count)/\(items.count)").font(.caption.monospacedDigit())
                                    Text(level.title).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            Section("Abzeichen") {
                ForEach(collection.badges) { BadgeRow(badge: $0) }
            }
            ForEach(PisteCollection.Level.allCases, id: \.self) { level in
                let items = collection.items(level)
                if !items.isEmpty {
                    Section("\(level.title) – \(items.filter(\.driven).count) von \(items.count)") {
                        ForEach(items) { item in
                            PisteItemRow(item: item, best: records.pistes[item.key])
                        }
                    }
                }
            }
            let other = collection.items.filter { $0.level == nil }
            if !other.isEmpty {
                Section("Ohne Schwierigkeit") {
                    ForEach(other) { PisteItemRow(item: $0, best: records.pistes[$0.key]) }
                }
            }
        }
        .navigationTitle("Pisten-Sammlung")
    }
}

private struct BadgeRow: View {
    let badge: PisteCollection.Badge

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: badge.systemImage)
                .font(.title3)
                .foregroundStyle(badge.achieved ? .yellow : .secondary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(badge.achieved ? Color.orange.opacity(0.25) : Color.secondary.opacity(0.12)))
            VStack(alignment: .leading, spacing: 3) {
                Text(badge.title).font(.subheadline.weight(.semibold))
                    .foregroundStyle(badge.achieved ? .primary : .secondary)
                Text(badge.detail).font(.caption).foregroundStyle(.secondary)
                if let p = badge.progress, !badge.achieved {
                    ProgressView(value: p).tint(.orange)
                }
            }
            Spacer()
            if badge.achieved { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("badge.\(badge.id)")
    }
}

private struct PisteItemRow: View {
    let item: PisteCollection.Item
    let best: RecordBook.PisteBest?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.driven ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(item.driven ? item.difficulty.mapColor : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).foregroundStyle(item.driven ? .primary : .secondary)
                if let best, item.driven {
                    Text(bestText(best)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            Spacer()
            if item.driven { Text("\(item.count)×").monospacedDigit().foregroundStyle(.secondary) }
        }
    }

    private func bestText(_ b: RecordBook.PisteBest) -> String {
        var parts = ["max \(Format.speed(b.topSpeed))"]
        if let avg = b.bestAverage { parts.append("bestes Ø \(Format.speed(avg))") }
        return parts.joined(separator: " · ")
    }
}

/// Fortschrittsring.
struct ProgressRing: View {
    let progress: Double
    var lineWidth: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(AngularGradient(colors: [.blue, .red, .black, .blue], center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

extension PisteCollection.Level {
    var title: String {
        switch self {
        case .blue: "Blau"
        case .red: "Rot"
        case .black: "Schwarz"
        case .route: "Skirouten"
        }
    }

    var color: Color {
        switch self {
        case .blue: PisteDifficulty.easy.mapColor
        case .red: PisteDifficulty.intermediate.mapColor
        case .black: .primary   // Schwarz wäre im Dunkelmodus unsichtbar
        case .route: PisteDifficulty.freeride.mapColor
        }
    }
}
