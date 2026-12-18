import SwiftUI

// MARK: - Hintergrund

/// Seitenhintergrund: oben ein Hauch Himmel, der in Schnee-Grau übergeht. Statisch.
struct AppBackground: View {
    var body: some View {
        LinearGradient(stops: [.init(color: Theme.skyLow.opacity(0.7), location: 0),
                               .init(color: Theme.page, location: 0.35)],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .accessibilityHidden(true)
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

    /// Großer Kopf als Header einer Listen-Section (ohne Zeilenhintergrund, volle Breite).
    func heroHeader() -> some View {
        textCase(nil)
            .listRowInsets(EdgeInsets(top: Spacing.s, leading: 0, bottom: Spacing.l, trailing: 0))
    }

    /// Milchige Tafel mit weißem Rand und weichem Schatten (über Karte, Landschaft oder Seite).
    func card(padding: CGFloat = Spacing.l, radius: CGFloat = Radius.l) -> some View {
        modifier(CardModifier(padding: padding, radius: radius))
    }

    /// Weiße Innenfläche in einer Tafel.
    func insetPanel(padding: CGFloat = Spacing.l, radius: CGFloat = Radius.m) -> some View {
        self
            .padding(padding)
            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Hintergrund einer Tafel. Eigener Modifier mit einfachem Typ: Lange generische Ketten mit
/// `strokeBorder` stürzten früher beim Kopieren der View ab.
struct CardModifier: ViewModifier {
    let padding: CGFloat
    let radius: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background { CardShape(radius: radius) }
    }
}

private struct CardShape: View {
    let radius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape
            .fill(Theme.surface)
            .overlay(shape.inset(by: 0.5).stroke(Theme.frostStroke, lineWidth: 1))
            .shadow(color: Theme.shadow, radius: 16, y: 8)
    }
}

// MARK: - Bausteine

/// Symbol in einem zarten Kreis. Farbe nur, wenn sie etwas bedeutet (Abfahrt, Lift, Warnung).
struct IconBadge: View {
    let systemImage: String
    var tint: Color = Theme.textSecondary
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.44, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.12), in: Circle())
    }
}

/// Überschrift über einem Block.
struct SectionTitle: View {
    let title: LocalizedStringKey
    var systemImage: String?

    var body: some View {
        HStack(spacing: Spacing.s) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 16)
            }
            Text(title).appText(.eyebrow).foregroundStyle(Theme.textSecondary)
            Spacer()
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// Farbpunkt für Pisten. Mit hellem Rand, damit er auch auf Karte und Farbe klar abgesetzt ist.
struct PisteDot: View {
    let color: Color
    var size: CGFloat = 10

    var body: some View {
        Circle().fill(color)
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1))
    }
}

/// Fortschrittsring in einer Farbe.
struct ProgressRing: View {
    let progress: Double
    var lineWidth: CGFloat = 8
    var color: Color = Theme.accent

    var body: some View {
        let p = max(0.001, min(progress, 1))
        ZStack {
            Circle().stroke(Theme.field, lineWidth: lineWidth)
            Circle().trim(from: 0, to: p)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

/// Wert mit kleiner Beschriftung darunter, links ausgerichtet (Tafeln, Köpfe).
struct FigureLabel: View {
    let value: String
    let title: LocalizedStringKey
    var valueColor: Color = Theme.textPrimary

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
            Text(value)
                .appText(.metricSmall)
                .foregroundStyle(valueColor)
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Kleiner milchiger Hinweis-Chip über Karte oder Landschaft (GPS, Temperatur).
struct FrostChip: View {
    let text: String
    let systemImage: String

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.footnote.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, Spacing.m)
            .frame(height: 32)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.frostStroke, lineWidth: 1))
            .shadow(color: Theme.shadow, radius: 8, y: 4)
    }
}

// MARK: - Knöpfe

/// Runder Knopf mit Symbol: dunkel (Hauptsache daneben) oder milchig (über der Karte).
struct RoundIconButtonStyle: ButtonStyle {
    var dark = false
    var size: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * 0.4, weight: .medium))
            .foregroundStyle(dark ? Theme.onInk : Theme.textPrimary)
            .frame(width: size, height: size)
            .background {
                if dark {
                    Circle().fill(Theme.ink)
                } else {
                    Circle().fill(Theme.surface)
                        .overlay(Circle().strokeBorder(Theme.frostStroke, lineWidth: 1))
                        .shadow(color: Theme.shadow, radius: 8, y: 4)
                }
            }
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

/// Hauptaktion eines Bildschirms (Rosa → Violett).
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.onInk)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(Theme.cta, in: Capsule())
            .opacity(configuration.isPressed ? 0.9 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

/// Zweite Aktion: weiße Kapsel mit Haarlinie.
struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.textPrimary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(Theme.surfaceRaised, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.stroke, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

/// Startknopf als Schieber: weißer Knopf links, Verlauf dahinter. Ziehen nach rechts oder Tippen
/// startet; beim Tippen gleitet der Knopf sichtbar ans Ende, dann folgt die Aktion.
struct SwipeStartButton: View {
    let title: LocalizedStringKey
    var systemImage = "chevron.right"
    var identifier = ""
    let action: () -> Void
    @State private var drag: CGFloat = 0
    @State private var fired = false

    private let knob: CGFloat = 48
    private let inset: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            let travel = max(0, geo.size.width - knob - inset * 2)
            let offset = fired ? travel : min(max(0, drag), travel)
            Button {
                fire()
            } label: {
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.cta)
                    HStack(spacing: Spacing.s) {
                        Spacer()
                        Text(title).font(.headline)
                        Spacer()
                        Image(systemName: "chevron.forward.2")
                            .font(.footnote.weight(.semibold))
                            .opacity(0.7)
                            .padding(.trailing, Spacing.l + 2)
                    }
                    .foregroundStyle(Theme.onInk)
                    .padding(.leading, knob)
                    .opacity(1 - Double(offset / max(travel, 1)) * 0.8)
                    Image(systemName: systemImage)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: knob, height: knob)
                        .background(Circle().fill(Theme.snow))
                        .padding(inset)
                        .offset(x: offset)
                        .gesture(DragGesture(minimumDistance: 4)
                            .onChanged { drag = $0.translation.width }
                            .onEnded { value in
                                if value.translation.width > travel * 0.7 { fire() } else {
                                    withAnimation(Motion.enter) { drag = 0 }
                                }
                            })
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(title))
            .accessibilityIdentifier(identifier)
        }
        .frame(height: knob + inset * 2)
        .sensoryFeedback(.success, trigger: fired) { _, new in new }
    }

    private func fire() {
        guard !fired else { return }
        withAnimation(Motion.enter) { fired = true }
        Task {
            try? await Task.sleep(for: .milliseconds(260))
            action()
            try? await Task.sleep(for: .milliseconds(400))
            fired = false
            drag = 0
        }
    }
}

/// Kleiner Hinweis in einer Zeile (Warnung, Info), ohne eigene Karte.
struct Banner: View {
    let text: String
    let systemImage: String
    var tint: Color = Theme.warning

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Image(systemName: systemImage)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 18)
            Text(text).font(.footnote).foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s + 2)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
    }
}

#Preview {
    ScrollView {
        VStack(spacing: Spacing.l) {
            SectionTitle(title: "Heute", systemImage: "snowflake")
            Banner(text: "Signatur läuft in 2 Tagen ab", systemImage: "clock.badge.exclamationmark")
            HStack {
                IconBadge(systemImage: "figure.skiing.downhill", tint: Theme.run)
                IconBadge(systemImage: "cablecar", tint: Theme.lift)
                PisteDot(color: .black)
                FrostChip(text: "−8 °C", systemImage: "thermometer.snowflake")
            }
            ProgressRing(progress: 0.68, lineWidth: 12).frame(width: 120, height: 120)
            SwipeStartButton(title: "Skitag starten") {}
            HStack(spacing: Spacing.m) {
                Button {} label: { Image(systemName: "chevron.up") }.buttonStyle(RoundIconButtonStyle(dark: true, size: 56))
                Button("Beenden") {}.buttonStyle(SecondaryButtonStyle(tint: Theme.danger))
            }
            HStack { FigureLabel(value: "4,9 km", title: "Strecke"); FigureLabel(value: "1523 m", title: "Höhe") }
                .insetPanel()
                .card(padding: Spacing.m)
        }
        .padding()
    }
    .appScreen()
}
