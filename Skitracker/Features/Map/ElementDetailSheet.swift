import SwiftData
import SwiftUI

/// Detailblatt für eine angetippte Piste oder einen Lift: ob und wie oft du schon gefahren bist,
/// deine Zeiten, alle Daten der ganzen Piste bzw. Bahn und deine Fahrten (führen zum Tag).
struct ElementDetailSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive }) private var days: [SkiDayRecord]
    let resort: Resort
    let selection: MapSelection
    @State private var stats: ElementStats?

    /// Wie viele Fahrten die Liste zeigt.
    private static let rideLimit = 30

    var body: some View {
        let facts = facts
        NavigationStack {
            List {
                Section {
                } header: {
                    ElementHeroCard(selection: selection, stats: stats, facts: facts).heroHeader()
                }
                Group {
                    switch selection {
                    case .piste(let p): piste(p, facts)
                    case .lift(let l): lift(l, facts)
                    }
                    if let stats, !stats.rides.isEmpty {
                        if stats.isLift { yourLiftStats(stats) } else { yourPisteStats(stats) }
                        rides(stats)
                    }
                }
                .themedRow()
            }
            .appScreen()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { id in
                if let day = days.first(where: { $0.id == id }) { DayDetailView(day: day) }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .task(id: selection.id) { stats = compute() }
        }
        .accessibilityIdentifier("map.detail")
    }

    private var title: String {
        switch selection {
        case .piste(let p): p.title
        case .lift(let l): l.title
        }
    }

    private var key: String {
        switch selection {
        case .piste(let p): p.groupKey
        case .lift(let l): l.groupKey
        }
    }

    private var facts: ElementFacts {
        switch selection {
        case .piste(let p): resort.facts(forPisteGroup: p.groupKey)
        case .lift(let l): resort.facts(forLiftGroup: l.groupKey)
        }
    }

    // MARK: Daten der Piste bzw. des Lifts

    @ViewBuilder
    private func piste(_ p: Piste, _ f: ElementFacts) -> some View {
        Section("Die Piste") {
            if let ref = p.ref { LabeledContent("Nummer", value: ref) }
            if let name = p.name, name != p.ref { LabeledContent("Name", value: name) }
            LabeledContent("Schwierigkeit") {
                HStack(spacing: Spacing.s) {
                    PisteDot(color: p.difficulty.mapColor)
                    Text(p.difficulty.title)
                }
            }
            if p.isConnection { LabeledContent("Art", value: "Skiweg / Verbindung") }
            if f.length > 0 {
                LabeledContent("Länge", value: Format.distance(f.length))
                    .accessibilityIdentifier("map.detail.length")
            }
            if f.sections > 1 { LabeledContent("Abschnitte", value: "\(f.sections)") }
            if let top = f.top, let bottom = f.bottom {
                LabeledContent("Start → Ziel", value: "\(Format.altitude(top)) → \(Format.altitude(bottom))")
            }
            if let drop = f.drop { LabeledContent("Höhenunterschied", value: Format.altitude(drop)) }
            if let g = f.gradient { LabeledContent("Ø Gefälle", value: Self.percent(g)) }
            if let t = f.estimatedRunTime {
                LabeledContent {
                    Text("ca. \(Format.duration(t))")
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fahrzeit")
                        Text("bei Ø \(Int((ElementFacts.typicalRunSpeed * 3.6).rounded())) km/h")
                            .font(.caption).foregroundStyle(Theme.textTertiary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func lift(_ l: Lift, _ f: ElementFacts) -> some View {
        Section("Der Lift") {
            if let ref = l.ref { LabeledContent("Nummer", value: ref) }
            LabeledContent("Typ", value: l.kind.title)
            if f.sections > 1 { LabeledContent("Sektionen", value: "\(f.sections)") }
            LabeledContent("Länge", value: Format.distance(f.length))
                .accessibilityIdentifier("map.detail.length")
            if let bottom = f.bottom, let top = f.top {
                LabeledContent("Tal → Berg", value: "\(Format.altitude(bottom)) → \(Format.altitude(top))")
            }
            if let drop = f.drop { LabeledContent("Höhenunterschied", value: Format.altitude(drop)) }
            if let g = f.gradient { LabeledContent("Ø Steigung", value: Self.percent(g)) }
            if let d = f.duration { LabeledContent("Fahrzeit laut Plan", value: Format.duration(d)) }
            if let v = f.speed {
                LabeledContent("Geschwindigkeit",
                               value: "\(v.formatted(.number.precision(.fractionLength(1)))) m/s · \(Format.speed(v))")
            }
            if let c = f.capacity { LabeledContent("Kapazität", value: "\(Int(c)) Pers./h") }
            if l.heated == true { LabeledContent("Sitzheizung", value: "ja") }
            if l.bubble == true { LabeledContent("Wetterschutzhaube", value: "ja") }
        }
    }

    // MARK: Deine Werte

    @ViewBuilder
    private func yourPisteStats(_ s: ElementStats) -> some View {
        Section("Deine Zeiten") {
            if let best = s.fastestTime { record("Schnellste Zeit", Format.duration(best.duration), best.start) }
            if let avg = s.averageTime { LabeledContent("Ø Zeit", value: Format.duration(avg)) }
            if let top = s.topSpeed { record("Höchstgeschwindigkeit", Format.speed(top.maxSpeed), top.start) }
            if let fast = s.fastestAverage { record("Bestes Ø-Tempo", Format.speed(fast.averageSpeed), fast.start) }
            LabeledContent("Insgesamt gefahren", value: Format.distance(s.totalDistance))
            firstAndLast(s)
        }
    }

    @ViewBuilder
    private func yourLiftStats(_ s: ElementStats) -> some View {
        Section("Deine Liftfahrten") {
            if let t = s.averageRideTime { LabeledContent("Ø Fahrzeit", value: Format.duration(t)) }
            if let w = s.averageWait { LabeledContent("Ø Wartezeit", value: Format.duration(w)) }
            if let w = s.longestWait, w > 0 { LabeledContent("Längste Wartezeit", value: Format.duration(w)) }
            LabeledContent("Höhenmeter bergauf", value: Format.altitude(s.totalAscent))
            firstAndLast(s)
        }
    }

    @ViewBuilder
    private func firstAndLast(_ s: ElementStats) -> some View {
        if let first = s.firstRide {
            LabeledContent("Erste Fahrt", value: Self.dateTime(first.start))
        }
        if let last = s.lastRide, s.count > 1 {
            LabeledContent("Letzte Fahrt", value: Self.dateTime(last.start))
        }
    }

    /// Bestwert mit Datum darunter.
    private func record(_ title: LocalizedStringKey, _ value: String, _ date: Date) -> some View {
        LabeledContent {
            VStack(alignment: .trailing, spacing: 2) {
                Text(value).foregroundStyle(Theme.goldGradient).monospacedDigit()
                Text(date.formatted(Self.dayFormat)).font(.caption2).foregroundStyle(Theme.textTertiary)
            }
        } label: {
            Text(title)
        }
    }

    @ViewBuilder
    private func rides(_ stats: ElementStats) -> some View {
        Section {
            ForEach(stats.rides.prefix(Self.rideLimit)) { ride in
                NavigationLink(value: ride.dayID) {
                    ElementRideRow(ride: ride, isLift: stats.isLift, isBest: ride == stats.fastestTime && !stats.isLift)
                }
            }
        } header: {
            Text("Deine Fahrten")
        } footer: {
            if stats.count > Self.rideLimit {
                Text("Die letzten \(Self.rideLimit) von \(stats.count) Fahrten.")
            }
        }
        .accessibilityIdentifier("map.detail.rides")
    }

    /// „17. Jän. 2026“ – wie im Rest der App immer österreichisch.
    private static let dayFormat = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        .locale(Locale(identifier: "de_AT"))

    /// „17. Jän. 2026, 10:08“
    private static func dateTime(_ date: Date) -> String {
        "\(date.formatted(dayFormat)), \(date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "de_AT"))))"
    }

    private static func percent(_ value: Double) -> String {
        "\(Int(value.rounded())) %"
    }

    private func compute() -> ElementStats {
        let inputs = days.map { day in
            RecordBook.DayInput(id: day.id, date: day.startDate,
                                segments: environment.repository.segments(of: day), maxAltitude: day.maxAltitude)
        }
        return ElementStats(key: key, days: inputs)
    }
}

/// Der offizielle Pistenplan als zoombares Bild (offline).
struct PistePlanView: View {
    let resortID: String

    var body: some View {
        if let url = Bundle.main.url(forResource: "\(resortID).pistenplan", withExtension: "jpg"),
           let image = UIImage(contentsOfFile: url.path) {
            VStack(spacing: 0) {
                ZoomableImage(image: image)
                    .accessibilityIdentifier("map.plan")
                Text("Pistenplan © Silvrettaseilbahn AG / Bergbahnen Samnaun – nur für private Nutzung")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .padding(4)
            }
        } else {
            PlaceholderView(title: "Kein Pistenplan", systemImage: "photo", message: "Für dieses Skigebiet ist kein Pistenplan hinterlegt.")
        }
    }
}

/// UIScrollView mit Zoom, weil SwiftUI dafür nichts Gutes hat.
struct ZoomableImage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.delegate = context.coordinator
        scroll.backgroundColor = .systemBackground
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        scroll.addSubview(imageView)
        context.coordinator.imageView = imageView
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        context.coordinator.layout(scroll)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var imageView: UIImageView?
        private var laidOutSize: CGSize = .zero

        func layout(_ scroll: UIScrollView) {
            guard let imageView, let image = imageView.image else { return }
            DispatchQueue.main.async {
                let bounds = scroll.bounds.size
                guard bounds.width > 0, bounds != self.laidOutSize else { return }
                self.laidOutSize = bounds
                imageView.frame = CGRect(origin: .zero, size: image.size)
                scroll.contentSize = image.size
                // Anfangs ganze Höhe zeigen (der Plan ist breiter als hoch)
                let fit = bounds.height / image.size.height
                scroll.minimumZoomScale = min(bounds.width / image.size.width, fit)
                scroll.maximumZoomScale = 1.5
                scroll.zoomScale = fit
                scroll.contentOffset = CGPoint(x: (image.size.width * fit - bounds.width) / 2, y: 0)
            }
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        @objc func doubleTapped(_ g: UITapGestureRecognizer) {
            guard let scroll = g.view as? UIScrollView else { return }
            let target = scroll.zoomScale < 0.5 ? 0.8 : scroll.minimumZoomScale
            let p = g.location(in: imageView)
            let size = CGSize(width: scroll.bounds.width / target, height: scroll.bounds.height / target)
            scroll.zoom(to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}
