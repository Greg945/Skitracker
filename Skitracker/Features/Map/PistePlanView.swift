import SwiftUI
import UIKit

/// Wo man auf dem Pistenplan steht: Bildpunkt (Originalpixel) und Blickrichtung auf dem Bild.
struct PlanMarker: Equatable {
    var x: Double
    var y: Double
    /// Grad, 0 = nach oben im Bild, im Uhrzeigersinn; nil = Richtung unbekannt.
    var angle: Double?
}

/// Der offizielle Pistenplan als zoombares Bild (offline), mit eigenem Standort und Blickrichtung.
/// Die Position kommt über Passpunkte (`<id>.pistenplan.json`, `PlanProjection`) aufs Bild.
struct PistePlanView: View {
    @Environment(AppEnvironment.self) private var environment
    let resortID: String
    @State private var projection: PlanProjection?
    @State private var image: UIImage?
    @State private var centerRequest = 0

    var body: some View {
        Group {
            if let image {
                VStack(spacing: 0) {
                    ZStack(alignment: .bottomTrailing) {
                        ZoomableImage(image: image, marker: marker, centerRequest: centerRequest)
                            .accessibilityIdentifier("map.plan")
                        VStack(alignment: .trailing, spacing: 8) {
                            if let hint { Banner(text: hint, systemImage: "location.slash") }
                            if marker != nil {
                                Button {
                                    centerRequest += 1
                                } label: {
                                    Image(systemName: "location.fill")
                                        .font(.system(size: 18, weight: .semibold))
                                        .frame(width: 44, height: 44)
                                        .background(.regularMaterial, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Color.accentColor)
                                .accessibilityLabel("Zu meinem Standort")
                                .accessibilityIdentifier("plan.locate")
                            }
                        }
                        .padding(12)
                    }
                    Text("Pistenplan © Silvrettaseilbahn AG / Bergbahnen Samnaun – nur für private Nutzung")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .padding(4)
                }
            } else {
                PlaceholderView(title: "Kein Pistenplan", systemImage: "photo",
                                message: "Für dieses Skigebiet ist kein Pistenplan hinterlegt.")
            }
        }
        .task(id: resortID) { load() }
        .onAppear { environment.compass.start() }
        .onDisappear { environment.compass.stop() }
    }

    private func load() {
        if let url = Bundle.main.url(forResource: "\(resortID).pistenplan", withExtension: "jpg") {
            image = UIImage(contentsOfFile: url.path)
        }
        projection = ResortLoader().planGeoreference(resortID).flatMap(PlanProjection.init(georeference:))
    }

    /// UI-Test `-planLocation <lat>,<lon>,<heading>` setzt einen festen Standort.
    private var testLocation: (GeoPoint, Double)? {
        guard let parts = UserDefaults.standard.string(forKey: "planLocation")?.split(separator: ",").compactMap({ Double($0) }),
              parts.count == 3 else { return nil }
        return (GeoPoint(latitude: parts[0], longitude: parts[1]), parts[2])
    }

    private var marker: PlanMarker? {
        guard let projection, let image else { return nil }
        let location: GeoPoint, heading: Double?
        if let test = testLocation {
            (location, heading) = (test.0, test.1)
        } else if let l = environment.compass.location {
            (location, heading) = (l, environment.compass.heading)
        } else {
            return nil
        }
        guard projection.covers(location) else { return nil }
        let p = projection.imagePoint(location)
        let scale = Double(image.size.width) / projection.georeference.width
        return PlanMarker(x: p.x * scale, y: p.y * scale,
                          angle: heading.map { projection.imageAngle(heading: $0, at: location) })
    }

    private var hint: String? {
        if environment.compass.isDenied { return "Standort nicht erlaubt (Einstellungen → Datenschutz)." }
        if projection != nil, testLocation == nil, let l = environment.compass.location,
           projection?.covers(l) == false {
            return "Du bist außerhalb des Pistenplans."
        }
        return nil
    }
}

/// UIScrollView mit Zoom, weil SwiftUI dafür nichts Gutes hat. Mit Standort-Markierung, die beim
/// Zoomen gleich groß bleibt.
struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    var marker: PlanMarker?
    /// Zählt hoch, wenn auf die Markierung gezoomt werden soll.
    var centerRequest = 0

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
        let markerView = PlanMarkerView(frame: CGRect(x: 0, y: 0, width: 96, height: 96))
        markerView.isHidden = true
        markerView.isUserInteractionEnabled = false
        markerView.accessibilityIdentifier = "plan.marker"
        markerView.isAccessibilityElement = true
        markerView.accessibilityLabel = "Dein Standort"
        scroll.addSubview(markerView)
        context.coordinator.markerView = markerView
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        let c = context.coordinator
        c.marker = marker
        c.layout(scroll)
        c.placeMarker(in: scroll)
        if centerRequest != c.handledCenterRequest {
            c.handledCenterRequest = centerRequest
            c.zoomToMarker(in: scroll)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var imageView: UIImageView?
        var markerView: PlanMarkerView?
        var marker: PlanMarker?
        var handledCenterRequest = 0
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
                self.placeMarker(in: scroll)
            }
        }

        /// Die Markierung liegt über dem Bild (nicht darin), damit sie beim Zoomen nicht mitwächst.
        func placeMarker(in scroll: UIScrollView) {
            guard let markerView else { return }
            guard let m = marker else { markerView.isHidden = true; return }
            markerView.isHidden = false
            markerView.center = CGPoint(x: m.x * scroll.zoomScale, y: m.y * scroll.zoomScale)
            markerView.angle = m.angle
            scroll.bringSubviewToFront(markerView)
        }

        func zoomToMarker(in scroll: UIScrollView) {
            guard let m = marker else { return }
            let zoom = max(scroll.zoomScale, 0.6)
            let size = CGSize(width: scroll.bounds.width / zoom, height: scroll.bounds.height / zoom)
            scroll.zoom(to: CGRect(x: m.x - size.width / 2, y: m.y - size.height / 2,
                                   width: size.width, height: size.height), animated: true)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) { placeMarker(in: scrollView) }

        @objc func doubleTapped(_ g: UITapGestureRecognizer) {
            guard let scroll = g.view as? UIScrollView else { return }
            let target = scroll.zoomScale < 0.5 ? 0.8 : scroll.minimumZoomScale
            let p = g.location(in: imageView)
            let size = CGSize(width: scroll.bounds.width / target, height: scroll.bounds.height / target)
            scroll.zoom(to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}

/// Blauer Punkt mit Blickrichtungs-Kegel wie in Apple Karten.
final class PlanMarkerView: UIView {
    var angle: Double? {
        didSet {
            guard angle != oldValue else { return }
            cone.isHidden = angle == nil
            cone.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat((angle ?? 0) * .pi / 180)))
        }
    }

    private let cone = CAGradientLayer()
    private let dot = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        let blue = UIColor.systemBlue
        cone.colors = [blue.withAlphaComponent(0.55).cgColor, blue.withAlphaComponent(0).cgColor]
        cone.type = .radial
        cone.startPoint = CGPoint(x: 0.5, y: 0.5)
        cone.endPoint = CGPoint(x: 1, y: 1)
        let mask = CAShapeLayer()
        let r = frame.width / 2
        let path = UIBezierPath()
        path.move(to: CGPoint(x: r, y: r))
        // Kegel 70° breit, nach oben (−90°) zeigend; gedreht wird die ganze Ebene.
        path.addArc(withCenter: CGPoint(x: r, y: r), radius: r, startAngle: -.pi / 2 - 0.61,
                    endAngle: -.pi / 2 + 0.61, clockwise: true)
        path.close()
        mask.path = path.cgPath
        cone.frame = bounds
        cone.mask = mask
        cone.isHidden = true
        layer.addSublayer(cone)

        let d: CGFloat = 18
        dot.path = UIBezierPath(ovalIn: CGRect(x: r - d / 2, y: r - d / 2, width: d, height: d)).cgPath
        dot.fillColor = blue.cgColor
        dot.strokeColor = UIColor.white.cgColor
        dot.lineWidth = 3
        dot.shadowColor = UIColor.black.cgColor
        dot.shadowOpacity = 0.3
        dot.shadowRadius = 2
        dot.shadowOffset = .zero
        layer.addSublayer(dot)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

#Preview {
    PistePlanView(resortID: "ischgl")
        .environment(AppEnvironment.preview)
}
