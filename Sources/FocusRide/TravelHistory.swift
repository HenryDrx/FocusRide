import SwiftUI
import MapKit
import RideCore

struct TravelHistory {
    enum Entry: Identifiable {
        case daily(DailyDrive), session(TripEntry), free(Arrival)

        var id: UUID {
            switch self {
            case .daily(let drive): return drive.id
            case .session(let entry): return entry.id
            case .free(let visit): return visit.id
            }
        }

        var date: Date {
            switch self {
            case .daily(let drive): return drive.closedAt ?? .distantFuture
            case .session(let entry): return entry.parked
            case .free(let visit): return visit.arrived
            }
        }
    }
    var entries: [Entry] = []
    var seconds = 0.0, meters = 0.0
    var laps = 0
    var visited = Set<String>()
    var lines: [[GeoPoint]] = []
    var postcards: [CollectedPostcard] = []

    private mutating func record(_ stops: [Place], on date: Date) {
        for place in stops {
            visited.insert(place.id)
            guard let photo = DiscoveryPhoto.find(place.id) else { continue }
            if let prior = postcards.firstIndex(where: { $0.id == photo.file }) {
                guard date < postcards[prior].date else { continue }
                postcards.remove(at: prior)
            }
            postcards.append(CollectedPostcard(place: place, photo: photo, date: date))
        }
    }

    @MainActor init(_ model: RideModel) {
        for visit in model.journal.visits {
            entries.append(.free(visit))
            seconds += visit.focusSeconds; meters += visit.meters
            record([visit.destination], on: visit.arrived)
            if let trail = visit.trail { lines.append(trail) }
        }
        for entry in model.journal.expedition?.entries ?? [] {
            entries.append(.session(entry))
            seconds += entry.focusSeconds
            guard let route = model.journey(entry.routeID) else { continue }
            meters += route.totalMeters(at: entry.endPosition) - route.totalMeters(at: entry.startPosition)
            if route.info.mode == .endurance {
                laps += Int(entry.endPosition / route.road.drivingSeconds) - Int(entry.startPosition / route.road.drivingSeconds)
            }
            record(route.passed(from: entry.startPosition, through: entry.endPosition), on: entry.parked)
            lines += route.trails(from: entry.startPosition, through: entry.endPosition)
        }
        for daily in model.journal.dailyDrives {
            entries.append(.daily(daily))
            seconds += daily.workSeconds
            guard let route = model.journey(daily.routeID) else { continue }
            meters += route.totalMeters(at: daily.position) - route.totalMeters(at: daily.startPosition)
            record(route.passed(from: daily.startPosition, through: daily.position), on: daily.day.start)
            lines += route.trails(from: daily.startPosition, through: daily.position)
        }
        entries.sort { $0.date > $1.date }
        postcards.sort { $0.date > $1.date }
    }
}

struct TravelMap: NSViewRepresentable {
    let lines: [[GeoPoint]]
    func makeCoordinator() -> Renderer { Renderer() }
    func makeNSView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        let config = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        config.pointOfInterestFilter = .excludingAll; map.preferredConfiguration = config
        map.showsZoomControls = true
        var bounds = MKMapRect.null
        for line in lines where line.count >= 2 {
            let coords = line.map(\.coordinate)
            let poly = MKPolyline(coordinates: coords,count: coords.count)
            map.addOverlay(poly); bounds = bounds.union(poly.boundingMapRect)
        }
        if !bounds.isNull {
            map.setVisibleMapRect(bounds.insetBy(dx: -1600, dy: -1600), edgePadding: .init(top: 18,left: 20,bottom: 18,right: 20), animated: false)
        }
        return map
    }
    func updateNSView(_ nsView: MKMapView, context: Context) {}
    final class Renderer: NSObject, MKMapViewDelegate {
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.strokeColor = .systemBlue; renderer.lineWidth = 4; renderer.lineCap = .round
            return renderer
        }
    }
}
