import SwiftUI

/// Pisten vergleichen: die steilsten, längsten, höchsten und die ohne Flachstück. Antippen öffnet das Pistenblatt mit dem Höhenprofil.
struct PisteCompareView: View {
    @Environment(AppEnvironment.self) private var environment
    let resort: Resort
    @State private var ranking: PisteRanking?
    @State private var order = PisteRanking.Order.steepest
    /// nil = alle Farben.
    @State private var level: PisteCollection.Level?
    @State private var selection: MapSelection?

    var body: some View {
        PageScroll(spacing: Spacing.m) {
            GroupPicker(selection: $order, options: PisteRanking.Order.allCases.map { ($0, $0.title) })
                .accessibilityIdentifier("compare.order")
            if let ranking {
                let present = Set(ranking.entries.map { PisteCollection.Level($0.difficulty) })
                GroupPicker(selection: $level, options: [(nil, String(localized: "Alle"))]
                    + [PisteCollection.Level.blue, .red, .black, .route].filter(present.contains).map { (Optional($0), $0.title) })
                    .accessibilityIdentifier("compare.level")
                let entries = ranking.sorted(by: order, level: level)
                Text(note(entries.count)).font(.footnote).foregroundStyle(Theme.textSecondary)
                LazyVStack(spacing: Spacing.s) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        Button {
                            if let p = resort.piste(forGroup: entry.key) { selection = .piste(p) }
                        } label: { row(entry, place: index + 1) }
                            .buttonStyle(.pressable)
                            .accessibilityIdentifier("compare.row")
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            }
        }
        .background { AppBackground() }
        .navigationTitle("Pisten vergleichen")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selection) { item in
            ElementDetailSheet(resort: resort, selection: item).presentationDetents([.medium, .large])
        }
        .task {
            guard ranking == nil else { return }
            let resort = resort, terrain = environment.terrain(resortID: resort.id)
            ranking = await Task.detached(priority: .userInitiated) { PisteRanking(resort: resort, terrain: terrain) }.value
        }
    }

    private func note(_ count: Int) -> String {
        switch order {
        case .steepest: String(localized: "Steilstes Stück auf 100 m Länge.")
        case .longest: String(localized: "Längste durchgehende Abfahrt der Piste.")
        case .drop: String(localized: "Höhenunterschied der längsten Abfahrt.")
        case .noFlat: count == 0 ? String(localized: "In dieser Farbe hat jede Piste ein Flachstück.")
            : String(localized: "Kein Stück unter 6 % Gefälle, das länger als 120 m ist. Gut fürs Snowboard.")
        }
    }

    private func row(_ e: PisteRanking.Entry, place: Int) -> some View {
        HStack(spacing: Spacing.m) {
            Text(e.ref)
                .font(.system(.subheadline, weight: .heavy).width(.expanded))
                .lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(Theme.onFill(e.difficulty.mapColor))
                .frame(width: 48, height: 40)
                .background(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).fill(e.difficulty.mapColor)
                    .overlay(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5)))
            VStack(alignment: .leading, spacing: 2) {
                Text(value(e)).font(.headline.weight(.heavy)).foregroundStyle(Theme.textPrimary)
                Text(detail(e)).font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            if environment.status.fresh?.state(forGroup: e.key) == .closed {
                Text("zu").font(.caption.weight(.bold)).foregroundStyle(Theme.danger)
            }
            ProfileSparkline(profile: e.profile).frame(width: 72, height: 30).accessibilityHidden(true)
        }
        .monospacedDigit()
        .card(padding: Spacing.m, radius: Radius.m)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Platz \(place), \(e.title), \(value(e)), \(detail(e))")
    }

    private func value(_ e: PisteRanking.Entry) -> String {
        switch order {
        case .steepest: "\(Int(e.steepest.rounded())) %"
        case .longest, .noFlat: Format.distance(e.profile.length)
        case .drop: Format.altitude(e.drop)
        }
    }

    private func detail(_ e: PisteRanking.Entry) -> String {
        let average = "Ø \(Int(e.profile.gradient.rounded())) %"
        return switch order {
        case .steepest: "\(average) · \(Format.distance(e.profile.length))"
        case .longest, .drop: e.flatLength > 0 ? "\(average) · \(Format.distance(e.flatLength)) flach" : "\(average) · nirgends flach"
        case .noFlat: "\(average) · \(Format.altitude(e.drop)) Höhenunterschied"
        }
    }
}

/// Kleines Profil in einer Zeile, nach Steilheit gefärbt. Jedes füllt die Fläche aus: Es zeigt die Form, zum Vergleichen sind die Zahlen da.
private struct ProfileSparkline: View {
    let profile: PisteProfile

    var body: some View {
        Canvas { ctx, size in
            let s = profile.samples
            guard s.count >= 2, profile.length > 0 else { return }
            let lo = s.map(\.altitude).min() ?? 0, span = max((s.map(\.altitude).max() ?? 1) - lo, 1)
            func point(_ p: PisteProfile.Sample) -> CGPoint {
                CGPoint(x: 2 + p.distance / profile.length * (size.width - 4), y: 2 + (1 - (p.altitude - lo) / span) * (size.height - 4))
            }
            for (a, b) in zip(s, s.dropFirst()) {
                var path = Path()
                path.move(to: point(a)); path.addLine(to: point(b))
                ctx.stroke(path, with: .color(PisteProfile.Steepness(gradient: a.gradient).color), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
        }
    }
}

extension PisteRanking.Order {
    var title: String {
        switch self {
        case .steepest: String(localized: "Steilste")
        case .longest: String(localized: "Längste")
        case .drop: String(localized: "Höhe")
        case .noFlat: String(localized: "Ohne Flach")
        }
    }
}

#Preview {
    if let resort = AppEnvironment.preview.defaultResort {
        NavigationStack { PisteCompareView(resort: resort) }.environment(AppEnvironment.preview)
    }
}
