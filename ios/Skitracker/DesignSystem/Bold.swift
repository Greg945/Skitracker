import SwiftUI

// MARK: - Bausteine im Stil „Kobalt & Violett“: große Zahlen, Kacheln mit Mini-Grafik, Unter-Tabs, Fortschritt.

/// Große Zahl mit kleiner Einheit daneben („4.049 m“). Die Zahl trägt, die Einheit tritt zurück.
struct BigNumber: View {
    let value: String
    var unit: String?
    var style: AppTextStyle = .metric
    var color: Color = Theme.textPrimary
    var unitColor: Color = Theme.textSecondary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .appText(style)
                .foregroundStyle(color)
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            if let unit, !unit.isEmpty {
                Text(unit)
                    .appText(.unit)
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)   // sonst bleibt neben „km/h“ kein Platz für die Zahl
                    .foregroundStyle(unitColor)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension BigNumber {
    /// Zerlegt einen formatierten Wert wie „12,4 km“ in Zahl und Einheit.
    init(formatted: String, style: AppTextStyle = .metric, color: Color = Theme.textPrimary, unitColor: Color = Theme.textSecondary) {
        let parts = BigNumber.split(formatted)
        self.init(value: parts.value, unit: parts.unit, style: style, color: color, unitColor: unitColor)
    }

    static func split(_ text: String) -> (value: String, unit: String?) {
        guard let space = text.lastIndex(of: " ") else { return (text, nil) }
        let unit = String(text[text.index(after: space)...])
        // Nur abtrennen, wenn hinten wirklich eine Einheit steht (keine Ziffern).
        guard !unit.isEmpty, unit.allSatisfy({ !$0.isNumber }) else { return (text, nil) }
        return (String(text[..<space]), unit)
    }
}

// MARK: - Druck-Effekt

/// Knopf, der beim Antippen nachgibt (Feder) und kurz vibriert. Für Karten und Kacheln.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.isTappable, true)
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .opacity(configuration.isPressed && reduceMotion ? 0.7 : 1)
            .animation(Motion.press, value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { _, new in new }
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { PressableStyle() }
}

// MARK: - Unter-Tabs

/// Unter-Tabs als Pillen nebeneinander, gleich breit verteilt. Ist wenig Platz (große Schrift), fallen zuerst
/// die Symbole weg, erst danach lässt sich die Leiste schieben. Die Auswahl gleitet als Kobalt-Sticker.
struct SegmentTabs<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, title: String, systemImage: String?)]
    var identifier = "tabs"
    @Namespace private var ns

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(icons: true, fill: true)
            row(icons: false, fill: true)
            ScrollView(.horizontal, showsIndicators: false) { row(icons: false, fill: false) }
        }
        .padding(.vertical, Spacing.xs)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func row(icons: Bool, fill: Bool) -> some View {
        HStack(spacing: Spacing.s) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                let selected = option.value == selection
                Button {
                    withAnimation(Motion.bouncy) { selection = option.value }
                } label: {
                    HStack(spacing: Spacing.xs) {
                        if icons, let image = option.systemImage {
                            Image(systemName: image).font(.caption.weight(.bold))
                        }
                        Text(option.title)
                            .font(.system(.subheadline, weight: .bold))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .foregroundStyle(selected ? Theme.onAccent : Theme.textSecondary)
                    .padding(.horizontal, Spacing.m)
                    .frame(maxWidth: fill ? .infinity : nil)
                    .frame(height: 44)
                    .background {
                        if selected {
                            CapsuleSticker(fill: Theme.cobalt, offset: 2.5)
                                .matchedGeometryEffect(id: "pill", in: ns)
                        } else {
                            Capsule().fill(Theme.gradient(Theme.surface))
                                .overlay(Capsule().strokeBorder(Theme.stroke, lineWidth: 1.5))
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(option.title)
                .accessibilityIdentifier("\(identifier).\(index)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, Spacing.l)
    }
}

// MARK: - Kachel mit Mini-Grafik

/// Kleine Grafik unten in einer Kennzahl-Kachel.
enum MiniChart: Equatable {
    /// Balken (z. B. Höhenmeter je Fahrt). `highlight` hebt einen Balken hervor.
    case bars([Double], highlight: Int? = nil)
    /// Linie (z. B. kumulierte Strecke, Tempo). Der letzte bzw. höchste Punkt bekommt einen Punkt.
    case line([Double], markMax: Bool = false)
    /// Punktreihe (z. B. Fahrten): `filled` von `total` gefüllt.
    case dots(filled: Int, total: Int)
    /// Geteilter Balken (z. B. Zeit auf Piste/im Lift).
    case split([Double], colors: [Color])
    case none
}

struct MiniChartView: View {
    let chart: MiniChart
    var tint: Color = Theme.cobalt

    var body: some View {
        switch chart {
        case .bars(let values, let highlight):
            let maxV = max(values.max() ?? 1, 0.0001)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(i == highlight ? Theme.ink : tint.opacity(highlight == nil ? 0.85 : 0.45))
                        .frame(height: max(3, 22 * v / maxV))
                }
            }
            .frame(height: 22, alignment: .bottom)
        case .line(let values, let markMax):
            Canvas { ctx, size in
                guard values.count > 1, let lo = values.min(), let hi = values.max() else { return }
                let range = max(hi - lo, 0.0001)
                func pt(_ i: Int) -> CGPoint {
                    CGPoint(x: size.width * Double(i) / Double(values.count - 1),
                            y: 3 + (1 - (values[i] - lo) / range) * (size.height - 6))
                }
                var path = Path()
                path.move(to: pt(0))
                for i in 1..<values.count { path.addLine(to: pt(i)) }
                ctx.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                let mark = markMax ? (values.firstIndex(of: hi) ?? values.count - 1) : values.count - 1
                let m = pt(mark)
                let dot = Path(ellipseIn: CGRect(x: m.x - 4, y: m.y - 4, width: 8, height: 8))
                ctx.fill(dot, with: .color(Theme.marker))
                ctx.stroke(dot, with: .color(Theme.ink), lineWidth: 1.5)
            }
            .frame(height: 22)
        case .dots(let filled, let total):
            let count = min(max(total, filled), 14)
            HStack(spacing: 3) {
                ForEach(0..<count, id: \.self) { i in
                    Circle()
                        .fill(i < filled ? tint : Theme.surface)
                        .overlay(Circle().strokeBorder(i == filled - 1 ? Theme.ink : .clear, lineWidth: 1.5))
                        .frame(width: 7, height: 7)
                }
            }
            .frame(height: 22)
        case .split(let values, let colors):
            let total = max(values.reduce(0, +), 0.0001)
            GeometryReader { geo in
                HStack(spacing: 3) {
                    ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                        Capsule()
                            .fill(colors[i % colors.count])
                            .frame(width: max(4, (geo.size.width - 3 * Double(values.count - 1)) * v / total))
                    }
                }
            }
            .frame(height: 8)
            .padding(.vertical, 7)
        case .none:
            EmptyView()
        }
    }
}

/// Kennzahl-Kachel: Symbol und Etikett oben, große Zahl, Mini-Grafik unten. Antippbar, wenn `action` gesetzt ist.
struct StatTile: View {
    let title: LocalizedStringKey
    let value: String
    var unit: String?
    var systemImage: String?
    var chart: MiniChart = .none
    var tint: Color = Theme.cobalt
    var detail: String?
    /// Eisblau; Abfahrten und Höhenmeter bergab hellrot, wie überall.
    var fill: Color = Theme.cobaltSoft
    var action: (() -> Void)?
    @Environment(\.tileFill) private var tileFill

    var body: some View {
        if let action {
            Button(action: action) { content }
                .buttonStyle(.pressable)
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.xs) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.accentText)
                }
                Text(title)
                    .appText(.eyebrow)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Spacer(minLength: 0)
                if action != nil {
                    Image(systemName: "arrow.up.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            BigNumber(value: unit == nil ? BigNumber.split(value).value : value,
                      unit: unit ?? BigNumber.split(value).unit, style: .metricSmall)
            if let detail {
                Text(detail)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
            if chart != .none {
                MiniChartView(chart: chart, tint: tint)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(Spacing.m)
        .background { StickerShape(radius: Radius.m, fill: tileFill ?? fill, raised: action != nil) }
        .contentShape(RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

extension EnvironmentValues {
    /// Einheitliche Farbe aller `StatTile`s eines `TileGrid`; nil = jede behält ihre eigene.
    @Entry var tileFill: Color?
}

/// Raster aus `StatTile`s: gleich breite Spalten, alle Kacheln einer Zeile gleich hoch.
struct TileGrid<Content: View>: View {
    var columns = 3
    /// Auf einer kräftigen Tafel bleiben die Kacheln weiß.
    var tinted = true
    @ViewBuilder let content: Content

    var body: some View {
        TileLayout(columns: columns, spacing: Spacing.s) { content }
            .environment(\.tileFill, tinted ? nil : Theme.surface)
    }
}

/// Gleich breite Spalten; die höchste Kachel bestimmt die Höhe ihrer Zeile.
struct TileLayout: Layout {
    var columns: Int
    var spacing: CGFloat

    private func columnWidth(_ width: CGFloat) -> CGFloat {
        max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
    }

    /// Zeilenhöhen je Spaltenbreite: SwiftUI fragt beim Aufbau einer Seite mehrmals nach. Ändert sich eine Kachel, legt es den Speicher neu an.
    func makeCache(subviews: Subviews) -> [CGFloat: [CGFloat]] { [:] }

    private func rowHeights(_ subviews: Subviews, width: CGFloat, cache: inout [CGFloat: [CGFloat]]) -> [CGFloat] {
        if let known = cache[width] { return known }
        let rows = stride(from: 0, to: subviews.count, by: columns).map { first in
            subviews[first..<min(first + columns, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }.max() ?? 0
        }
        cache[width] = rows
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGFloat: [CGFloat]]) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width
        let rows = rowHeights(subviews, width: columnWidth(width), cache: &cache)
        return CGSize(width: width, height: rows.reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGFloat: [CGFloat]]) {
        let width = columnWidth(bounds.width)
        var y = bounds.minY
        for (row, height) in rowHeights(subviews, width: width, cache: &cache).enumerated() {
            for column in 0..<columns where row * columns + column < subviews.count {
                subviews[row * columns + column].place(at: CGPoint(x: bounds.minX + CGFloat(column) * (width + spacing), y: y),
                                                       proposal: ProposedViewSize(width: width, height: height))
            }
            y += height + spacing
        }
    }
}

// MARK: - Fortschritt

/// Ring mit Prozentzahl in der Mitte.
struct PercentRing: View {
    let progress: Double
    var size: CGFloat = 84
    var lineWidth: CGFloat = 10
    var color: Color = Theme.cobalt
    @State private var shown = 0.0

    var body: some View {
        ZStack {
            Circle().stroke(Theme.cobaltSoft, lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.001, min(shown, 1)))
                .stroke(Theme.gradient(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Circle().strokeBorder(Theme.outline, lineWidth: 1.5)
                .padding(-lineWidth / 2)
            Circle().strokeBorder(Theme.outline, lineWidth: 1.5)
                .padding(lineWidth / 2)
            Text("\(Int((progress * 100).rounded())) %")
                .font(.system(size: size * 0.22, weight: .heavy).width(.expanded))
                .foregroundStyle(Theme.textPrimary)
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .padding(lineWidth)
        }
        .frame(width: size, height: size)
        .onAppear { withAnimation(Motion.bouncy.delay(0.1)) { shown = progress } }
        .onChange(of: progress) { _, new in withAnimation(Motion.bouncy) { shown = new } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Int((progress * 100).rounded())) Prozent")
    }
}

/// Balken je Farbe (z. B. Pisten je Schwierigkeit: 31/40, 48/120) mit Legende darunter.
struct ColorBars: View {
    struct Item: Identifiable {
        var id: String
        var done: Int
        var total: Int
        var color: Color
    }

    let items: [Item]

    var body: some View {
        let items = items.filter { $0.total > 0 }
        let total = max(1, items.map(\.total).reduce(0, +))
        VStack(alignment: .leading, spacing: Spacing.s) {
            GeometryReader { geo in
                HStack(spacing: Spacing.xs) {
                    ForEach(items) { item in
                        let w = max(18, (geo.size.width - Spacing.xs * Double(items.count - 1)) * Double(item.total) / Double(total))
                        ZStack(alignment: .leading) {
                            Capsule().fill(item.color.opacity(0.18))
                            Capsule().fill(item.color)
                                .frame(width: w * Double(item.done) / Double(max(item.total, 1)))
                        }
                        .frame(width: w, height: 10)
                    }
                }
            }
            .frame(height: 10)
            HStack(spacing: Spacing.m) {
                ForEach(items) { item in
                    HStack(spacing: 4) {
                        PisteDot(color: item.color, size: 9)
                        Text("\(item.done)/\(item.total)")
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Etiketten

/// Sticker-Chip in Mint, Kobalt oder Violett (z. B. „+16 %“, „neu“, „Bestwert“).
struct StickerChip: View {
    let text: String
    var systemImage: String?
    var fill: Color = Theme.marker

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).font(.caption2.weight(.bold)) }
            Text(text).font(.caption.weight(.bold)).monospacedDigit().lineLimit(1)
        }
        .foregroundStyle(Theme.onFill(fill))
        .padding(.horizontal, Spacing.s + 2)
        .frame(height: 26)
        .background { CapsuleSticker(fill: fill, offset: 2) }
    }
}

extension View {
    /// Handgezogener roter Marker-Strich hinter einem Text (Überschriften, Bestwerte).
    func markerMark() -> some View {
        background(alignment: .bottom) {
            MarkerStroke().fill(Theme.violet)
                .frame(height: 13)
                .offset(y: -3)
                .padding(.horizontal, -6)
                .rotationEffect(.degrees(-1.5))
        }
    }

    /// Kopfzeile eines Bereichs: große, breite Überschrift.
    func screenTitleStyle() -> some View {
        appText(.display).foregroundStyle(Theme.textPrimary)
    }
}

/// Große Überschrift eines Bildschirms mit Marker-Strich darunter und optional einem Doodle daneben.
struct ScreenTitle: View {
    let title: String
    var subtitle: String?
    var doodle: DoodleKind?
    var doodleBlob: Color = Theme.marker

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            HStack(alignment: .center, spacing: Spacing.s) {
                Text(title)
                    .appText(.display)
                    .foregroundStyle(Theme.textPrimary)
                    .markerMark()
                    .accessibilityAddTraits(.isHeader)
                if let doodle {
                    Doodle(kind: doodle, size: 40, blob: doodleBlob, tilt: 8)
                        .offset(y: -6)
                }
            }
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Kopf eines Haupt-Tabs auf eisblauem Feld: große Überschrift mit Marker-Strich und eigenem Doodle, rechts Knöpfe, darunter die Unter-Tabs.
struct TabHeader<Page: Hashable, Trailing: View>: View {
    let title: String
    var subtitle: String?
    var doodle: DoodleKind?
    var doodleBlob: Color = Theme.surface
    @Binding var page: Page
    let pages: [(value: Page, title: String, systemImage: String?)]
    var identifier = "tabs"
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .top) {
                ScreenTitle(title: title, subtitle: subtitle, doodle: doodle, doodleBlob: doodleBlob)
                trailing
            }
            .padding(.horizontal, Spacing.l)
            SegmentTabs(selection: $page, options: pages, identifier: identifier)
        }
        .padding(.top, Spacing.s)
        .padding(.bottom, Spacing.s)
        .background {
            Theme.sky(Theme.band)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.outline).frame(height: Sticker.border) }
                .ignoresSafeArea(edges: .top)
        }
        .padding(.bottom, Spacing.xs)
    }
}

/// Inhalt einer Unter-Seite: scrollbar, mit Abstand und Platz für die Tableiste unten.
struct PageScroll<Content: View>: View {
    var spacing: CGFloat = Spacing.l
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(.horizontal, Spacing.l)
                .padding(.top, Spacing.s)
                .padding(.bottom, Spacing.xxl * 2)
        }
        .scrollIndicators(.hidden)
    }
}

/// Wechsel zwischen Unter-Seiten: kurzes Einschieben von der Seite.
extension AnyTransition {
    static var page: AnyTransition {
        Motion.isReduced ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(x: 24)), removal: .opacity)
    }

    /// Tauscht Inhalt am selben Platz: Das Alte ist sofort weg, das Neue blendet ein. So liegen nie zwei Texte übereinander.
    static var swap: AnyTransition { .asymmetric(insertion: .opacity, removal: .identity) }
}

#Preview {
    @Previewable @State var tab = 0
    ScrollView {
        VStack(alignment: .leading, spacing: Spacing.l) {
            ScreenTitle(title: "Verlauf", subtitle: "Saison 2026/27")
            SegmentTabs(selection: $tab, options: [(0, "Tage", "calendar"), (1, "Rekorde", "trophy"), (2, "Trends", nil), (3, "Sprünge", nil)])
            TileGrid {
                StatTile(title: "Höhenmeter", value: "4.049 m", systemImage: "arrow.down.right", chart: .bars([3, 5, 4, 6, 2, 7, 5], highlight: 5))
                StatTile(title: "Strecke", value: "26,1 km", systemImage: "point.topleft.down.to.point.bottomright.curvepath", chart: .line([0, 2, 5, 9, 14, 20, 26]))
                StatTile(title: "Fahrten", value: "8", chart: .dots(filled: 8, total: 12))
                StatTile(title: "Zeit", value: "3:09", chart: .split([2, 1], colors: [Theme.run, Theme.lift]))
                StatTile(title: "Spitze", value: "57,4 km/h", chart: .line([30, 45, 40, 57, 50], markMax: true)) {}
            }
            HStack {
                PercentRing(progress: 0.34)
                ColorBars(items: [.init(id: "b", done: 31, total: 40, color: Theme.pisteBlue),
                                  .init(id: "r", done: 26, total: 112, color: Theme.pisteRed),
                                  .init(id: "s", done: 4, total: 50, color: Theme.pisteBlack)])
            }
            .card()
            StickerChip(text: "+16 %", systemImage: "arrow.up.right")
            Button("Weiter") {}.buttonStyle(PrimaryButtonStyle())
        }
        .padding()
    }
    .appScreen()
}
