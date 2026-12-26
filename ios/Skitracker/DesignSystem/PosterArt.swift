import SwiftUI

// MARK: - Die gezeichneten Plakate
//
// Alles besteht aus flachen Flächen in den Plakatfarben, ohne Verlauf, Kontur und Weichzeichner: billig zu zeichnen.
// Formen stehen als SVG-Pfade da (wie im Entwurf) und werden einmal eingelesen.

extension Path {
    /// Liest M L H V Q C Z, groß = absolut, klein = relativ. Reicht für die Plakate.
    init(svg: String) {
        self.init()
        var numbers: [CGFloat] = [], command: Character = " ", current = CGPoint.zero, start = CGPoint.zero, token = ""
        func flushToken() { if let v = Double(token) { numbers.append(v) }; token = "" }
        func run(_ path: inout Path) {
            defer { numbers = [] }
            let relative = command.isLowercase, base = relative ? current : .zero
            func point(_ i: Int, _ b: CGPoint) -> CGPoint { CGPoint(x: b.x + numbers[i], y: b.y + numbers[i + 1]) }
            switch command.uppercased() {
            case "M":
                guard numbers.count >= 2 else { return }
                current = point(0, base); start = current; path.move(to: current)
                for i in stride(from: 2, to: numbers.count - 1, by: 2) { current = point(i, relative ? current : .zero); path.addLine(to: current) }
            case "L": for i in stride(from: 0, to: numbers.count - 1, by: 2) { current = point(i, relative ? current : .zero); path.addLine(to: current) }
            case "H": for v in numbers { current.x = v + (relative ? current.x : 0); path.addLine(to: current) }
            case "V": for v in numbers { current.y = v + (relative ? current.y : 0); path.addLine(to: current) }
            case "Q": for i in stride(from: 0, to: numbers.count - 3, by: 4) {
                let b = relative ? current : .zero, c = point(i, b); current = point(i + 2, b); path.addQuadCurve(to: current, control: c) }
            case "C": for i in stride(from: 0, to: numbers.count - 5, by: 6) {
                let b = relative ? current : .zero, c1 = point(i, b), c2 = point(i + 2, b)
                current = point(i + 4, b); path.addCurve(to: current, control1: c1, control2: c2) }
            case "Z": path.closeSubpath(); current = start
            default: break
            }
        }
        for ch in svg {
            if ch.isLetter { flushToken(); run(&self); command = ch }
            else if ch == " " || ch == "," { flushToken() }
            else if ch == "-" { flushToken(); token = "-" }
            else { token.append(ch) }
        }
        flushToken(); run(&self)
    }
}

enum PosterArt {
    // Berg (390 breit, Gipfel bei 206/248, Fuß bei 600)
    static let peakLight = Path(svg: "M-20 560L70 404L112 436L206 248L262 344L288 326L420 520V620H-20Z")
    static let peakShade = Path(svg: "M206 248L262 344L288 326L420 520V620H214L238 470L196 420L222 344Z")
    static let peakSmallShade = Path(svg: "M70 404L112 436L96 520L60 560L74 470Z")
    static let peakFar = Path(svg: "M262 344L288 326L420 520V560L330 470Z")
    // Berg im Gondelbild (Gipfel bei 250/176)
    static let cliffLight = Path(svg: "M-10 640V470L70 380L110 412L250 176L318 300L346 282L410 380V640Z")
    static let cliffShade = Path(svg: "M250 176L318 300L346 282L410 380V640H226L276 500L232 430L262 320Z")
    static let cliffFar = Path(svg: "M318 300L346 282L410 380V470L362 396Z")

    // Felskanten auf der Sonnenseite
    static let peakRidges = Path(svg: "M206 248L188 330L168 352L176 392L150 440L160 372L178 322ZM112 436L128 420L122 470L104 520Z")
    static let cliffRidges = Path(svg: "M250 176L226 262L200 292L208 340L170 402L184 326L206 272ZM110 412L128 398L120 460L98 520Z")

    private static let firPath = Path(svg: "M0 -60L16 -32H8L24 -8H12L30 20H5V32H-5V20H-30L-12 -8H-24L-8 -32H-16Z")
    private static let skiShadow = Path(svg: "M26 6L60 420H-34L-26 60Q-26 -60 0 -84Q28 -60 26 6Z")
    private static let skiBody = Path(svg: "M-27 70Q-28 -56 0 -84Q28 -56 27 70L46 460H-46Z")
    private static let skiDark = Path(svg: "M0 -84Q28 -56 27 70L46 460H4L3 60Z")
    private static let skiStripe = Path(svg: "M-8 60Q-8 -30 0 -52Q8 -30 8 60L13 460H-13Z")
    private static let skiTip = Path(svg: "M-27 40Q-26 -46 0 -84Q26 -46 27 40Q0 6 -27 40Z")
    private static let cabin = Path(svg: "M-74 82Q-74 70 -62 70H70Q82 70 82 82V186Q82 206 62 206H-54Q-74 206 -74 186Z")
    private static let cabinLower = Path(svg: "M-74 158H82V186Q82 206 62 206H-54Q-74 206 -74 186Z")
    private static let cabinGrip = Path(svg: "M-22 -6L22 2L16 16L-16 10Z")
    private static let cabinGlass = Path(svg: "M-60 86H-16V140H-60ZM-8 86H36V140H-8ZM44 86H70V140H44Z")
    private static let cabinGlint = Path(svg: "M-60 140L-34 86H-16L-42 140ZM-8 140L18 86H30L4 140Z")

    static func fir(_ ctx: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ color: Color = Theme.fir) {
        ctx.fill(firPath.applying(CGAffineTransform(translationX: x, y: y).scaledBy(x: s, y: s)), with: .color(color))
    }

    static func ski(_ ctx: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ s: CGFloat, degrees: Double) {
        let t = CGAffineTransform(translationX: x, y: y).rotated(by: degrees * .pi / 180).scaledBy(x: s, y: s)
        ctx.fill(skiShadow.applying(t.translatedBy(x: 26, y: 14)), with: .color(Theme.cobaltDeep.opacity(0.28)))
        ctx.fill(skiBody.applying(t), with: .color(Theme.red))
        ctx.fill(skiDark.applying(t), with: .color(Theme.redDeep))
        ctx.fill(skiStripe.applying(t), with: .color(Theme.paper))
        ctx.fill(skiTip.applying(t), with: .color(Theme.night))
    }

    /// Kabine, `x`/`y` am Seil.
    static func gondola(_ ctx: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ s: CGFloat) {
        let t = CGAffineTransform(translationX: x, y: y).scaledBy(x: s, y: s)
        var arm = Path(); arm.move(to: CGPoint(x: 0, y: 8).applying(t)); arm.addLine(to: CGPoint(x: 6, y: 78).applying(t))
        ctx.stroke(arm, with: .color(Theme.night), lineWidth: 9 * s)
        ctx.fill(cabinGrip.applying(t), with: .color(Theme.night))
        ctx.fill(cabin.applying(t), with: .color(Theme.night))
        ctx.fill(cabinLower.applying(t), with: .color(Theme.red))
        ctx.fill(Path(CGRect(x: -74, y: 150, width: 156, height: 8)).applying(t), with: .color(Theme.paper))
        ctx.fill(cabinGlass.applying(t), with: .color(Theme.ice))
        ctx.fill(cabinGlint.applying(t), with: .color(Theme.paper))
    }

    /// Hütte mit Schneedach, `x`/`y` unten in der Mitte.
    static func hut(_ ctx: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ s: CGFloat, wall: Color = Theme.night) {
        let t = CGAffineTransform(translationX: x, y: y).scaledBy(x: s, y: s)
        ctx.fill(Path(svg: "M-22 0V-22L0 -40L22 -22V0Z").applying(t), with: .color(wall))
        ctx.stroke(Path(svg: "M-28 -20L0 -44L28 -20").applying(t), with: .color(Theme.paper), lineWidth: 5 * s)
        ctx.fill(Path(CGRect(x: -5, y: -18, width: 10, height: 18)).applying(t), with: .color(Theme.red))
    }

    /// Mondsichel: weißer Kreis, darüber ein Kreis in Himmelsfarbe.
    static func moon(_ ctx: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, sky: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(Theme.paper))
        ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.45, y: y - r * 1.2, width: 2 * r, height: 2 * r)), with: .color(sky))
    }

    static func circle(_ ctx: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(color))
    }
}

// MARK: - Großes Plakat

/// Ein Plakat für den ganzen Bildschirm. Was es zeigt, hängt davon ab, was du gerade tust.
struct PosterScene: View {
    enum Motif: Equatable {
        /// Auf der Piste: Blick über die eigenen Skispitzen.
        case skis
        /// Im Lift oder vor dem Start: Gondel vor dem Gipfel. Anteil der Fahrt 0–1.
        case gondola(Double)
        /// Pause: Hütte im Schnee.
        case hut

        var sky: Color {
            switch self {
            case .skis: Theme.night
            case .gondola: Theme.red
            case .hut: Theme.glacierDeep
            }
        }
    }

    let motif: Motif
    /// So viel bleibt oben frei für die Schrift; erst darunter beginnt der Gipfel.
    var clear: CGFloat = 0

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(motif.sky))
            // Berge füllen immer die Breite; ist wenig Höhe da, werden sie flacher, statt hinter die Schrift zu ragen.
            let sx = size.width / 390, peak: CGFloat = { if case .gondola = motif { 176 } else { 248 } }(), foot: CGFloat = { if case .gondola = motif { 640 } else { 748 } }()
            let sy = min(max((size.height - clear) / (foot - peak), 0.1), sx * 1.15)
            let place = CGAffineTransform(translationX: 0, y: size.height - foot * sy).scaledBy(x: sx, y: sy)
            func fill(_ path: Path, _ color: Color) { ctx.fill(path.applying(place), with: .color(color)) }
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y).applying(place) }
            func firs(_ list: [(CGFloat, CGFloat, CGFloat)]) { for (x, y, s) in list { let p = at(x, y); PosterArt.fir(ctx, p.x, p.y, s * sx * min(max(sy / sx * 1.4, 0.4), 1)) } }
            let k = sx * min(1, max(sy / sx, 0.3))

            switch motif {
            case .skis:
                let sun = at(300, 300)
                PosterArt.circle(ctx, sun.x, sun.y + 6, 96 * k, Theme.red)
                fill(PosterArt.peakLight, Theme.paper); fill(PosterArt.peakRidges, Theme.iceSoft); fill(PosterArt.peakShade, Theme.ice)
                fill(PosterArt.peakSmallShade, Theme.ice); fill(PosterArt.peakFar, Theme.glacier)
                firs([(18, 566, 0.8), (46, 574, 1.05), (352, 540, 0.9), (382, 552, 1.15), (322, 548, 0.62)])
                fill(Path(svg: "M-10 590Q120 520 400 560V860H-10Z"), Theme.paper)
                fill(Path(svg: "M400 560Q300 600 250 700Q225 770 230 860H400Z"), Theme.ice)
                fill(Path(svg: "M-10 640Q90 600 150 612Q90 660 60 860H-10Z"), Theme.iceSoft)
                let a = at(138, 640), b = at(262, 618)
                PosterArt.ski(ctx, a.x, a.y, 0.98 * k, degrees: -7)
                PosterArt.ski(ctx, b.x, b.y, 0.98 * k, degrees: 6)
            case .gondola(let progress):
                fill(PosterArt.cliffLight, Theme.paper); fill(PosterArt.cliffRidges, Theme.iceSoft); fill(PosterArt.cliffShade, Theme.ice); fill(PosterArt.cliffFar, Theme.glacier)
                fill(Path(svg: "M-10 640V560Q160 500 400 600V640Z"), Theme.night)
                firs([(108, 556, 0.42), (132, 555, 0.5), (156, 556, 0.42), (268, 566, 0.45), (292, 572, 0.52), (316, 578, 0.45)])
                firs([(26, 578, 1.1), (70, 568, 0.8), (340, 592, 1), (374, 600, 1.3)])
                // Das Seil steigt nach rechts zum Berg; die Kabine steht dort, wo du gerade bist.
                let from = CGPoint(x: -10 * sx, y: at(0, 330).y), to = CGPoint(x: 400 * sx, y: at(0, 205).y)
                var cable = Path(); cable.move(to: from); cable.addLine(to: to)
                ctx.stroke(cable, with: .color(Theme.night), lineWidth: 5 * sx)
                let t = 0.22 + 0.56 * min(max(progress, 0), 1)
                PosterArt.gondola(ctx, from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t, k * 0.92)
            case .hut:
                let sun = at(84, 330)
                PosterArt.moon(ctx, sun.x, sun.y, 30 * k, sky: motif.sky)
                fill(PosterArt.peakLight, Theme.paper); fill(PosterArt.peakRidges, Theme.iceSoft); fill(PosterArt.peakShade, Theme.ice)
                fill(PosterArt.peakSmallShade, Theme.ice); fill(PosterArt.peakFar, Theme.glacier)
                firs([(18, 566, 0.8), (46, 574, 1.05), (322, 548, 0.62)])
                fill(Path(svg: "M-10 600Q120 540 400 570V860H-10Z"), Theme.paper)
                fill(Path(svg: "M400 610Q300 640 250 740Q240 770 236 860H400Z"), Theme.ice)
                let h = at(205, 668)
                PosterArt.hut(ctx, h.x, h.y, 3 * k)
                firs([(330, 650, 1.7), (366, 680, 2)])
            }
        }
        .accessibilityHidden(true)
    }
}

/// Landschaft für leere Zustände und als Platzhalter der Karte (Name wie in der Vorlage).
struct AlpineScene: View {
    var showRun = false
    var fadeToPage = false
    var peaksTrailing = false

    var body: some View { PosterScene(motif: showRun ? .gondola(0.2) : .hut) }
}

// MARK: - Kleines Plakat je Skitag

/// Jeder Skitag bekommt sein eigenes Plakat: Der Gipfel ist so hoch wie die Höhenmeter des Tages, das Motiv sagt, was ihn besonders macht.
struct DayPoster: View {
    enum Motif: String {
        case hill, skis, gondola, moon, sun, hut, firs
    }

    struct Look: Equatable {
        var motif: Motif
        /// 0–1, gemessen am besten Tag
        var height: Double
        /// Laufende Nummer, für Himmel und Lage des Gipfels
        var index: Int

        var sky: Color {
            let cycle = [Theme.night, Theme.red, Theme.ice, Theme.fir, Theme.glacier]
            switch motif {
            case .hill, .skis: return Theme.night
            case .sun: return Theme.fir
            case .moon: return Theme.glacier
            default: return cycle[index % cycle.count]
            }
        }
    }

    let look: Look

    var body: some View {
        Canvas { ctx, size in
            var ctx = ctx
            ctx.clip(to: Path(CGRect(origin: .zero, size: size)))
            ctx.scaleBy(x: size.width / 120, y: size.width / 120)
            ctx.translateBy(x: 0, y: size.height / (size.width / 120) - 150)   // unten bündig
            let sky = look.sky
            ctx.fill(Path(CGRect(x: 0, y: -200, width: 120, height: 350)), with: .color(sky))
            if look.motif == .sun { PosterArt.circle(ctx, 84, 40, 24, Theme.red) }
            if look.motif == .moon { PosterArt.moon(ctx, 32, 32, 15, sky: sky) }
            let h = 26 + 58 * look.height, x = [70.0, 45, 62, 38, 56, 75, 50][look.index % 7]
            let shade = sky == Theme.ice ? Theme.glacier : Theme.ice
            func poly(_ p: [(Double, Double)]) -> Path { var q = Path(); q.addLines(p.map { CGPoint(x: $0.0, y: $0.1) }); q.closeSubpath(); return q }
            let y = 112 - h
            ctx.fill(poly([(-5, 150), (x - 34, 118 - h * 0.5), (x, y), (x + 20, 112 - h * 0.62), (x + 36, 112 - h * 0.75), (125, 150)]), with: .color(Theme.paper))
            ctx.fill(poly([(x, y), (x + 20, 112 - h * 0.62), (x + 36, 112 - h * 0.75), (125, 150), (x - 6, 150), (x + 8, 112 - h * 0.45)]), with: .color(shade))
            switch look.motif {
            case .hill: ctx.fill(Path(svg: "M-5 128Q50 88 125 132V150H-5Z"), with: .color(Theme.red))
            case .skis:
                PosterArt.ski(ctx, 44, 78, 0.19, degrees: -7); PosterArt.ski(ctx, 78, 74, 0.19, degrees: 6)
            case .gondola:
                var cable = Path(); cable.move(to: CGPoint(x: -5, y: 62)); cable.addLine(to: CGPoint(x: 125, y: 28))
                ctx.stroke(cable, with: .color(sky == Theme.ice ? Theme.night : Theme.paper), lineWidth: 2)
                ctx.fill(Path(CGRect(x: 48.5, y: 47, width: 3, height: 12)), with: .color(sky == Theme.ice ? Theme.night : Theme.paper))
                ctx.fill(Path(roundedRect: CGRect(x: 33, y: 57, width: 34, height: 28), cornerRadius: 5), with: .color(sky == Theme.red ? Theme.night : Theme.red))
                for wx in [38.0, 52] { ctx.fill(Path(CGRect(x: wx, y: 62, width: 10, height: 11)), with: .color(Theme.paper)) }
            case .hut: PosterArt.hut(ctx, 88, 140, 1, wall: sky == Theme.night ? Theme.redDeep : Theme.night)
            case .firs:
                let green = sky == Theme.fir ? Theme.night : Theme.fir
                PosterArt.fir(ctx, 24, 118, 0.9, green); PosterArt.fir(ctx, 98, 126, 0.72, green)
            case .sun, .moon: break
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Motive für Köpfe und leere Zustände

/// Jede Unterseite hat ihr eigenes Motiv im Kopf (Namen wie in der Vorlage).
enum DoodleKind: CaseIterable {
    case snowflake, gondola, peakFlag, sun, star, skis, goggles, snowman, squiggle

    fileprivate var look: DayPoster.Look {
        switch self {
        case .gondola: .init(motif: .gondola, height: 0.7, index: 1)
        case .peakFlag: .init(motif: .firs, height: 1, index: 1)
        case .sun, .star: .init(motif: .sun, height: 0.8, index: 3)
        case .skis: .init(motif: .skis, height: 0.6, index: 5)
        case .goggles, .snowflake: .init(motif: .moon, height: 0.7, index: 4)
        case .snowman: .init(motif: .hut, height: 0.8, index: 1)
        case .squiggle: .init(motif: .hill, height: 0.9, index: 0)
        }
    }

    /// Himmel im Kopf: nur Farben, auf denen auch die schwarze Uhr oben lesbar bleibt.
    var headerSky: Color {
        switch self {
        case .sun, .squiggle, .snowflake: Theme.ice
        case .peakFlag, .snowman, .star, .gondola: Theme.red
        case .skis, .goggles: Theme.glacierDeep
        }
    }
}

/// Kleines quadratisches Plakat neben Text und in leeren Zuständen.
struct Doodle: View {
    let kind: DoodleKind
    var size: CGFloat = 44
    var ink: Color = Theme.ink
    var blob: Color? = nil
    var tilt: Double = 0

    var body: some View {
        DayPoster(look: kind.look).frame(width: size, height: size * 1.2)
    }
}

/// Himmel, Berg und Motiv hinter einem Seitenkopf, rechts unten verankert.
struct HeaderArt: View {
    let kind: DoodleKind

    var body: some View {
        Canvas { ctx, size in
            let sky = kind.headerSky, w = size.width, h = size.height
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(sky))
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: w - 250 + x, y: h - y) }
            func poly(_ pts: [(CGFloat, CGFloat)]) -> Path { var q = Path(); q.addLines(pts.map { p($0.0, $0.1) }); q.closeSubpath(); return q }
            switch kind {
            case .sun, .star, .squiggle:
                PosterArt.circle(ctx, p(104, 82).x, p(104, 82).y, 24, sky == Theme.red ? Theme.night : Theme.red)
            case .goggles, .snowflake: PosterArt.moon(ctx, p(110, 80).x, p(110, 80).y, 13, sky: sky)
            default: break
            }
            let shade = sky == Theme.ice ? Theme.glacier : Theme.ice
            ctx.fill(poly([(0, 0), (52, 34), (74, 26), (142, 86), (172, 50), (190, 58), (252, 14), (252, 0)]), with: .color(Theme.paper))
            ctx.fill(poly([(142, 86), (172, 50), (190, 58), (252, 14), (252, 0), (138, 0), (152, 24), (134, 38), (148, 58)]), with: .color(shade))
            switch kind {
            case .peakFlag:
                ctx.fill(Path(CGRect(x: p(141, 0).x, y: h - 112, width: 2.5, height: 28)), with: .color(Theme.night))
                ctx.fill(poly([(143, 112), (166, 105), (143, 98)]), with: .color(Theme.night))
                PosterArt.fir(ctx, p(226, 0).x, h - 20, 0.6); PosterArt.fir(ctx, p(204, 0).x, h - 12, 0.42)
            case .skis:
                PosterArt.ski(ctx, p(196, 0).x, h - 46, 0.12, degrees: -6); PosterArt.ski(ctx, p(219, 0).x, h - 48, 0.12, degrees: 5)
            case .snowman, .goggles: PosterArt.hut(ctx, p(202, 0).x, h, 0.95); PosterArt.fir(ctx, p(240, 0).x, h - 16, 0.55)
            case .gondola: PosterArt.gondola(ctx, p(90, 0).x, h - 104, 0.3)
            default: PosterArt.fir(ctx, p(232, 0).x, h - 18, 0.58); PosterArt.fir(ctx, p(30, 0).x, h - 12, 0.4)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Leerer Zustand: kleines Plakat, kurze Überschrift, eine Zeile Erklärung, optional eine Aktion.
struct DoodleEmptyState<Action: View>: View {
    let doodle: DoodleKind
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var blob: Color = Theme.marker
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: Spacing.m) {
            Doodle(kind: doodle, size: 110)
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

#Preview("Plakate") {
    ScrollView {
        PosterScene(motif: .skis, clear: 200).frame(height: 560)
        PosterScene(motif: .gondola(0.4), clear: 160).frame(height: 480)
        PosterScene(motif: .hut, clear: 160).frame(height: 480)
    }
}
