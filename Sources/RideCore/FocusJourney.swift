import Foundation

extension TripSession {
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

extension USRoadTrip {
    /// The map fits the part of the road covered by a single countdown. Keep
    /// the journal in the original route's coordinates, even after a timer edit.
    public func focusStretch(from start: Double, target: Double?, pace: Double) -> Road? {
        guard info.mode == .expedition, let target else { return nil }
        let end = min(road.drivingSeconds, start + target * pace)
        guard end > start, let points = trails(from: start, through: end).first else { return nil }
        var from = parkingSpot(at: start)
        var to = parkingSpot(at: end)
        if !stops.contains(where: { $0.seconds == start }) { from.name = "Start" }
        if !stops.contains(where: { $0.seconds == end }) { to.name = "Focus goal" }
        return Road(origin: from, destination: to, meters: totalMeters(at: end) - totalMeters(at: start),
                    drivingSeconds: end - start, points: points, source: road.source)
    }
}
