import Foundation

/// The versioned itinerary keeps a saved parking position stable across launches.
public struct USRoadTrip {
    public struct Stop {
        public let place: Place
        public let seconds, meters: Double
        fileprivate let shapeMeters: Double
    }
    public let info: RouteInfo
    public let road: Road
    public let stops: [Stop]
    private let track: RoadTrack

    public init() throws {
        try self.init(info: .american, legs: RoadAtlas(resource: "USLoopV1").roads)
    }

    public init(info: RouteInfo, legs: [Road]) throws {
        self.info = info
        guard let first = legs.first, let last = legs.last else { throw CocoaError(.fileReadCorruptFile) }
        var points = [first.points[0]]
        var seconds = 0.0, meters = 0.0, shape = 0.0
        var stops = [Stop(place: first.origin, seconds: 0, meters: 0, shapeMeters: 0)]
        for leg in legs {
            guard points.last == leg.points.first else { throw CocoaError(.fileReadCorruptFile) }
            for point in leg.points.dropFirst() {
                shape += points[points.count - 1].distance(to: point)
                points.append(point)
            }
            seconds += leg.drivingSeconds
            meters += leg.meters
            stops.append(Stop(place: leg.destination, seconds: seconds, meters: meters, shapeMeters: shape))
        }
        guard let route = Road(origin: first.origin, destination: last.destination, meters: meters,
                               drivingSeconds: seconds, points: points, source: first.source) else { throw CocoaError(.fileReadCorruptFile) }
        self.stops = stops
        road = route
        track = RoadTrack(route)
    }

    public func localPosition(_ position: Double) -> Double {
        info.mode == .endurance ? position.truncatingRemainder(dividingBy: road.drivingSeconds) : min(position, road.drivingSeconds)
    }

    public func totalMeters(at position: Double) -> Double {
        let laps = info.mode == .endurance ? floor(position / road.drivingSeconds) : 0
        return laps * road.meters + progress(at: position).meters
    }

    public func progress(at position: Double) -> (fraction: Double, meters: Double, next: Stop?) {
        let seconds = localPosition(position)
        guard let index = stops.firstIndex(where: { $0.seconds > max(0, seconds) }) else { return (1, road.meters, nil) }
        let a = stops[index - 1], b = stops[index]
        let part = (max(0, seconds) - a.seconds) / (b.seconds - a.seconds)
        let shape = a.shapeMeters + part * (b.shapeMeters - a.shapeMeters)
        return (shape / stops[stops.count - 1].shapeMeters, a.meters + part * (b.meters - a.meters), b)
    }

    /// Keep separate line segments when a circuit stint crosses the timing line.
    public func trails(from start: Double, through end: Double) -> [[GeoPoint]] {
        guard end > start else { return [] }
        let length = road.drivingSeconds
        if info.mode == .endurance && end - start >= length { return [road.points] }
        let a = progress(at: start).fraction, b = progress(at: end).fraction
        if info.mode == .endurance && a > b { return [track.line(from: a, to: 1), track.line(from: 0, to: b)] }
        return [track.line(from: a, to: b)]
    }

    /// A finished drive uses its saved positions, independent of the timer or pace.
    public func drivenStretch(for entry: TripEntry) -> Road? {
        let start = entry.startPosition, end = entry.endPosition
        guard entry.routeID == info.id, end > start else { return nil }
        let points: [GeoPoint]
        if info.mode == .endurance, end - start >= road.drivingSeconds {
            // Draw a complete circuit without duplicating every lap. Retain both
            // partial laps so the final point is always the parked car.
            let a = progress(at: start).fraction, b = progress(at: end).fraction
            points = track.line(from: a, to: 1) + (a > b ? road.points : []) + track.line(from: 0, to: b)
        } else {
            points = trails(from: start, through: end).flatMap { $0 }
        }
        return Road(origin: parkingSpot(at: start), destination: parkingSpot(at: end),
                    meters: entry.drivenMeters(on: self), drivingSeconds: end - start,
                    points: points, source: road.source)
    }

    public func parkingSpot(at position: Double) -> Place {
        let seconds = localPosition(position)
        let progress = progress(at: seconds)
        if let stop = stops.first(where: { $0.seconds == seconds }) { return stop.place }
        guard let next = progress.next else { return road.destination }
        let point = track.position(at: progress.fraction).point
        return Place(id: "\(info.id)-\(seconds)", name: "On the way to \(next.place.name)",
                     detail: String(format: "%.4f°, %.4f°", point.lat, point.lon), point: point)
    }

    public func passed(from start: Double, through end: Double) -> [Place] {
        if info.mode == .endurance {
            let startLocal = localPosition(start)
            return stops.dropFirst().filter { stop in
                let delta = stop.seconds - startLocal
                return (delta > 0 ? delta : delta + road.drivingSeconds) <= end - start
            }.map(\.place)
        }
        return stops.filter { $0.seconds > start && $0.seconds <= end }.map(\.place)
    }
}

public struct TripSession: Codable, Equatable, Identifiable {
    public let id: UUID
    public let startPosition: Double
    public let started: Date
    public let task: String
    public fileprivate(set) var target: Double?
    public fileprivate(set) var runningSince: Date?
    public fileprivate(set) var journeyID: String?
    public fileprivate(set) var pace: Double?
    public fileprivate(set) var watchedApps: Set<String>?
    public var isHyperfocus: Bool { watchedApps != nil }
    fileprivate var anchorPosition: Double?
    fileprivate var anchorElapsed: Double?
    public var routeID: String { journeyID ?? RouteInfo.american.id }
    public func position(on route: USRoadTrip, at date: Date) -> Double {
        let p = (anchorPosition ?? startPosition) + max(0, elapsed(at: date) - (anchorElapsed ?? 0)) * (pace ?? 1)
        return route.info.mode == .endurance ? p : min(p, route.road.drivingSeconds)
    }
    fileprivate var banked = 0.0

    public func elapsed(at date: Date) -> Double {
        banked + (runningSince.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }
}

public struct TripEntry: Codable, Equatable, Identifiable {
    public let id: UUID
    public let task: String
    public let started, parked: Date
    public let startPosition, endPosition, focusSeconds: Double
    public let target: Double?
    public var journeyID: String?
    public var hyperfocus: Bool?
    public var routeID: String { journeyID ?? RouteInfo.american.id }
    public func drivenMeters(on route: USRoadTrip) -> Double {
        route.totalMeters(at: endPosition) - route.totalMeters(at: startPosition)
    }
}

public struct TripJournal: Codable, Equatable {
    public fileprivate(set) var session: TripSession?
    public fileprivate(set) var entries: [TripEntry] = []
    public fileprivate(set) var reviewing = false
    public fileprivate(set) var savedRoads: [String: SavedJourney]?
    public fileprivate(set) var lapGoals: [String: Int]?
    public func position(for id: String) -> Double { entries.last(where: { $0.routeID == id })?.endPosition ?? 0 }
    public var parkedPosition: Double { entries.last?.endPosition ?? 0 }
}

extension Journal {
    public mutating func beginTrip(task: String, target: Double?, on route: USRoadTrip, at date: Date, pace: Double = 1, lapGoal: Int? = nil, saved: SavedJourney? = nil, watchedApps: Set<String>? = nil) {
        guard pace.isFinite, pace > 0, active == nil, expedition?.session == nil, target.map({ $0.isFinite && $0 > 0 }) ?? true else { return }
        var trip = expedition ?? TripJournal()
        let start = departure(on: route)
        if let saved {
            if trip.savedRoads == nil { trip.savedRoads = [:] }
            trip.savedRoads?[saved.info.id] = saved
        }
        if route.info.mode == .endurance {
            if trip.lapGoals == nil { trip.lapGoals = [:] }
            trip.lapGoals?[route.info.id] = lapGoal
        }
        trip.session = TripSession(id: UUID(), startPosition: start, started: date,
                                   task: task.trimmingCharacters(in: .whitespacesAndNewlines), target: target, runningSince: date)
        trip.session?.journeyID = route.info.id
        trip.session?.watchedApps = watchedApps
        trip.session?.pace = route.info.mode == .scenic ? target.map { route.road.drivingSeconds / $0 } ?? 1 : pace
        trip.reviewing = false
        expedition = trip
    }

    public mutating func changeTripTarget(_ seconds: Double?, on route: USRoadTrip? = nil, at date: Date = Date()) {
        guard seconds.map({ $0.isFinite && $0 > 0 }) ?? true else { return }
        if let route, route.info.mode == .scenic, let session = expedition?.session {
            let position = session.position(on: route, at: date), elapsed = session.elapsed(at: date)
            expedition?.session?.anchorElapsed = elapsed
            expedition?.session?.anchorPosition = position
            expedition?.session?.pace = seconds.map { (route.road.drivingSeconds - position) / max(1, $0 - elapsed) } ?? 1
        }
        expedition?.session?.target = seconds
    }

    public mutating func pauseOrResumeTrip(at date: Date) {
        guard var session = expedition?.session else { return }
        if session.runningSince == nil { session.runningSince = date }
        else { session.banked = session.elapsed(at: date); session.runningSince = nil }
        expedition?.session = session
    }

    public mutating func parkTrip(on route: USRoadTrip, at date: Date) {
        guard let session = expedition?.session else { return }
        let elapsed = session.elapsed(at: date)
        guard session.routeID == route.info.id else { return }
        let end = session.position(on: route, at: date)
        expedition?.entries.append(TripEntry(id: session.id, task: session.task, started: session.started, parked: date,
                                             startPosition: session.startPosition, endPosition: end, focusSeconds: elapsed, target: session.target, journeyID: session.routeID, hyperfocus: session.isHyperfocus))
        expedition?.session = nil
        expedition?.reviewing = true
    }

    public mutating func leaveTripReview() { expedition?.reviewing = false }
}
