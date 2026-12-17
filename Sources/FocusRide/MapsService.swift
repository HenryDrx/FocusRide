import MapKit
import RideCore

extension GeoPoint {
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
    init(_ coordinate: CLLocationCoordinate2D) { self.init(lat: coordinate.latitude, lon: coordinate.longitude) }
}

@MainActor enum MapsService {
    static func item(_ place: Place) -> MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: place.point.coordinate))
        item.name = place.name
        return item
    }

    static func search(_ text: String, near origin: Place, radius: Double = 70_000) async throws -> [Place] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.region = .init(center: origin.point.coordinate, latitudinalMeters: radius, longitudinalMeters: radius)
        let operation = MKLocalSearch(request: request)
        let response = try await withTaskCancellationHandler {
            try await operation.start()
        } onCancel: { Task { @MainActor in operation.cancel() } }
        try Task.checkCancellation()
        var ids = Set<String>()
        return response.mapItems.compactMap { item in
            let mark = item.placemark
            let point = GeoPoint(mark.coordinate)
            guard CLLocationCoordinate2DIsValid(mark.coordinate), let name = item.name else { return nil }
            let id = String(format: "%.5f,%.5f", point.lat, point.lon)
            guard ids.insert(id).inserted else { return nil }
            let area = [mark.locality, mark.administrativeArea, mark.country].compactMap { $0 }.joined(separator: ", ")
            let isCity = mark.locality?.localizedCaseInsensitiveCompare(name) == .orderedSame && item.pointOfInterestCategory == nil
            return Place(id: id, name: name, detail: area, symbol: isCity ? "building.2" : "mappin", point: point)
        }
    }

    static func directions(from origin: Place, to destination: Place) async throws -> Road {
        let request = MKDirections.Request()
        request.source = item(origin); request.destination = item(destination)
        request.transportType = .automobile
        let calculation = MKDirections(request: request)
        let response = try await withTaskCancellationHandler {
            try await calculation.calculate()
        } onCancel: { Task { @MainActor in calculation.cancel() } }
        try Task.checkCancellation()
        guard let route = response.routes.first else { throw MKError(.directionsNotFound) }
        let line = route.polyline
        let coordinates = (0..<line.pointCount).map { GeoPoint(line.points()[$0].coordinate) }
        guard let road = Road(origin: origin, destination: destination, meters: route.distance,
                              drivingSeconds: route.expectedTravelTime, points: coordinates, source: .apple)
        else { throw MKError(.directionsNotFound) }
        return road
    }

    static func discover(from origin: Place, minutes: Int) async throws -> [Road] {
        let targetMeters = Double(minutes) * 550
        let places = try await search("Parks and landmarks", near: origin, radius: min(250_000, targetMeters * 3))
        let candidates = places.filter { origin.point.distance(to: $0.point) > 250 }.sorted {
            abs(origin.point.distance(to: $0.point) - targetMeters) < abs(origin.point.distance(to: $1.point) - targetMeters)
        }
        var options: [Road] = []
        for place in candidates.prefix(5) {
            try Task.checkCancellation()
            do { options.append(try await directions(from: origin, to: place)) }
            catch {
                try Task.checkCancellation()
                if (error as NSError).domain == MKErrorDomain && (error as NSError).code == MKError.directionsNotFound.rawValue { continue }
                if options.isEmpty { throw error }
                break
            }
        }
        return options.sorted { abs($0.drivingSeconds - Double(minutes * 60)) < abs($1.drivingSeconds - Double(minutes * 60)) }
    }
}
