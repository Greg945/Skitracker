import SwiftData
import SwiftUI

/// Detailblatt für eine angetippte Piste oder einen Lift, inkl. „wie oft gefahren“.
struct ElementDetailSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive }) private var days: [SkiDayRecord]
    let selection: MapSelection
    @State private var timesRidden: Int?

    var body: some View {
        NavigationStack {
            List {
                Group {
                    switch selection {
                    case .piste(let p): piste(p)
                    case .lift(let l): lift(l)
                    }
                    Section("Deine Fahrten") {
                        LabeledContent("So oft gefahren", value: timesRidden.map { "\($0)×" } ?? "…")
                    }
                }
                .themedRow()
            }
            .appScreen()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .task { timesRidden = count() }
        }
        .accessibilityIdentifier("map.detail")
    }

    private var title: String {
        switch selection {
        case .piste(let p): p.title
        case .lift(let l): l.title
        }
    }

    @ViewBuilder
    private func piste(_ p: Piste) -> some View {
        Section("Piste") {
            if let ref = p.ref { LabeledContent("Nummer", value: ref) }
            if let name = p.name { LabeledContent("Name", value: name) }
            LabeledContent("Schwierigkeit", value: p.difficulty.title)
            if p.isConnection { LabeledContent("Art", value: "Skiweg / Verbindung") }
            if !p.isArea { LabeledContent("Länge dieses Abschnitts", value: Format.distance(p.length)) }
            if let top = p.maxElevation, let bottom = p.minElevation {
                LabeledContent("Höhe", value: "\(Format.altitude(top)) → \(Format.altitude(bottom))")
                LabeledContent("Höhenunterschied", value: Format.altitude(top - bottom))
            }
        }
    }

    @ViewBuilder
    private func lift(_ l: Lift) -> some View {
        Section("Lift") {
            if let ref = l.ref { LabeledContent("Nummer", value: ref) }
            LabeledContent("Typ", value: l.kind.title)
            LabeledContent("Länge", value: Format.distance(l.length))
            if let bottom = l.bottomElevation, let top = l.topElevation {
                LabeledContent("Tal → Berg", value: "\(Format.altitude(bottom)) → \(Format.altitude(top))")
                LabeledContent("Höhenunterschied", value: Format.altitude(top - bottom))
            }
            if let d = l.duration { LabeledContent("Fahrzeit", value: Format.duration(d)) }
            if let c = l.capacity { LabeledContent("Kapazität", value: "\(Int(c)) Pers./h") }
            if l.heated == true { LabeledContent("Sitzheizung", value: "ja") }
            if l.bubble == true { LabeledContent("Wetterschutzhaube", value: "ja") }
        }
    }

    private func count() -> Int {
        let key: String
        switch selection {
        case .piste(let p): key = p.groupKey
        case .lift(let l): key = l.groupKey
        }
        return days.reduce(0) { total, day in
            let summary = DaySummary(segments: environment.repository.segments(of: day))
            return total + (summary.pisteCounts[key] ?? summary.liftCounts[key] ?? 0)
        }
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
