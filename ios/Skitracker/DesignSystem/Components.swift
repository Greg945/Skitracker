import SwiftUI

// MARK: - Hintergrund

/// Seitenhintergrund: blasses Eis, oben kräftiger Eishimmel. Statisch.
struct AppBackground: View {
    var body: some View {
        LinearGradient(stops: [.init(color: Theme.shades(Theme.band)[0], location: 0),
                               .init(color: Theme.shades(Theme.band)[1], location: 0.13),
                               .init(color: Theme.shades(Theme.page)[0], location: 0.2),
                               .init(color: Theme.shades(Theme.page)[1], location: 1)],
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
            .tint(Theme.cobalt)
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

    /// Tafel: weiß mit Tinte-Rand. Den harten Schatten bekommt nur, was man antippen kann (in einem Knopf mit
    /// `.pressable`, automatisch) oder was über der Karte schwebt (`raised: true`).
    func card(padding: CGFloat = Spacing.l, radius: CGFloat = Radius.l, fill: Color = Theme.surface, raised: Bool? = nil) -> some View {
        modifier(CardModifier(padding: padding, radius: radius, fill: fill, raised: raised))
    }

    /// Weiße Innenfläche in einer Tafel.
    func insetPanel(padding: CGFloat = Spacing.l, radius: CGFloat = Radius.m) -> some View {
        self
            .padding(padding)
            .background(Theme.gradient(Theme.surfaceRaised), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Hintergrund einer Tafel. Eigener Modifier mit einfachem Typ: Lange generische Ketten mit
/// `strokeBorder` stürzten früher beim Kopieren der View ab.
struct CardModifier: ViewModifier {
    let padding: CGFloat
    let radius: CGFloat
    var fill: Color = Theme.surface
    var raised: Bool?
    @Environment(\.isTappable) private var isTappable

    func body(content: Content) -> some View {
        content
            .environment(\.isTappable, false)   // Tafeln in einer Tafel nicht auch noch anheben
            .padding(padding)
            .background { StickerShape(radius: radius, fill: fill, raised: raised ?? isTappable) }
    }
}

extension EnvironmentValues {
    /// Steckt der Inhalt in einem Knopf? Dann bekommt seine Tafel den harten Schatten.
    @Entry var isTappable = false
}

/// Fläche eines Stickers: Füllung, Tinte-Rand und (wenn antippbar) dahinter eine versetzte Tinte-Kopie als harter Schatten.
/// Kein Blur: billig zu zeichnen, auch über der Karte.
struct StickerShape: View {
    var radius: CGFloat = Radius.l
    var fill: Color = Theme.surface
    var offset: CGFloat = Sticker.offset
    var pressed = false
    var raised = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if raised {
                shape.fill(Theme.hardShadow)
                    .offset(x: pressed ? 1 : offset, y: pressed ? 1 : offset)
            }
            shape.fill(Theme.gradient(fill))
                .overlay(shape.strokeBorder(Theme.outline, lineWidth: Sticker.border))
        }
    }
}

// MARK: - Bausteine

/// Weißes Symbol auf einem kräftigen Farbfeld. `tint` ist die Farbe des Felds und muss dunkel genug für Weiß sein.
struct IconBadge: View {
    let systemImage: String
    var tint: Color = Theme.textSecondary
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.44, weight: .bold))
            .foregroundStyle(Theme.onAccent)
            .frame(width: size, height: size)
            .background(Theme.gradient(tint), in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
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
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.accentText)
                    .frame(width: 16)
            }
            Text(title).appText(.eyebrow).foregroundStyle(Theme.textPrimary)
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
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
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
            Circle().stroke(Theme.cobaltSoft, lineWidth: lineWidth)
            Circle().trim(from: 0, to: p)
                .stroke(Theme.gradient(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

/// Wert mit kleiner Beschriftung darunter, links ausgerichtet (Tafeln, Köpfe).
struct FigureLabel: View {
    let value: String
    let title: LocalizedStringKey
    var valueColor: Color = Theme.textPrimary
    /// Etikett und Einheit; auf einer kräftigen Tafel weiß.
    var labelColor: Color = Theme.textSecondary

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(labelColor)
                .lineLimit(1)
            BigNumber(formatted: value, style: .metricSmall, color: valueColor, unitColor: labelColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Kleiner milchiger Hinweis-Chip über Karte oder Landschaft (GPS, Temperatur).
struct FrostChip: View {
    let text: String
    var systemImage: String?
    /// Symbol hinter dem Text, wenn der Chip etwas öffnet.
    var trailingImage: String?

    var body: some View {
        HStack(spacing: Spacing.s) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text).lineLimit(1).minimumScaleFactor(0.8)
            if let trailingImage { Image(systemName: trailingImage).foregroundStyle(Theme.accent) }
        }
            .font(.footnote.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, Spacing.m)
            .frame(height: 32)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: Sticker.border))
            .background(Capsule().fill(Theme.hardShadow).offset(x: 2, y: 2))
    }
}

// MARK: - Knöpfe

/// Runder Knopf mit Symbol: dunkel (Hauptsache daneben) oder milchig (über der Karte).
struct RoundIconButtonStyle: ButtonStyle {
    var dark = false
    var size: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(dark ? Theme.marker : Theme.textPrimary)
            .frame(width: size, height: size)
            .background {
                ZStack {
                    Circle().fill(Theme.hardShadow).offset(x: configuration.isPressed ? 1 : 3, y: configuration.isPressed ? 1 : 3)
                    Circle().fill(Theme.gradient(dark ? Theme.ink : Theme.surface))
                        .overlay(Circle().strokeBorder(Theme.outline, lineWidth: Sticker.border))
                }
            }
            .offset(x: configuration.isPressed ? 2 : 0, y: configuration.isPressed ? 2 : 0)
            .animation(Motion.press, value: configuration.isPressed)
            .padding(max(0, (Self.minimumTarget - size) / 2))
            .contentShape(Rectangle())
            .padding(-max(0, (Self.minimumTarget - size) / 2))
    }

    /// Kleinste Trefferfläche, auch wenn der Knopf kleiner aussieht (Handschuhe).
    static let minimumTarget: CGFloat = 52
}

/// Mehrere Kartenknöpfe als eine Leiste untereinander statt einzelner Kreise.
struct MapControls<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { buttons in
                ForEach(buttons) { button in
                    if button.id != buttons.first?.id { Rectangle().fill(Theme.stroke).frame(width: 28, height: ControlColumn.separator) }
                    button
                }
            }
        }
        .buttonStyle(MapControlStyle())
        .background { CapsuleSticker(fill: Theme.surface) }
        .accessibilityElement(children: .contain)
    }
}

/// Ein Knopf in `MapControls`.
private struct MapControlStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(Theme.textPrimary)
            .frame(width: 48, height: ControlColumn.buttonHeight)
            .opacity(configuration.isPressed ? 0.5 : 1)
            .contentShape(Rectangle())
    }
}

/// Hauptaktion eines Bildschirms: roter Sticker, drückt sich beim Antippen in den Schatten.
struct PrimaryButtonStyle: ButtonStyle {
    var fill: Color = Theme.violet

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, weight: .bold).width(.expanded))
            .foregroundStyle(Theme.onFill(fill))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, Spacing.m)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background { CapsuleSticker(fill: fill, pressed: configuration.isPressed) }
            .offset(x: configuration.isPressed ? 3 : 0, y: configuration.isPressed ? 3 : 0)
            .animation(Motion.press, value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { _, new in new }
    }
}

/// Ein Kind in seiner eigenen Höhe, aber höchstens `maxHeight`.
struct CappedHeight: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let ideal = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, maxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Zweite Aktion: weiße Sticker-Kapsel.
struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.textPrimary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, weight: .bold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, Spacing.m)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background { CapsuleSticker(fill: Theme.surfaceRaised, pressed: configuration.isPressed) }
            .offset(x: configuration.isPressed ? 3 : 0, y: configuration.isPressed ? 3 : 0)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

/// Kapsel als Sticker (Füllung, Rand, harter Schatten).
struct CapsuleSticker: View {
    var fill: Color
    var pressed = false
    var offset: CGFloat = Sticker.offset

    var body: some View {
        ZStack {
            Capsule().fill(Theme.hardShadow).offset(x: pressed ? 1 : offset, y: pressed ? 1 : offset)
            Capsule().fill(Theme.gradient(fill)).overlay(Capsule().strokeBorder(Theme.outline, lineWidth: Sticker.border))
        }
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
                    CapsuleSticker(fill: Theme.violet)
                    HStack(spacing: Spacing.s) {
                        Spacer()
                        Text(title).font(.system(.headline, weight: .bold).width(.expanded))
                        Spacer()
                        Image(systemName: "chevron.forward.2")
                            .font(.footnote.weight(.bold))
                            .opacity(0.7)
                            .padding(.trailing, Spacing.l + 2)
                    }
                    .foregroundStyle(Theme.onAccent)
                    .padding(.leading, knob)
                    .opacity(1 - Double(offset / max(travel, 1)) * 0.8)
                    Image(systemName: systemImage)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: knob, height: knob)
                        .background(Circle().fill(Theme.gradient(Theme.marker)).overlay(Circle().strokeBorder(Theme.outline, lineWidth: Sticker.border)))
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
                .font(.footnote.weight(.bold))
                .foregroundStyle(tint)
                .frame(width: 18)
            Text(text).font(.footnote.weight(.medium)).foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s + 2)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).strokeBorder(tint.opacity(0.5), lineWidth: 1.5))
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

/// Pistennummer auf ihrer Farbe, klein für Zeilen und Listen.
struct PisteNumber: View {
    let ref: String
    let difficulty: PisteDifficulty
    /// Heute zu: durchgestrichen und blass.
    var isClosed = false

    var body: some View {
        Text(ref)
            .font(.system(.footnote, weight: .heavy).width(.expanded))
            .strikethrough(isClosed)
            .lineLimit(1)
            .foregroundStyle(isClosed ? Theme.textSecondary : Theme.onFill(difficulty.mapColor))
            .padding(.horizontal, Spacing.s)
            .frame(minWidth: 34, minHeight: 26)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isClosed ? Theme.field : difficulty.mapColor)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(isClosed ? Theme.stroke : Theme.outline, lineWidth: 1.5)))
            .accessibilityLabel(isClosed ? "\(ref), heute geschlossen" : ref)
    }
}
