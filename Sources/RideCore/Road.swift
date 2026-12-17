import Foundation

public struct GeoPoint: Codable, Equatable {
    public var lat: Double
    public var lon: Double
    public init(lat: Double, lon: Double) { self.lat = lat; self.lon = lon }

    public func distance(to other: Self) -> Double {
        let rad = Double.pi / 180
        let a = pow(sin((other.lat - lat) * rad / 2), 2)
            + cos(lat * rad) * cos(other.lat * rad) * pow(sin((other.lon - lon) * rad / 2), 2)
        return 12_742_000 * asin(sqrt(min(1, max(0, a))))
    }

    func bearing(to other: Self) -> Double {
        let rad = Double.pi / 180
        let delta = (other.lon - lon) * rad
        let y = sin(delta) * cos(other.lat * rad)
        let x = cos(lat * rad) * sin(other.lat * rad) - sin(lat * rad) * cos(other.lat * rad) * cos(delta)
        return (atan2(y, x) / rad + 360).truncatingRemainder(dividingBy: 360)
    }
}

public struct Place: Codable, Identifiable, Equatable {
    public let id: String
    public var name: String
    public var detail: String
    public var symbol: String
    public var point: GeoPoint
    public init(id: String, name: String, detail: String, symbol: String = "mappin", point: GeoPoint) {
        self.id = id; self.name = name; self.detail = detail; self.symbol = symbol; self.point = point
    }
}

public struct Road: Codable, Equatable, Identifiable {
    public enum Source: String, Codable { case starter, apple }
    public let origin: Place
    public let destination: Place
    public let meters: Double
    public let drivingSeconds: Double
    public let points: [GeoPoint]
    public let source: Source
    public var id: String { origin.id + "/" + destination.id }
    public init?(origin: Place, destination: Place, meters: Double, drivingSeconds: Double, points: [GeoPoint], source: Source) {
        guard points.count >= 2, meters > 0, drivingSeconds.isFinite, drivingSeconds > 0 else { return nil }
        self.origin = origin; self.destination = destination; self.meters = meters
        self.drivingSeconds = drivingSeconds; self.points = points; self.source = source
    }
}

/// Distances are prepared once per route. Sampling by length keeps speed consistent
/// through dense intersections and sparsely sampled stretches of highway.
public struct RoadTrack {
    private let points: [GeoPoint]
    private let lengths: [Double]

    public init(_ road: Road) {
        var points = [road.points[0]]
        var lengths: [Double] = [0]
        for point in road.points.dropFirst() {
            let distance = points[points.count - 1].distance(to: point)
            if distance > 0 {
                points.append(point)
                lengths.append(lengths[lengths.count - 1] + distance)
            }
        }
        self.points = points; self.lengths = lengths
    }

    func line(from start: Double, to end: Double) -> [GeoPoint] {
        guard start < end, let total = lengths.last else { return [] }
        let a = total * start, b = total * end
        return [position(at: start).point] + points.indices.compactMap {
            lengths[$0] > a && lengths[$0] < b ? points[$0] : nil
        } + [position(at: end).point]
    }

    public func position(at fraction: Double) -> (point: GeoPoint, heading: Double) {
        guard points.count > 1 else { return (points[0], 0) }
        let target = min(1, max(0, fraction)) * lengths[lengths.count - 1]
        var low = 1, high = lengths.count - 1
        while low < high {
            let mid = (low + high) / 2
            if lengths[mid] < target { low = mid + 1 } else { high = mid }
        }
        let a = points[low - 1], b = points[low]
        let amount = (target - lengths[low - 1]) / (lengths[low] - lengths[low - 1])
        let delta = (b.lon - a.lon + 540).truncatingRemainder(dividingBy: 360) - 180
        let lon = (a.lon + amount * delta + 540).truncatingRemainder(dividingBy: 360) - 180
        if target == 0 { return (points[0], a.bearing(to: b)) }
        if target >= lengths[lengths.count - 1] { return (b, a.bearing(to: b)) }
        return (.init(lat: a.lat + amount * (b.lat - a.lat), lon: lon), a.bearing(to: b))
    }
}

public struct RoadAtlas {
    public let places: [Place]
    public let roads: [Road]
    private struct File: Decodable {
        let places: [Place]
        let routes: [Entry]
        struct Entry: Decodable {
            let start, end: String
            let meters, seconds: Double
            let geometry: [[Double]]
        }
    }

    public init() throws { try self.init(resource: "StarterRoads") }

    init(resource: String) throws {
        let url = JourneyCatalog.asset(resource, extension: "json")
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        let lookup = Dictionary(uniqueKeysWithValues: file.places.map { ($0.id, $0) })
        places = file.places
        roads = try file.routes.map { entry in
            let points: [GeoPoint] = try entry.geometry.map {
                guard $0.count == 2 else { throw CocoaError(.fileReadCorruptFile) }
                return GeoPoint(lat: $0[1], lon: $0[0])
            }
            guard let a = lookup[entry.start], let b = lookup[entry.end],
                  let road = Road(origin: a, destination: b, meters: entry.meters, drivingSeconds: entry.seconds, points: points, source: .starter)
            else { throw CocoaError(.fileReadCorruptFile) }
            return road
        }
    }

    public func suggestions(from origin: Place, minutes: Int) -> [Road] {
        roads.filter { $0.origin.id == origin.id }.sorted {
            abs($0.drivingSeconds - Double(minutes * 60)) < abs($1.drivingSeconds - Double(minutes * 60))
        }
    }
}
