import SwiftUI

// MARK: - Hintergrund

/// Nachthimmel mit Polarlicht-Schimmer. Statisch (kein Dauer-Animieren, Akku hat Vorrang).
struct AppBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.backgroundTop, Theme.backgroundBottom], startPoint: .top, endPoint: .bottom)
            glow(Theme.glowCyan.opacity(0.45), size: 700).offset(x: -140, y: -320)
            glow(Theme.glowViolet.opacity(0.45), size: 720).offset(x: 170, y: -180)
            glow(Theme.glowPink.opacity(0.18), size: 600).offset(x: 120, y: 420)
            MountainRidge()
                .fill(LinearGradient(colors: [Color.white.opacity(0.05), .clear], startPoint: .top, endPoint: .bottom))
                .frame(height: 220)
                .frame(maxHeight: .infinity, alignment: .top)
                .offset(y: 120)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// Weicher Leuchtfleck als radialer Verlauf (kein Blur: billig zu rendern).
    private func glow(_ color: Color, size: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(colors: [color, color.opacity(0)], center: .center, startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
    }
}

/// Gebirgssilhouette als Dekoration.
struct MountainRidge: Shape {
    func path(in rect: CGRect) -> Path {
        let peaks: [(CGFloat, CGFloat)] = [(0, 0.75), (0.12, 0.45), (0.22, 0.6), (0.36, 0.15), (0.48, 0.5),
                                           (0.58, 0.35), (0.70, 0.62), (0.82, 0.25), (0.92, 0.5), (1, 0.4)]
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.maxY))
        for (x, y) in peaks { p.addLine(to: CGPoint(x: rect.width * x, y: rect.height * y)) }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

extension View {
    /// Bildschirm mit App-Hintergrund. Für Listen/Formulare wird der Systemhintergrund ausgeblendet.
    func appScreen() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
    }

    /// Zeilenhintergrund in Listen passend zum Thema (auf `Section` oder Zeile anwenden).
    func themedRow() -> some View {
        listRowBackground(Theme.row)
    }

    /// Zeile ohne Hintergrund, für eigene Karten in Listen.
    func bareRow() -> some View {
        listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: Spacing.s, leading: 0, bottom: Spacing.s, trailing: 0))
            .listRowSeparator(.hidden)
    }

    /// Große Karte als Kopf einer Listen-Section (ohne Zeilenhintergrund, volle Breite).
    func heroHeader() -> some View {
        textCase(nil)
            .listRowInsets(EdgeInsets(top: Spacing.s, leading: 0, bottom: Spacing.l, trailing: 0))
    }

    /// Glas-artige Karte mit leuchtendem Rand.
    func card(padding: CGFloat = Spacing.l, radius: CGFloat = Radius.l) -> some View {
        modifier(CardModifier(padding: padding, radius: radius))
    }

    /// Karte mit Farbverlauf als Fläche (Hero-Bereiche).
    func gradientCard<S: ShapeStyle>(_ fill: S, padding: CGFloat = Spacing.l, radius: CGFloat = Radius.xl) -> some View {
        self
            .padding(padding)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(fill)
                        .blur(radius: 24)
                        .opacity(0.45)
                        .offset(y: 12)
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(fill)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
            }
    }
}

/// Hintergrund einer Karte: Fläche plus heller Rand, der nach unten rechts ausläuft.
/// Bewusst ein eigener Modifier mit einfachem Typ (kein `strokeBorder` mit Verlauf in einer
/// generischen Kette): Diese Kombination stürzte im Simulator beim Kopieren der View ab.
struct CardModifier: ViewModifier {
    let padding: CGFloat
    let radius: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                CardShape(radius: radius)
            }
    }
}

private struct CardShape: View {
    let radius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape
            .fill(Theme.surface)
            .overlay(shape.inset(by: 0.5).stroke(Theme.strokeGradient, lineWidth: 1))
    }
}

// MARK: - Bausteine

/// Symbol in einem leuchtenden Kreis.
struct IconBadge: View {
    let systemImage: String
    var tint: Color = Theme.accent
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.45, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.18), in: Circle())
            .overlay(Circle().strokeBorder(tint.opacity(0.35), lineWidth: 1))
    }
}

/// Überschrift über einem Block.
struct SectionTitle: View {
    let title: LocalizedStringKey
    var systemImage: String?

    var body: some View {
        HStack(spacing: Spacing.s) {
            if let systemImage {
                Image(systemName: systemImage).foregroundStyle(Theme.accentGradient)
            }
            Text(title).appText(.eyebrow).foregroundStyle(Theme.textSecondary)
            Spacer()
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// Farbpunkt für Pisten. Mit hellem Rand, damit auch Schwarz auf dunklem Grund sichtbar ist.
struct PisteDot: View {
    let color: Color
    var size: CGFloat = 10

    var body: some View {
        Circle().fill(color)
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
    }
}

/// Fortschrittsring mit Neon-Verlauf.
struct ProgressRing: View {
    let progress: Double
    var lineWidth: CGFloat = 8
    var colors: [Color] = Theme.speedColors

    var body: some View {
        let p = max(0.001, min(progress, 1))
        ZStack {
            Circle().stroke(Color.white.opacity(0.08), lineWidth: lineWidth)
            Circle().trim(from: 0, to: p)
                .stroke(AngularGradient(colors: colors + [colors[0]], center: .center,
                                        startAngle: .degrees(0), endAngle: .degrees(360)),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: colors[colors.count / 2].opacity(0.6), radius: lineWidth)
        }
    }
}

/// Kleine Kennzahl auf einer Verlaufs-Karte (weiße Schrift auf halbtransparentem Feld).
struct HeroStatPill: View {
    let value: String
    let title: LocalizedStringKey
    let systemImage: String

    var body: some View {
        VStack(spacing: Spacing.xs) {
            Image(systemName: systemImage).font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.85))
            Text(value)
                .appText(.metricSmall)
                .foregroundStyle(.white)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.s)
        .background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Knöpfe

/// Großer Leucht-Knopf mit Verlauf (Hauptaktion eines Bildschirms).
struct GlowButtonStyle: ButtonStyle {
    var gradient: LinearGradient = Theme.accentGradient
    var glow: Color = Theme.glowViolet

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded).weight(.bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.l + 2)
            .background {
                ZStack {
                    Capsule().fill(glow)
                        .blur(radius: configuration.isPressed ? 8 : 20)
                        .opacity(configuration.isPressed ? 0.3 : 0.6)
                        .offset(y: 8)
                    Capsule().fill(gradient)
                }
            }
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Zurückhaltender Knopf mit Glasrand.
struct GhostButtonStyle: ButtonStyle {
    var tint: Color = Theme.textPrimary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded).weight(.semibold))
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.l)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(0.4), lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Kleiner Hinweis-Streifen (Warnung, Info).
struct Banner: View {
    let text: String
    let systemImage: String
    var tint: Color = Theme.warning

    var body: some View {
        HStack(spacing: Spacing.m) {
            IconBadge(systemImage: systemImage, tint: tint, size: 32)
            Text(text).font(.subheadline).foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 0)
        }
        .card(padding: Spacing.m, radius: Radius.m)
        .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous).strokeBorder(tint.opacity(0.5), lineWidth: 1))
    }
}

#Preview {
    ScrollView {
        VStack(spacing: Spacing.l) {
            SectionTitle(title: "Heute", systemImage: "sparkles")
            Banner(text: "Signatur läuft in 2 Tagen ab", systemImage: "clock.badge.exclamationmark")
            HStack { IconBadge(systemImage: "bolt.fill"); IconBadge(systemImage: "cablecar", tint: Theme.lift); PisteDot(color: .black) }
            ProgressRing(progress: 0.68, lineWidth: 12).frame(width: 120, height: 120)
            Button("Skitag starten") {}.buttonStyle(GlowButtonStyle())
            Button("Beenden") {}.buttonStyle(GhostButtonStyle(tint: Theme.danger))
            Text("Karte").card()
        }
        .padding()
    }
    .appScreen()
    .preferredColorScheme(.dark)
}
