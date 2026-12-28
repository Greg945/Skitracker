import SwiftUI
import UIKit

/// Wo man auf dem Pistenplan steht: Bildpunkt (Originalpixel) und Blickrichtung auf dem Bild.
struct PlanMarker: Equatable {
    var x: Double
    var y: Double
    /// Grad, 0 = nach oben im Bild, im Uhrzeigersinn; nil = Richtung unbekannt.
    var angle: Double?
}

/// Ein Freund auf dem Pistenplan (Bildpunkt in Originalpixeln).
struct PlanFriendMarker: Equatable, Identifiable {
    var id: String
    var x: Double
    var y: Double
    var initial: String
    var name: String
    var color: String
}

/// Eine aufgemalte Pistennummer, deren Piste gerade sonnig ist (Bildpunkt in Originalpixeln).
struct PlanSunMarker: Equatable {
    var x: Double
    var y: Double
}

/// Der offizielle Pistenplan als zoombares Bild (offline), mit eigenem Standort und Blickrichtung.
/// Nummern sonniger Pisten sind markiert; Antippen einer Nummer öffnet das Pistenblatt.
/// Die Position kommt über Passpunkte (`<id>.pistenplan.json`, `PlanProjection`) aufs Bild.
struct PistePlanView: View {
    @Environment(AppEnvironment.self) private var environment
    let resortID: String
    /// Zählt hoch, wenn zum eigenen Standort gesprungen werden soll (Knopf auf „Heute“).
    var centerRequest = 0
    /// Vollbild: Der Plan füllt immer die ganze Fläche, bis unter Statusleiste und Rand.
    var fillsScreen = false
    /// Gruppe der angetippten Piste; ihre Nummern bekommen einen Ring.
    var selected: String?
    /// Ob der eigene Standort auf dem Plan liegt. Nur dann gibt es dort den Standort-Knopf, sonst keinen Hinweis.
    var isLocated: Binding<Bool> = .constant(false)
    var onSelect: (MapSelection) -> Void = { _ in }
    @State private var projection: PlanProjection?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                ZoomableImage(image: image, marker: marker, friends: friendMarkers, sunny: sunMarkers, closed: closedMarkers,
                              selected: selectedMarkers, centerRequest: centerRequest, fillsScreen: fillsScreen, onTap: select)
                    .accessibilityIdentifier("map.plan")
            } else {
                PlaceholderView(title: "Kein Pistenplan", systemImage: "photo",
                                message: "Für dieses Skigebiet ist kein Pistenplan hinterlegt.")
            }
        }
        .task(id: resortID) { load() }
        .onChange(of: marker != nil, initial: true) { _, located in isLocated.wrappedValue = located }
        .sunUpdates()
        .onAppear { environment.compass.start(); environment.crew.startLive() }
        .onDisappear { environment.compass.stop(); environment.crew.stopLive() }
    }

    /// Nummern der Pisten, die gerade überwiegend in der Sonne liegen.
    private var sunMarkers: [PlanSunMarker] {
        guard environment.sun.isOn, let snapshot = environment.sun.snapshot, snapshot.resortID == resortID,
              let georeference = projection?.georeference, let image else { return [] }
        let scale = Double(image.size.width) / georeference.width
        return (georeference.labels ?? []).filter { snapshot.sunnyGroups.contains($0.groupKey) }
            .map { PlanSunMarker(x: $0.x * scale, y: $0.y * scale) }
    }

    /// Nummern der heute ganz geschlossenen Pisten.
    private var closedMarkers: [PlanSunMarker] {
        guard let closed = environment.status.fresh?.closedGroups, let georeference = projection?.georeference, let image else { return [] }
        let scale = Double(image.size.width) / georeference.width
        return (georeference.labels ?? []).filter { closed.contains($0.groupKey) }
            .map { PlanSunMarker(x: $0.x * scale, y: $0.y * scale) }
    }

    /// Nummern der angetippten Piste.
    private var selectedMarkers: [PlanSunMarker] {
        guard let selected, let georeference = projection?.georeference, let image else { return [] }
        let scale = Double(image.size.width) / georeference.width
        return (georeference.labels ?? []).filter { $0.groupKey == selected }.map { PlanSunMarker(x: $0.x * scale, y: $0.y * scale) }
    }

    static func attribution() -> String { String(localized: "Pistenplan © Silvrettaseilbahn AG / Bergbahnen Samnaun, nur für private Nutzung") }

    /// Fangradius um eine Pistennummer, pt.
    private static let tapRadius = 30.0

    /// Antippen: die nächste Pistennummer öffnet ihr Blatt.
    private func select(at point: CGPoint, zoom: CGFloat) {
        guard let georeference = projection?.georeference, let image, let resort = environment.resort(id: resortID) else { return }
        let scale = Double(image.size.width) / georeference.width
        guard let label = georeference.label(atX: point.x / scale, y: point.y / scale, radius: Self.tapRadius / zoom / scale),
              let piste = resort.piste(forGroup: label.groupKey) else { return }
        onSelect(.piste(piste))
    }

    /// Freunde mit Position auf dem Plan.
    private var friendMarkers: [PlanFriendMarker] {
        guard let projection, let image else { return [] }
        let scale = Double(image.size.width) / projection.georeference.width
        return environment.friendPins.compactMap { pin in
            guard projection.covers(pin.point) else { return nil }
            let p = projection.imagePoint(pin.point)
            return PlanFriendMarker(id: pin.id, x: p.x * scale, y: p.y * scale, initial: pin.initial, name: pin.name, color: pin.color)
        }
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
}

/// Meldet, wenn sich die Fläche ändert. SwiftUI ruft `updateUIView` dafür nicht verlässlich auf: Dann blieb der Plan in voller Größe
/// stehen, und man sah nur den Himmel am oberen Rand.
private final class PlanScrollView: UIScrollView {
    var onResize: (UIScrollView) -> Void = { _ in }
    private var size = CGSize.zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != size else { return }
        size = bounds.size
        onResize(self)
    }
}

/// UIScrollView mit Zoom, weil SwiftUI dafür nichts Gutes hat. Mit Standort-Markierung, die beim
/// Zoomen gleich groß bleibt.
struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    var marker: PlanMarker?
    var friends: [PlanFriendMarker] = []
    var sunny: [PlanSunMarker] = []
    var closed: [PlanSunMarker] = []
    var selected: [PlanSunMarker] = []
    /// Zählt hoch, wenn auf die Markierung gezoomt werden soll.
    var centerRequest = 0
    var fillsScreen = false
    /// Einfacher Tipp: Bildpunkt und aktueller Zoom.
    var onTap: (CGPoint, CGFloat) -> Void = { _, _ in }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = PlanScrollView()
        scroll.onResize = { [weak coordinator = context.coordinator] in coordinator?.layout($0) }
        scroll.delegate = context.coordinator
        scroll.backgroundColor = .systemBackground
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        scroll.addSubview(imageView)
        context.coordinator.imageView = imageView
        imageView.layer.addSublayer(context.coordinator.sunLayer)
        imageView.layer.addSublayer(context.coordinator.closedLayer)
        imageView.layer.addSublayer(context.coordinator.selectedLayer)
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
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.require(toFail: doubleTap)
        scroll.addGestureRecognizer(tap)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        let c = context.coordinator
        c.marker = marker
        c.friends = friends
        c.onTap = onTap
        c.setFillsScreen(fillsScreen, in: scroll)
        if c.sunny != sunny || c.closed != closed {
            c.sunny = sunny
            c.closed = closed
            c.drawSun(zoom: scroll.zoomScale)
        }
        if c.selected != selected {
            c.selected = selected
            c.drawSun(zoom: scroll.zoomScale)
            c.revealSelected(in: scroll)
        }
        c.placeMarker(in: scroll)
        c.placeFriends(in: scroll)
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
        var friends: [PlanFriendMarker] = []
        var sunny: [PlanSunMarker] = []
        var closed: [PlanSunMarker] = []
        var selected: [PlanSunMarker] = []
        var onTap: (CGPoint, CGFloat) -> Void = { _, _ in }
        /// Ringe um die Nummern sonniger Pisten, im Bild (wandern und zoomen mit).
        let sunLayer: CAShapeLayer = {
            let layer = CAShapeLayer()
            // durchscheinend, weil Buchstaben („14a“) neben der Nummer unter dem Ring liegen
            layer.fillColor = UIColor(Theme.sunMark).withAlphaComponent(0.72).cgColor
            layer.strokeColor = UIColor(Theme.ink).cgColor
            layer.fillRule = .evenOdd
            return layer
        }()
        /// Kreuz über den Nummern geschlossener Pisten.
        let closedLayer: CAShapeLayer = {
            let layer = CAShapeLayer()
            layer.fillColor = nil
            layer.strokeColor = UIColor(Theme.ink).cgColor
            layer.lineCap = .round
            return layer
        }()
        /// Kräftiger Ring um die Nummern der angetippten Piste (gewählt ist immer Kobalt).
        let selectedLayer: CAShapeLayer = {
            let layer = CAShapeLayer()
            layer.fillColor = nil
            layer.strokeColor = UIColor(Theme.cobalt).cgColor
            return layer
        }()
        private var friendViews: [String: UIView] = [:]
        var handledCenterRequest = 0
        private var laidOutSize: CGSize = .zero
        private var fillsScreen = false

        /// Im Vollbild lässt sich der Plan nicht kleiner zoomen und nicht über seinen Rand ziehen, sonst wären leere Streifen zu sehen.
        func setFillsScreen(_ fills: Bool, in scroll: UIScrollView) {
            guard fills != fillsScreen else { return }
            fillsScreen = fills
            scroll.contentInsetAdjustmentBehavior = fills ? .never : .automatic
            scroll.bounces = !fills
            scroll.bouncesZoom = !fills
            applyZoomLimits(to: scroll)
            guard fills, laidOutSize != .zero else { return }
            if scroll.zoomScale < scroll.minimumZoomScale { scroll.zoomScale = scroll.minimumZoomScale }
            let size = scroll.contentSize, offset = scroll.contentOffset
            scroll.contentOffset = CGPoint(x: min(max(0, offset.x), max(0, size.width - scroll.bounds.width)),
                                           y: min(max(0, offset.y), max(0, size.height - scroll.bounds.height)))
        }

        private func applyZoomLimits(to scroll: UIScrollView) {
            guard let image = imageView?.image, scroll.bounds.height > 0 else { return }
            let width = scroll.bounds.width / image.size.width, height = scroll.bounds.height / image.size.height
            scroll.minimumZoomScale = fillsScreen ? max(width, height) : min(width, height)
            scroll.maximumZoomScale = 1.5
        }

        func layout(_ scroll: UIScrollView) {
            guard let imageView, let image = imageView.image else { return }
            let bounds = scroll.bounds.size
            guard bounds.width > 0, bounds != laidOutSize else { return }
            let old = laidOutSize, isFirst = old == .zero
            laidOutSize = bounds
            // Anfangs ganze Höhe zeigen (der Plan ist breiter als hoch)
            let fit = bounds.height / image.size.height
            applyZoomLimits(to: scroll)
            if isFirst {
                imageView.frame = CGRect(origin: .zero, size: image.size)
                scroll.contentSize = image.size
                scroll.zoomScale = fit
                scroll.contentOffset = CGPoint(x: (image.size.width * fit - bounds.width) / 2, y: 0)
            } else {
                // Fläche hat sich geändert: Ausschnitt behalten. Den Rahmen des Bilds nie neu setzen, solange es gezoomt ist,
                // sonst erscheint es in voller Größe und man sieht nur Himmel.
                let zoom = scroll.zoomScale, showedAll = abs(zoom - old.height / image.size.height) < 0.001
                let center = CGPoint(x: (scroll.contentOffset.x + old.width / 2) / zoom, y: (scroll.contentOffset.y + old.height / 2) / zoom)
                scroll.zoomScale = showedAll ? fit : max(zoom, scroll.minimumZoomScale)
                let new = scroll.zoomScale
                scroll.contentOffset = CGPoint(x: min(max(0, center.x * new - bounds.width / 2), max(0, image.size.width * new - bounds.width)),
                                               y: min(max(0, center.y * new - bounds.height / 2), max(0, image.size.height * new - bounds.height)))
            }
            placeMarker(in: scroll)
            drawSun(zoom: scroll.zoomScale)
        }

        /// Ring um jede sonnige Nummer: innen frei, damit sie lesbar bleibt; herausgezoomt mindestens 7 pt groß.
        func drawSun(zoom: CGFloat) {
            guard zoom > 0 else { return }
            let inner: CGFloat = 19, outer = max(34, 7 / zoom)
            let path = CGMutablePath()
            for m in sunny {
                for r in [inner, outer] { path.addEllipse(in: CGRect(x: m.x - r, y: m.y - r, width: 2 * r, height: 2 * r)) }
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            sunLayer.path = path
            sunLayer.lineWidth = 1.2 / zoom
            let cross = CGMutablePath(), arm = max(22, 6 / zoom)
            for m in closed {
                cross.move(to: CGPoint(x: m.x - arm, y: m.y - arm)); cross.addLine(to: CGPoint(x: m.x + arm, y: m.y + arm))
                cross.move(to: CGPoint(x: m.x + arm, y: m.y - arm)); cross.addLine(to: CGPoint(x: m.x - arm, y: m.y + arm))
            }
            closedLayer.path = cross
            closedLayer.lineWidth = max(6, 2 / zoom)
            let rings = CGMutablePath(), radius = max(36, 14 / zoom)
            for m in selected { rings.addEllipse(in: CGRect(x: m.x - radius, y: m.y - radius, width: 2 * radius, height: 2 * radius)) }
            selectedLayer.path = rings
            selectedLayer.lineWidth = max(12, 5 / zoom)
            CATransaction.commit()
        }

        /// Solange das Blatt offen ist, lässt sich der Plan weiter hochschieben, und die Nummer rückt darüber.
        func revealSelected(in scroll: UIScrollView) {
            let height = scroll.bounds.height
            scroll.contentInset.bottom = selected.isEmpty ? 0 : height * MapHighlight.sheetFraction
            let zoom = scroll.zoomScale, offset = scroll.contentOffset
            if selected.isEmpty {
                let lowest = max(0, scroll.contentSize.height - height)
                if offset.y > lowest { scroll.setContentOffset(CGPoint(x: offset.x, y: lowest), animated: true) }
                return
            }
            let center = CGPoint(x: offset.x + scroll.bounds.width / 2, y: offset.y + height / 3)
            guard let m = selected.min(by: { hypot($0.x * zoom - center.x, $0.y * zoom - center.y) < hypot($1.x * zoom - center.x, $1.y * zoom - center.y) }) else { return }
            let y = m.y * zoom - offset.y
            if y > height * (1 - MapHighlight.sheetFraction) - 40 {
                scroll.setContentOffset(CGPoint(x: offset.x, y: m.y * zoom - height * 0.35), animated: true)
            }
        }

        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let scroll = g.view as? UIScrollView, let imageView else { return }
            onTap(g.location(in: imageView), scroll.zoomScale)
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

        /// Freunde als runde Sticker mit Anfangsbuchstabe und Name darunter.
        func placeFriends(in scroll: UIScrollView) {
            for (id, view) in friendViews where !friends.contains(where: { $0.id == id }) {
                view.removeFromSuperview(); friendViews[id] = nil
            }
            for f in friends {
                let view = friendViews[f.id] ?? makeFriendView(f, in: scroll)
                view.center = CGPoint(x: f.x * scroll.zoomScale, y: f.y * scroll.zoomScale + 10)
                scroll.bringSubviewToFront(view)
            }
        }

        private func makeFriendView(_ f: PlanFriendMarker, in scroll: UIScrollView) -> UIView {
            let container = UIView(frame: CGRect(x: 0, y: 0, width: 80, height: 54))
            container.isUserInteractionEnabled = false
            let dot = UILabel(frame: CGRect(x: 25, y: 0, width: 30, height: 30))
            dot.text = f.initial
            dot.textAlignment = .center
            dot.font = .systemFont(ofSize: 15, weight: .heavy)
            dot.textColor = .white
            dot.backgroundColor = UIColor(Color(hexString: f.color))
            dot.layer.cornerRadius = 15
            dot.layer.borderColor = UIColor.white.cgColor
            dot.layer.borderWidth = 3
            dot.clipsToBounds = true
            let name = UILabel(frame: CGRect(x: 0, y: 32, width: 80, height: 20))
            name.text = f.name
            name.textAlignment = .center
            name.font = .systemFont(ofSize: 12, weight: .bold)
            name.textColor = UIColor(Theme.ink)
            name.backgroundColor = UIColor(Theme.marker)
            name.layer.cornerRadius = 10
            name.clipsToBounds = true
            name.sizeToFit()
            name.frame = CGRect(x: (80 - name.bounds.width - 12) / 2, y: 32, width: name.bounds.width + 12, height: 20)
            container.addSubview(dot)
            container.addSubview(name)
            container.accessibilityIdentifier = "plan.friend.\(f.id)"
            container.isAccessibilityElement = true
            container.accessibilityLabel = f.name
            scroll.addSubview(container)
            friendViews[f.id] = container
            return container
        }

        func zoomToMarker(in scroll: UIScrollView) {
            guard let m = marker else { return }
            let zoom = max(scroll.zoomScale, 0.6)
            let size = CGSize(width: scroll.bounds.width / zoom, height: scroll.bounds.height / zoom)
            scroll.zoom(to: CGRect(x: m.x - size.width / 2, y: m.y - size.height / 2,
                                   width: size.width, height: size.height), animated: true)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            placeMarker(in: scrollView)
            placeFriends(in: scrollView)
            drawSun(zoom: scrollView.zoomScale)
        }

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
