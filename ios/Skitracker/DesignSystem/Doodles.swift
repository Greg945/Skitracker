import SwiftUI

// MARK: - Doodles: kleine handgezeichnete Skizzen im Stil eines Skizzenbuchs
//
// Tinte-Striche mit runden Enden, leicht schief, dahinter optional ein Marker-Klecks.
// Jeder Haupt-Tab bekommt sein eigenes Motiv neben der Überschrift, leere Zustände und Anmerkungen nutzen sie auch.
// Alles in einem `Canvas` je Doodle, statisch, billig zu zeichnen.

enum DoodleKind: CaseIterable {
    case snowflake, gondola, peakFlag, sun, star, skis, goggles, snowman, squiggle
}

struct Doodle: View {
    let kind: DoodleKind
    var size: CGFloat = 44
    var ink: Color = Theme.ink
    /// Farbiger Klecks hinter der Zeichnung (wie mit dem Textmarker ausgemalt); `nil` = ohne.
    var blob: Color? = Theme.marker
    var tilt: Double = -6

    var body: some View {
        Canvas { ctx, s in
            let w = s.width, h = s.height
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: w * x, y: h * y) }
            let line = StrokeStyle(lineWidth: max(1.6, w * 0.05), lineCap: .round, lineJoin: .round)
            func stroke(_ path: Path) { ctx.stroke(path, with: .color(ink), style: line) }

            if let blob {
                // Unrunder Klecks, leicht versetzt: wirkt ausgemalt, nicht ausgefüllt.
                var b = Path()
                let c = p(0.54, 0.56)
                for k in 0...40 {
                    let t = Double(k) / 40 * 2 * .pi
                    let r = 0.34 + 0.04 * sin(t * 3 + 1) + 0.03 * cos(t * 5)
                    let pt = CGPoint(x: c.x + cos(t) * w * r, y: c.y + sin(t) * h * r * 0.9)
                    k == 0 ? b.move(to: pt) : b.addLine(to: pt)
                }
                ctx.fill(b, with: .color(blob))
            }

            switch kind {
            case .snowflake:
                let c = p(0.5, 0.5)
                for k in 0..<6 {
                    let a = Double(k) * .pi / 3 + 0.1
                    var arm = Path()
                    let end = CGPoint(x: c.x + cos(a) * w * 0.42, y: c.y + sin(a) * h * 0.42)
                    arm.move(to: c); arm.addLine(to: end)
                    let mid = CGPoint(x: c.x + cos(a) * w * 0.27, y: c.y + sin(a) * h * 0.27)
                    for side in [-1.0, 1.0] {
                        arm.move(to: mid)
                        arm.addLine(to: CGPoint(x: mid.x + cos(a + side * 0.8) * w * 0.12, y: mid.y + sin(a + side * 0.8) * h * 0.12))
                    }
                    stroke(arm)
                }
            case .gondola:
                var cable = Path(); cable.move(to: p(0.02, 0.16)); cable.addLine(to: p(0.98, 0.04)); stroke(cable)
                var hanger = Path(); hanger.move(to: p(0.5, 0.11)); hanger.addLine(to: p(0.5, 0.32)); stroke(hanger)
                let cabin = Path(roundedRect: CGRect(x: w * 0.24, y: h * 0.32, width: w * 0.52, height: h * 0.5), cornerRadius: w * 0.08)
                ctx.fill(cabin, with: .color(Theme.cobalt))
                stroke(cabin)
                for x in [0.3, 0.52] {
                    stroke(Path(roundedRect: CGRect(x: w * x, y: h * 0.4, width: w * 0.17, height: h * 0.18), cornerRadius: 2))
                }
            case .peakFlag:
                var peak = Path()
                peak.move(to: p(0.04, 0.92)); peak.addLine(to: p(0.42, 0.3)); peak.addLine(to: p(0.56, 0.5))
                peak.addLine(to: p(0.68, 0.38)); peak.addLine(to: p(0.96, 0.92))
                stroke(peak)
                var snow = Path()
                snow.move(to: p(0.32, 0.46)); snow.addLine(to: p(0.42, 0.3)); snow.addLine(to: p(0.5, 0.42))
                snow.addLine(to: p(0.44, 0.48)); snow.addLine(to: p(0.38, 0.44)); snow.closeSubpath()
                ctx.fill(snow, with: .color(.white)); stroke(snow)
                var pole = Path(); pole.move(to: p(0.42, 0.3)); pole.addLine(to: p(0.42, 0.04)); stroke(pole)
                var flag = Path()
                flag.move(to: p(0.42, 0.05)); flag.addLine(to: p(0.66, 0.11)); flag.addLine(to: p(0.42, 0.18)); flag.closeSubpath()
                ctx.fill(flag, with: .color(Theme.cobalt)); stroke(flag)
            case .sun:
                let c = p(0.5, 0.5)
                let disc = Path(ellipseIn: CGRect(x: c.x - w * 0.2, y: c.y - h * 0.2, width: w * 0.4, height: h * 0.4))
                ctx.fill(disc, with: .color(Theme.cobalt)); stroke(disc)
                for k in 0..<8 {
                    let a = Double(k) * .pi / 4 + 0.2
                    var ray = Path()
                    ray.move(to: CGPoint(x: c.x + cos(a) * w * 0.3, y: c.y + sin(a) * h * 0.3))
                    ray.addLine(to: CGPoint(x: c.x + cos(a) * w * (k.isMultiple(of: 2) ? 0.46 : 0.4), y: c.y + sin(a) * h * (k.isMultiple(of: 2) ? 0.46 : 0.4)))
                    stroke(ray)
                }
            case .star:
                var star = Path()
                for k in 0...10 {
                    let a = Double(k) * .pi / 5 - .pi / 2
                    let r = k.isMultiple(of: 2) ? 0.44 : 0.2
                    let pt = p(0.5 + cos(a) * r, 0.52 + sin(a) * r)
                    k == 0 ? star.move(to: pt) : star.addLine(to: pt)
                }
                ctx.fill(star, with: .color(Theme.cobalt)); stroke(star)
                var spark = Path()
                spark.move(to: p(0.86, 0.08)); spark.addLine(to: p(0.94, 0.0))
                spark.move(to: p(0.92, 0.2)); spark.addLine(to: p(1.0, 0.18))
                stroke(spark)
            case .skis:
                for (a, b, c) in [((0.14, 0.9), (0.8, 0.08), Theme.cobalt), ((0.86, 0.9), (0.2, 0.08), Theme.violet)] {
                    var ski = Path(); ski.move(to: p(a.0, a.1)); ski.addLine(to: p(b.0, b.1))
                    ctx.stroke(ski, with: .color(ink), style: StrokeStyle(lineWidth: max(4, w * 0.13), lineCap: .round))
                    ctx.stroke(ski, with: .color(c), style: StrokeStyle(lineWidth: max(2, w * 0.07), lineCap: .round))
                }
            case .goggles:
                var strap = Path(); strap.move(to: p(0.0, 0.5)); strap.addQuadCurve(to: p(1.0, 0.5), control: p(0.5, 0.36)); stroke(strap)
                let lens = Path(roundedRect: CGRect(x: w * 0.12, y: h * 0.32, width: w * 0.76, height: h * 0.38), cornerRadius: h * 0.17)
                ctx.fill(lens, with: .linearGradient(Gradient(colors: [Theme.cobalt, Theme.violet]), startPoint: p(0.2, 0.3), endPoint: p(0.8, 0.7)))
                stroke(lens)
                var glint = Path(); glint.move(to: p(0.24, 0.44)); glint.addLine(to: p(0.34, 0.4))
                ctx.stroke(glint, with: .color(.white), style: line)
            case .snowman:
                let lower = Path(ellipseIn: CGRect(x: w * 0.22, y: h * 0.46, width: w * 0.56, height: h * 0.5))
                let upper = Path(ellipseIn: CGRect(x: w * 0.32, y: h * 0.14, width: w * 0.36, height: h * 0.36))
                ctx.fill(lower, with: .color(.white)); stroke(lower)
                ctx.fill(upper, with: .color(.white)); stroke(upper)
                var nose = Path(); nose.move(to: p(0.52, 0.32)); nose.addLine(to: p(0.68, 0.35)); nose.addLine(to: p(0.52, 0.37)); nose.closeSubpath()
                ctx.fill(nose, with: .color(Theme.cobalt))
                for (x, y) in [(0.44, 0.27), (0.56, 0.26), (0.5, 0.62), (0.5, 0.76)] {
                    ctx.fill(Path(ellipseIn: CGRect(x: w * x - 1.6, y: h * y - 1.6, width: 3.2, height: 3.2)), with: .color(ink))
                }
                var hat = Path(); hat.move(to: p(0.3, 0.16)); hat.addLine(to: p(0.7, 0.13)); stroke(hat)
                stroke(Path(roundedRect: CGRect(x: w * 0.38, y: h * 0.0, width: w * 0.24, height: h * 0.14), cornerRadius: 2))
            case .squiggle:
                var sq = Path()
                sq.move(to: p(0.02, 0.6))
                for k in 0..<4 {
                    let x0 = 0.02 + Double(k) * 0.24
                    sq.addQuadCurve(to: p(x0 + 0.12, 0.4), control: p(x0 + 0.04, 0.2))
                    sq.addQuadCurve(to: p(x0 + 0.24, 0.6), control: p(x0 + 0.2, 0.85))
                }
                ctx.stroke(sq, with: .color(Theme.cobalt), style: StrokeStyle(lineWidth: max(2.4, w * 0.04), lineCap: .round))
            }
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(tilt))
        .accessibilityHidden(true)
    }
}

/// Handgezogener Marker-Strich unter einem Text (leicht schief, ungleich dick). Erkennungszeichen der App.
struct MarkerStroke: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.15))
        p.addCurve(to: CGPoint(x: rect.maxX, y: rect.midY - rect.height * 0.1),
                   control1: CGPoint(x: rect.width * 0.35, y: rect.minY),
                   control2: CGPoint(x: rect.width * 0.7, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - 2, y: rect.maxY - rect.height * 0.15))
        p.addCurve(to: CGPoint(x: rect.minX + 3, y: rect.maxY),
                   control1: CGPoint(x: rect.width * 0.65, y: rect.maxY + rect.height * 0.2),
                   control2: CGPoint(x: rect.width * 0.3, y: rect.midY))
        p.closeSubpath()
        return p
    }
}

/// Leerer Zustand im Skizzenbuch-Stil: Doodle, kurze Überschrift, eine Zeile Erklärung, optional eine Aktion.
struct DoodleEmptyState<Action: View>: View {
    let doodle: DoodleKind
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var blob: Color = Theme.marker
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: Spacing.m) {
            Doodle(kind: doodle, size: 88, blob: blob)
            Text(title).appText(.title).foregroundStyle(Theme.textPrimary).multilineTextAlignment(.center)
            Text(message).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            action
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.xl)
    }
}

extension DoodleEmptyState where Action == EmptyView {
    init(doodle: DoodleKind, title: LocalizedStringKey, message: LocalizedStringKey, blob: Color = Theme.marker) {
        self.init(doodle: doodle, title: title, message: message, blob: blob) { EmptyView() }
    }
}

#Preview {
    VStack(spacing: Spacing.l) {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: Spacing.l) {
            ForEach(Array(DoodleKind.allCases.enumerated()), id: \.offset) { i, kind in
                Doodle(kind: kind, size: 72, blob: [Theme.marker, Theme.violetSoft, Theme.cobaltSoft][i % 3])
            }
        }
        Text("Skizzenbuch").appText(.display)
            .background(alignment: .bottom) { MarkerStroke().fill(Theme.marker).frame(height: 14) }
        DoodleEmptyState(doodle: .snowman, title: "Noch keine Freunde", message: "Importiere eine Crew-Karte")
    }
    .padding()
    .background(Theme.page)
}
