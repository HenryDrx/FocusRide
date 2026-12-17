import SwiftUI
import MapKit
import RideCore

private let routeInk = NSColor(srgbRed: 0.12, green: 0.38, blue: 0.85, alpha: 1)
enum Paint: String, CaseIterable {
    case blue = "Alpine blue", red = "Vermilion", green = "Racing green", graphite = "Graphite", gold = "Marigold"
    var color: NSColor {
        switch self {
        case .blue: return routeInk
        case .red: return NSColor(srgbRed: 0.79, green: 0.19, blue: 0.12, alpha: 1)
        case .green: return NSColor(srgbRed: 0.06, green: 0.38, blue: 0.28, alpha: 1)
        case .graphite: return NSColor(srgbRed: 0.18, green: 0.20, blue: 0.24, alpha: 1)
        case .gold: return NSColor(srgbRed: 0.95, green: 0.58, blue: 0.08, alpha: 1)
        }
    }
}

private let stopInk = NSColor(srgbRed: 0.76, green: 0.31, blue: 0.17, alpha: 1)

private final class Pin: MKPointAnnotation {
    enum Kind { case departure, arrival, car, suggestion }
    let kind: Kind
    let place: Place
    init(_ kind: Kind, _ place: Place) {
        self.kind = kind; self.place = place; super.init(); coordinate = place.point.coordinate; title = place.name
    }
}

// MapKit owns the annotation view's transform for map positioning. Draw heading
// inside a fixed-size glyph so a timer tick cannot replace that transform.
private final class CarMarker: MKAnnotationView {
    private static let vehicles = Dictionary(uniqueKeysWithValues: Paint.allCases.map { paint in
        (paint, NSImage(size: .init(width: 32, height: 38), flipped: true) { _ in
            let body = NSBezierPath(roundedRect: NSRect(x: 8, y: 3, width: 16, height: 32), xRadius: 6, yRadius: 6)
            paint.color.setFill(); body.fill()
            NSColor.white.setStroke(); body.lineWidth = 1.5; body.stroke()
            let glass = NSBezierPath(roundedRect: NSRect(x: 10, y: 10, width: 12, height: 6), xRadius: 2, yRadius: 2)
            NSColor(calibratedRed: 0.8, green: 0.92, blue: 0.79, alpha: 1).setFill(); glass.fill()
            NSBezierPath(roundedRect: NSRect(x: 11, y: 24, width: 10, height: 4), xRadius: 1, yRadius: 1).fill()
            return true
        })
    })

    private var finish: Paint?
    private var heading = Double.nan
    private let glyph = NSHostingView(rootView: Vehicle())

    private struct Vehicle: View {
        var paint = Paint.blue
        var heading: Double = 0
        var body: some View {
            ZStack {
                Circle().fill(.white).frame(width: 40, height: 40)
                    .shadow(color: .black.opacity(0.23), radius: 3, y: 2)
                if let vehicle = CarMarker.vehicles[paint] {
                    Image(nsImage: vehicle).rotationEffect(.degrees(heading))
                }
            }.frame(width: 52, height: 52)
        }
    }

    init(pin: Pin, heading: Double, paint: Paint) {
        super.init(annotation: pin, reuseIdentifier: nil)
        frame.size = NSSize(width: 52, height: 52)
        glyph.frame = bounds
        addSubview(glyph)
        displayPriority = .required
        zPriority = .max
        collisionMode = .none
        canShowCallout = false
        setAccessibilityLabel("Your car")
        update(paint, heading: heading)
    }
    required init?(coder: NSCoder) { fatalError("CarMarker is created in code") }

    func update(_ paint: Paint, heading degrees: Double) {
        guard finish != paint || heading != degrees else { return }
        finish = paint
        heading = degrees
        glyph.rootView = Vehicle(paint: paint, heading: degrees)
    }
}

private final class FocusMarker: MKAnnotationView {
    init(pin: Pin, distance: Double) {
        super.init(annotation: pin, reuseIdentifier: nil)
        setAccessibilityLabel(pin.place.name)
        if pin.kind == .arrival {
            let badge = NSHostingView(rootView:
                Label(miles(distance), systemImage: "flag.fill")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .fixedSize()
                    .foregroundStyle(DriveInk.night).padding(.horizontal, 12).frame(height: 30)
                    .background(DriveInk.sun, in: Capsule())
                    .shadow(color: .black.opacity(0.15), radius: 3, y: 2).padding(6)
            )
            frame.size = badge.fittingSize
            badge.frame = bounds
            centerOffset = CGPoint(x: 0, y: -37)
            addSubview(badge)
            displayPriority = .required
            setAccessibilityLabel(pin.place.name + ", " + miles(distance))
            canShowCallout = true
        } else {
            let dot = NSHostingView(rootView:
                Circle().fill(DriveInk.night).strokeBorder(DriveInk.sun, lineWidth: 3)
                    .frame(width: 12, height: 12).padding(7)
            )
            frame.size = dot.fittingSize
            dot.frame = bounds
            addSubview(dot)
            displayPriority = .defaultLow
            toolTip = pin.place.name
        }
    }
    required init?(coder: NSCoder) { fatalError("FocusMarker is created in code") }
}

final class FittedMap: MKMapView {
    var viewportReady: (() -> Void)?
    private var lastSize = CGSize.zero
    override func layout() {
        super.layout()
        guard window != nil, bounds.width > 100, bounds.height > 100, bounds.size != lastSize else { return }
        lastSize = bounds.size
        DispatchQueue.main.async { [weak self] in self?.viewportReady?() }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { lastSize = .zero; needsLayout = true }
    }
}

struct RoadMap: NSViewRepresentable {
    @AppStorage("FocusRidePaint") private var paint = Paint.blue
    let origin: Place
    let road: Road?
    var progress: Double? = nil
    var follow = false
    var satellite = false
    var fitInsets = NSEdgeInsets(top: 100, left: 60, bottom: 145, right: 60)
    var guide: [Place] = []
    var selectPlace: ((Place) -> Void)? = nil
    var focus = false
    var reviewID: UUID?

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> MKMapView {
        let map = FittedMap(frame: NSRect(x: 0, y: 0, width: 900, height: 620))
        if focus { map.appearance = NSAppearance(named: .darkAqua) }
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = configuration
        map.isPitchEnabled = false; map.isRotateEnabled = false
        map.showsZoomControls = !focus; map.showsCompass = false; map.delegate = context.coordinator
        let coordinator = context.coordinator
        map.viewportReady = { [weak map, weak coordinator] in
            if let map { coordinator?.frameVisibleRoute(map) }
        }
        return map
    }
    func updateNSView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.focus = focus
        coordinator.paint = paint
        coordinator.insets = fitInsets
        coordinator.selectPlace = selectPlace
        if coordinator.satellite != satellite {
            coordinator.satellite = satellite
            if satellite { map.preferredConfiguration = MKHybridMapConfiguration(elevationStyle: .flat) }
            else {
                let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
                configuration.pointOfInterestFilter = .excludingAll
                map.preferredConfiguration = configuration
            }
        }
        coordinator.update(map, origin: origin, road: road, progress: progress, follow: follow, reviewID: reviewID)
        coordinator.showGuide(guide, on: map)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var focus = false
        var paint = Paint.blue
        var insets = NSEdgeInsets()
        var selectPlace: ((Place) -> Void)?
        var satellite = false
        private var currentOrigin: Place?
        private var guideIDs: [String] = []
        private var distance: Double = 0
        private var mapID: String?
        private var routeBounds: MKMapRect?
        private var track: RoadTrack?
        private var car: Pin?
        private var lastFollow = false
        private var lastCamera = Date.distantPast
        private var heading: Double = 0

        func update(_ map: MKMapView, origin: Place, road: Road?, progress: Double?, follow: Bool, reviewID: UUID?) {
            // Even an exact-target finish must remove the planned flag.
            let id = reviewID?.uuidString ?? road?.id ?? origin.id
            let changed = mapID != id
            if changed {
                mapID = id
                distance = road?.meters ?? 0
                map.removeOverlays(map.overlays); map.removeAnnotations(map.annotations)
                routeBounds = nil; car = nil; track = nil
                if !focus { map.addAnnotation(Pin(.departure, origin)) }
                if let road {
                    let coords = road.points.map(\.coordinate)
                    let polyline = MKPolyline(coordinates: coords, count: coords.count)
                    routeBounds = polyline.boundingMapRect; track = RoadTrack(road)
                    map.addOverlay(polyline)
                    if reviewID == nil { map.addAnnotation(Pin(.arrival, road.destination)) }
                }
                if reviewID != nil {
                    // Give short drives and a stationary car some surrounding map.
                    let parked = (road?.destination ?? origin).point.coordinate
                    let center = MKMapPoint(parked)
                    let r = 100 * MKMapPointsPerMeterAtLatitude(parked.latitude)
                    let area = MKMapRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)
                    routeBounds = routeBounds?.union(area) ?? area
                }
            }
            currentOrigin = origin
            if changed { guideIDs = [] }
            let wasFollowing = lastFollow
            lastFollow = follow
            if changed || (wasFollowing && !follow) { frameVisibleRoute(map) }
            if let progress, track != nil || reviewID != nil {
                let sample = track?.position(at: progress) ?? (point: origin.point, heading: 0)
                heading = sample.heading
                if car == nil {
                    let pin = Pin(.car, origin); pin.title = "Your car"; pin.coordinate = sample.point.coordinate
                    car = pin; map.addAnnotation(pin)
                }
                if let car {
                    let next = sample.point.coordinate
                    if car.coordinate.latitude != next.latitude || car.coordinate.longitude != next.longitude {
                        car.coordinate = next
                    }
                    if let marker = map.view(for: car) as? CarMarker {
                        marker.update(paint, heading: heading)
                    }
                }
                if follow && (!wasFollowing || changed || Date().timeIntervalSince(lastCamera) >= 3) {
                    let center = sample.point.coordinate
                    if focus {
                        frameCar(map, at: center, resetZoom: !wasFollowing || changed)
                    } else if !wasFollowing || changed {
                        map.setRegion(.init(center: center, latitudinalMeters: 2_000, longitudinalMeters: 2_000), animated: false)
                    } else { map.setCenter(center, animated: false) }
                    lastCamera = Date()
                }
            } else if let car { map.removeAnnotation(car); self.car = nil }
        }
        // Leave the timer column free when following, even as the road curves.
        private func frameCar(_ map: MKMapView, at coordinate: CLLocationCoordinate2D, resetZoom: Bool) {
            let center = MKMapPoint(coordinate)
            let side = 2000 * MKMapPointsPerMeterAtLatitude(coordinate.latitude)
            let rect = MKMapRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
            if resetZoom {
                map.setVisibleMapRect(rect, edgePadding: insets, animated: false)
            } else {
                let visible = map.visibleMapRect
                let x = visible.width * (insets.left - insets.right) / (2 * max(1, map.bounds.width))
                let y = visible.height * (insets.top - insets.bottom) / (2 * max(1, map.bounds.height))
                map.setCenter(MKMapPoint(x: center.x - x, y: center.y - y).coordinate, animated: false)
            }
        }
        func frameVisibleRoute(_ map: MKMapView) {
            guard map.window != nil, map.bounds.height > 100 else { return }
            if lastFollow, let car, focus {
                frameCar(map, at: car.coordinate, resetZoom: true)
            } else if lastFollow, let car {
                map.setRegion(.init(center: car.coordinate, latitudinalMeters: 2400, longitudinalMeters: 2400), animated: false)
            } else if let routeBounds {
                map.setVisibleMapRect(routeBounds, edgePadding: insets, animated: false)
            } else if !guideIDs.isEmpty {
                let pins = map.annotations.compactMap { $0 as? Pin }
                var bounds = MKMapRect.null
                for pin in pins {
                    let point = MKMapPoint(pin.coordinate)
                    bounds = bounds.union(MKMapRect(x: point.x, y: point.y, width: 1, height: 1))
                }
                if !bounds.isNull { map.setVisibleMapRect(bounds, edgePadding: insets, animated: false) }
            } else if let origin = currentOrigin {
                map.setRegion(.init(center: origin.point.coordinate, latitudinalMeters: 7000, longitudinalMeters: 7000), animated: false)
            }
        }
        func showGuide(_ places: [Place], on map: MKMapView) {
            let ids = places.map(\.id)
            guard ids != guideIDs else { return }
            guideIDs = ids
            map.removeAnnotations(map.annotations.compactMap { $0 as? Pin }.filter { $0.kind == .suggestion })
            map.addAnnotations(places.map { Pin(.suggestion, $0) })
            if routeBounds == nil { frameVisibleRoute(map) }
        }
        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            guard let pin = view.annotation as? Pin, pin.kind == .suggestion else { return }
            mapView.deselectAnnotation(pin, animated: false)
            selectPlace?(pin.place)
        }
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.strokeColor = focus ? DriveInk.route : routeInk
            renderer.lineWidth = focus ? 4 : 5; renderer.lineJoin = .round; renderer.lineCap = .round
            return renderer
        }
        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let pin = annotation as? Pin else { return nil }
            if pin.kind == .car {
                return CarMarker(pin: pin, heading: heading, paint: paint)
            }
            if focus { return FocusMarker(pin: pin, distance: distance) }
            let view = MKMarkerAnnotationView(annotation: pin, reuseIdentifier: nil)
            if pin.kind == .suggestion {
                view.markerTintColor = .systemGray
                view.glyphImage = NSImage(systemSymbolName: pin.place.symbol, accessibilityDescription: nil)
                view.titleVisibility = .adaptive; view.displayPriority = .defaultLow
                return view
            }
            view.markerTintColor = pin.kind == .departure ? routeInk : stopInk
            view.glyphImage = NSImage(systemSymbolName: pin.kind == .departure ? "circle.fill" : "flag.fill", accessibilityDescription: nil)
            view.titleVisibility = .visible; view.canShowCallout = true
            return view
        }
    }
}
