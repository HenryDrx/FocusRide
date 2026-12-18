import Foundation

extension TripSession {
    /// Include completed laps but exclude all driving before this departure.
    public func drivenMeters(on route: USRoadTrip, at date: Date) -> Double {
        max(0, route.totalMeters(at: position(on: route, at: date)) - route.totalMeters(at: startPosition))
    }

    /// Timed drives measure focus. Without a time limit, show the car's
    /// actual place along this road or the current lap.
    public func focusProgress(on route: USRoadTrip, at date: Date) -> Double {
        if let target, target > 0 { return min(1, elapsed(at: date) / target) }
        return route.progress(at: position(on: route, at: date)).meters / route.road.meters
    }
}

extension Journal {
    /// Match the parking rules used when starting the timer, including replays.
    public func departure(on route: USRoadTrip) -> Double {
        let parked = expedition?.position(for: route.info.id) ?? 0
        if route.info.mode == .scenic { return 0 }
        if route.info.mode != .endurance && parked >= route.road.drivingSeconds { return 0 }
        return parked
    }

    /// Keep a drive in progress on its road. After finishing a road, move on
    /// without sending the user through the library or into a racing circuit.
    public func focusRoute(in catalog: [USRoadTrip], saved: [String: USRoadTrip] = [:]) -> USRoadTrip? {
        func lookup(_ id: String) -> USRoadTrip? {
            saved[id] ?? catalog.first { $0.info.id == id }
        }
        if let session = expedition?.session { return lookup(session.routeID) }
        let first = lookup("pch-v1") ?? catalog.first
        guard let entry = expedition?.entries.last, let previous = lookup(entry.routeID) else { return first }
        if expedition?.reviewing == true || entry.endPosition < previous.road.drivingSeconds { return previous }
        if let id = previous.info.leadsTo, let destination = lookup(id) { return destination }
        if previous.info.mode == .endurance { return previous }
        let roads = catalog.filter { $0.info.mode != .endurance }
        guard let index = roads.firstIndex(where: { $0.info.id == entry.routeID }) else { return first }
        return roads[(index + 1) % roads.count]
    }
}

/// A route stays visible behind the planned drive. Whole laps share a single
/// line, so only the extra distance beyond those laps needs separate geometry.
public struct SessionPath {
    public let start: Place
    public let goal: Place?
    public let meters: Double
    public let fullLaps: Int
    public let highlight: [GeoPoint]
    public let closeUp: Road?
}

extension USRoadTrip {
    public func focusStretch(from start: Double, target: Double?, pace: Double) -> Road? {
        guard info.mode == .expedition else { return nil }
        let end = plannedEnd(from: start, target: target, pace: pace)
        return sessionPath(from: start, through: end).closeUp
    }

    public func plannedEnd(from start: Double, target: Double?, pace: Double) -> Double? {
        guard let target, target > 0 else { return nil }
        switch info.mode {
        case .scenic: return road.drivingSeconds
        case .expedition: return min(road.drivingSeconds, start + target * pace)
        case .endurance: return start + target * pace
        }
    }

    public func sessionPath(from start: Double, through end: Double?) -> SessionPath {
        let origin = parkingSpot(at: start)
        guard let end, end.isFinite, end > start else {
            return SessionPath(start: origin, goal: nil, meters: 0, fullLaps: 0, highlight: [], closeUp: nil)
        }
        let length = road.drivingSeconds
        let span = end - start
        // Allow for rounding when a resumed drive ends exactly one lap later.
        let count = floor(span / length + 1e-10)
        let laps = info.mode == .endurance ? (Int(exactly: count) ?? 0) : 0
        let lastStart = start + Double(laps) * length
        let highlight = end - lastStart > 1e-7 ? trails(from: lastStart, through: end).flatMap { $0 } : []
        var goal = parkingSpot(at: end)
        let meters = totalMeters(at: end) - totalMeters(at: start)
        var closeUp: Road?
        if info.mode == .expedition {
            var from = origin
            if !stops.contains(where: { $0.seconds == start }) { from.name = "Start" }
            if !stops.contains(where: { $0.seconds == end }) { goal.name = "Focus goal" }
            closeUp = Road(origin: from, destination: goal, meters: meters, drivingSeconds: span,
                           points: highlight, source: road.source)
        }
        goal.name = "Focus goal"
        return SessionPath(start: origin, goal: goal, meters: meters, fullLaps: laps,
                           highlight: highlight, closeUp: closeUp)
    }
}
