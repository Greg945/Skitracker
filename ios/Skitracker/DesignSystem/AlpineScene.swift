import SwiftUI

/// Gezeichnete Winterlandschaft: Himmel, Wolken, ferne Kette, zwei Gipfel mit Schnee und
/// Lavendel-Schatten, Schneehügel und Tannen. Optional eine Piste (blau) und ein Lift (rosa) am Hang.
/// Ein einziger `Canvas`, statisch, kein Blur: billig zu zeichnen, schont den Akku.
/// Unten blendet die Szene in `Theme.page` über, damit Inhalt darunter nahtlos anschließt.
struct AlpineScene: View {
    /// Piste und Lift am Hang einzeichnen.
    var showRun = false
    /// Unten in die Seitenfarbe ausblenden.
    var fadeToPage = true
    /// Gipfel nach rechts rücken, damit links ruhiger Himmel für eine Überschrift bleibt.
    var peaksTrailing = false

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: w * x, y: h * y) }
            func poly(_ pts: [(Double, Double)]) -> Path {
                var path = Path()
                path.addLines(pts.map { p($0.0, $0.1) })
                path.closeSubpath()
                return path
            }

            // Himmel
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(stops: [.init(color: Theme.skyHigh, location: 0),
                                                            .init(color: Theme.skyLow, location: 0.5),
                                                            .init(color: Theme.haze, location: 0.72)]),
                                           startPoint: .zero, endPoint: p(0, 1)))

            // Sonne in Mint mit Tinte-Rand
            let sun = CGRect(x: w * 0.74, y: h * 0.06, width: w * 0.16, height: w * 0.16)
            ctx.fill(Path(ellipseIn: sun), with: .color(Theme.sun))
            ctx.stroke(Path(ellipseIn: sun), with: .color(Theme.ink), lineWidth: 2)
            for k in 0..<8 {
                let a = Double(k) * .pi / 4
                let c = CGPoint(x: sun.midX, y: sun.midY), r0 = sun.width * 0.62, r1 = sun.width * 0.8
                var ray = Path()
                ray.move(to: CGPoint(x: c.x + cos(a) * r0, y: c.y + sin(a) * r0))
                ray.addLine(to: CGPoint(x: c.x + cos(a) * r1, y: c.y + sin(a) * r1))
                ctx.stroke(ray, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }

            // Wolken
            for (cx, cy, s) in [(0.16, 0.16, 1.0), (0.82, 0.10, 0.8), (0.66, 0.30, 0.55)] {
                let unit = w * 0.07 * s
                var cloud = Path()
                cloud.addRoundedRect(in: CGRect(x: w * cx - unit * 1.6, y: h * cy, width: unit * 3.2, height: unit * 0.8),
                                     cornerSize: CGSize(width: unit * 0.4, height: unit * 0.4))
                cloud.addEllipse(in: CGRect(x: w * cx - unit * 1.0, y: h * cy - unit * 0.55, width: unit * 1.3, height: unit * 1.3))
                cloud.addEllipse(in: CGRect(x: w * cx - unit * 0.1, y: h * cy - unit * 0.85, width: unit * 1.5, height: unit * 1.5))
                ctx.fill(cloud, with: .color(.white))
            }

            // Ferne Kette
            ctx.fill(poly([(0, 0.60), (0.10, 0.47), (0.19, 0.55), (0.30, 0.40), (0.42, 0.54), (0.50, 0.48),
                           (0.70, 0.56), (0.80, 0.44), (0.90, 0.52), (1, 0.45), (1, 1), (0, 1)]),
                     with: .color(Theme.farRange))

            // Gipfel und Piste optional nach rechts gerückt (eigener Kontext mit Verschiebung)
            let outer = ctx
            var ctx = ctx
            if peaksTrailing {
                ctx.translateBy(x: w * 0.34, y: h * 0.06)
                ctx.scaleBy(x: 0.7, y: 0.92)
            }

            // Gipfel: Sonnenseite Schnee, Schattenseite Lavendel → Blau, dazu Rinnen im Schnee.
            func peak(top: (Double, Double), left: Double, right: Double, base: Double) {
                let mid = top.0 + (right - left) * 0.04
                ctx.fill(poly([(left, base), top, (mid, base)]), with: .color(Theme.snow))
                ctx.fill(poly([top, (right, base), (mid, base)]),
                         with: .linearGradient(Gradient(colors: [Theme.rockLight, Theme.rock, Theme.rockDark]),
                                               startPoint: p(top.0, top.1), endPoint: p(right, base)))
                ctx.stroke(poly([(left, base), top, (right, base)]), with: .color(Theme.ink),
                           style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                // Schneefelder auf der Schattenseite
                let span = right - top.0, height = base - top.1
                ctx.fill(poly([top, (top.0 + span * 0.22, top.1 + height * 0.30), (top.0 + span * 0.12, top.1 + height * 0.27),
                               (top.0 + span * 0.08, top.1 + height * 0.42), (mid, top.1 + height * 0.30)]),
                         with: .color(Theme.snowShade))
                // Rinnen auf der Sonnenseite
                for (f, len) in [(0.35, 0.30), (0.6, 0.22)] {
                    let x0 = top.0 - (top.0 - left) * f * 0.5, y0 = top.1 + height * f * 0.5
                    ctx.fill(poly([(x0, y0), (x0 - span * 0.05, y0 + height * len), (x0 + span * 0.015, y0 + height * len * 0.8)]),
                             with: .color(Theme.snowShade.opacity(0.9)))
                }
            }
            peak(top: (0.25, 0.33), left: 0.02, right: 0.46, base: 0.72)
            peak(top: (0.60, 0.13), left: 0.30, right: 0.92, base: 0.74)

            if showRun {
                // Piste in Serpentinen vom Gipfel ins Tal, daneben eine gestrichelte Variante
                var run = Path()
                run.move(to: p(0.60, 0.24))
                run.addCurve(to: p(0.50, 0.45), control1: p(0.58, 0.32), control2: p(0.44, 0.38))
                run.addCurve(to: p(0.60, 0.62), control1: p(0.56, 0.52), control2: p(0.66, 0.55))
                run.addCurve(to: p(0.48, 0.90), control1: p(0.54, 0.70), control2: p(0.42, 0.80))
                ctx.stroke(run, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                ctx.stroke(run, with: .color(Theme.marker), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                var alt = Path()
                alt.move(to: p(0.66, 0.36))
                alt.addCurve(to: p(0.72, 0.62), control1: p(0.74, 0.44), control2: p(0.64, 0.54))
                alt.addCurve(to: p(0.66, 0.88), control1: p(0.78, 0.70), control2: p(0.70, 0.80))
                ctx.stroke(alt, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [3, 6]))
                // Lift mit Stützen
                let a = p(0.30, 0.86), b = p(0.57, 0.30)
                var cable = Path(); cable.move(to: a); cable.addLine(to: b)
                ctx.stroke(cable, with: .color(Theme.lift), lineWidth: 2)
                for t in stride(from: 0.15, through: 0.85, by: 0.23) {
                    let x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t
                    var pole = Path(); pole.move(to: CGPoint(x: x, y: y)); pole.addLine(to: CGPoint(x: x, y: y + h * 0.05))
                    ctx.stroke(pole, with: .color(Theme.textSecondary), lineWidth: 1.5)
                }
                for (pt, color) in [(a, Theme.marker), (b, Theme.marker), (p(0.60, 0.24), Theme.cobalt)] {
                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 5, y: pt.y - 5, width: 10, height: 10)), with: .color(color))
                    ctx.stroke(Path(ellipseIn: CGRect(x: pt.x - 5, y: pt.y - 5, width: 10, height: 10)), with: .color(Theme.ink), lineWidth: 2)
                }
            }

            ctx = outer

            // Schneehügel vorne mit Lavendel-Kante
            var shade = Path()
            shade.move(to: p(0, 0.76))
            shade.addQuadCurve(to: p(0.55, 0.74), control: p(0.25, 0.66))
            shade.addQuadCurve(to: p(1, 0.78), control: p(0.80, 0.70))
            shade.addLine(to: p(1, 1)); shade.addLine(to: p(0, 1)); shade.closeSubpath()
            ctx.fill(shade, with: .color(Theme.snowShade))
            ctx.stroke(shade, with: .color(Theme.ink), lineWidth: 2)
            var hill = Path()
            hill.move(to: p(0, 0.80))
            hill.addQuadCurve(to: p(0.55, 0.78), control: p(0.25, 0.70))
            hill.addQuadCurve(to: p(1, 0.82), control: p(0.80, 0.74))
            hill.addLine(to: p(1, 1)); hill.addLine(to: p(0, 1)); hill.closeSubpath()
            ctx.fill(hill, with: .color(Theme.snow))

            // Tannen: drei Stufen, linke Hälfte heller
            func tree(_ x: Double, _ base: Double, _ s: Double) {
                let th = h * 0.15 * s, tw = th * 0.62
                let bx = w * x, by = h * base
                for i in 0..<3 {
                    let top = by - th * (1 - Double(i) * 0.28) - th * 0.05
                    let bottom = by - th * Double(2 - i) * 0.22
                    let half = tw / 2 * (1 - Double(2 - i) * 0.18)
                    var dark = Path()
                    dark.addLines([CGPoint(x: bx, y: top), CGPoint(x: bx + half, y: bottom), CGPoint(x: bx, y: bottom)])
                    ctx.fill(dark, with: .color(Theme.pine))
                    var light = Path()
                    light.addLines([CGPoint(x: bx, y: top), CGPoint(x: bx - half, y: bottom), CGPoint(x: bx, y: bottom)])
                    ctx.fill(light, with: .color(Theme.pineLight))
                }
                var trunk = Path()
                trunk.addRect(CGRect(x: bx - tw * 0.05, y: by - th * 0.04, width: tw * 0.1, height: th * 0.08))
                ctx.fill(trunk, with: .color(Theme.pine))
            }
            for (x, base, s) in [(0.05, 0.84, 1.0), (0.12, 0.80, 0.75), (0.17, 0.86, 0.9),
                                 (0.86, 0.86, 1.05), (0.93, 0.82, 0.8), (0.79, 0.83, 0.6)] {
                tree(x, base, s)
            }

            if fadeToPage {
                ctx.fill(Path(CGRect(x: 0, y: h * 0.86, width: w, height: h * 0.14)),
                         with: .linearGradient(Gradient(colors: [Theme.page.opacity(0), Theme.page]),
                                               startPoint: p(0, 0.86), endPoint: p(0, 1)))
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    VStack(spacing: 0) {
        AlpineScene(showRun: true).frame(height: 420)
        AlpineScene().frame(height: 260)
    }
    .ignoresSafeArea()
    .background(Theme.page)
}
