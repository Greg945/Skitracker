import SwiftUI

// MARK: - Abzeichen

/// Abzeichen als Medaillen auf dunklem Grund (Bronze/Silber/Gold nach Fortschritt), wie ein Trophäenschrank.
/// Zählen über alle Winter.
struct BadgesSection: View {
    let collection: PisteCollection?
    let technique: TechniqueTotals?
    let totals: SeasonTotals?

    struct Medal: Identifiable {
        var id: String
        var title: String
        var detail: String
        var systemImage: String
        /// 0…1
        var progress: Double
        var tier: Int { progress >= 1 ? 3 : progress >= 0.5 ? 2 : progress > 0 ? 1 : 0 }
    }

    private var medals: [Medal] {
        var out: [Medal] = (collection?.badges ?? []).map {
            Medal(id: $0.id, title: $0.title, detail: $0.detail, systemImage: $0.systemImage,
                  progress: $0.achieved ? 1 : ($0.progress ?? 0))
        }
        let speed = (totals?.records.entry(.topSpeed)?.value ?? 0) * 3.6
        out.append(Medal(id: "speed", title: String(localized: "Tempoteufel"), detail: String(localized: "100 km/h erreichen"),
                         systemImage: "bolt.fill", progress: min(1, speed / 100)))
        let air = technique?.longestJump?.value ?? 0
        out.append(Medal(id: "hang", title: String(localized: "Flugzeit"), detail: String(localized: "1,0 s in der Luft"),
                         systemImage: "airplane", progress: min(1, air / 1.0)))
        let turns = technique?.days.map(\.turns).max() ?? 0
        out.append(Medal(id: "carve", title: String(localized: "Carving-Maschine"), detail: String(localized: "300 Schwünge an einem Tag"),
                         systemImage: "point.topleft.down.to.point.bottomright.curvepath", progress: min(1, Double(turns) / 300)))
        return out
    }

    @State private var showsAll = false

    var body: some View {
        // Fast geschafft zuerst: Das motiviert, der Rest steht hinter „Alle zeigen“.
        let medals = medals.sorted { ($0.progress >= 1 ? 1 : 0, -$0.progress) < ($1.progress >= 1 ? 1 : 0, -$1.progress) }
        let shown = showsAll ? medals : Array(medals.prefix(4))
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("Abzeichen").appText(.title).foregroundStyle(.white)
                Spacer()
                Text("\(medals.filter { $0.tier == 3 }.count) von \(medals.count) in Gold")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.marker)
            }
            TileLayout(columns: 2, spacing: Spacing.m) {
                ForEach(shown) { MedalTile(medal: $0) }
            }
            if medals.count > shown.count || showsAll {
                Button { withAnimation(Motion.enter) { showsAll.toggle() } } label: {
                    Text(showsAll ? "Weniger zeigen" : "Alle \(medals.count) zeigen")
                        .font(.subheadline.weight(.bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("badges.all")
            }
        }
        .card(fill: Theme.ink)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("badges.cabinet")
    }
}

private struct MedalTile: View {
    let medal: BadgesSection.Medal
    @State private var flipped = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tierColor: Color {
        switch medal.tier {
        case 3: Color(hex: 0xE8B931)
        case 2: Color(hex: 0xC9CED6)
        case 1: Color(hex: 0xC27C4A)
        default: Color(hex: 0x3B342C)
        }
    }

    var body: some View {
        Button { withAnimation(Motion.bouncy) { flipped.toggle() } } label: {
            VStack(spacing: Spacing.s) {
                ZStack {
                    MedalShape(sides: medal.id.count % 3 + 5)
                        .fill(tierColor)
                        .overlay(MedalShape(sides: medal.id.count % 3 + 5).stroke(.white.opacity(0.85), lineWidth: 2))
                        .frame(width: 64, height: 64)
                    Image(systemName: medal.systemImage)
                        .font(.system(size: 24, weight: .heavy))
                        .foregroundStyle(medal.tier == 0 ? .white.opacity(0.4) : Theme.ink)
                }
                .rotation3DEffect(.degrees(flipped && !reduceMotion ? 360 : 0), axis: (x: 0, y: 1, z: 0))
                Text(medal.title)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                if flipped || medal.tier < 3 {
                    ProgressView(value: medal.progress)
                        .tint(medal.tier == 3 ? Theme.marker : Theme.cobalt)
                    Text(medal.detail)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(Spacing.m)
            .background(RoundedRectangle(cornerRadius: Radius.m, style: .continuous).fill(.white.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 1)))
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.impact(weight: .medium), trigger: flipped)
        .accessibilityElement(children: .combine)
    }
}

/// Vieleckige Medaille (Fünf-, Sechs- oder Siebeneck).
private struct MedalShape: Shape {
    let sides: Int

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY), r = min(rect.width, rect.height) / 2
        for k in 0..<sides {
            let a = Double(k) / Double(sides) * 2 * .pi - .pi / 2
            let pt = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
            k == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}

#Preview {
    PageScroll { BadgesSection(collection: nil, technique: nil, totals: nil) }
        .environment(AppEnvironment.preview)
}
