import Foundation
import Testing
@testable import RideCore

private let depart = Date(timeIntervalSince1970: 123456)
private func catalogRoute(_ key: String) throws -> USRoadTrip {
    try #require(JourneyCatalog.load().first { $0.info.id == key + "-v1" })
}

@Test func offlineCatalogHasAllEditionsWithConnectedGeometry() throws {
    let library = try JourneyCatalog.load()
    #expect(library.count == 13)
    #expect(Set(library.map(\.info.id)).count == 13)
    #expect(library.first?.info.name == "Route 66")
    for route in library {
        #expect(route.road.points.count >= 30)
        #expect(route.road.points.allSatisfy { abs($0.lat) <= 90 && abs($0.lon) <= 180 })
        for stop in route.stops {
            #expect(route.parkingSpot(at: stop.seconds).point.distance(to: stop.place.point) < 1)
        }
        if route.info.mode == .endurance {
            #expect(route.road.points.first == route.road.points.last)
            #expect((3_000...21_000).contains(route.road.meters))
        }
    }
}

@Test func approachParksWithoutStartingTheDestination() throws {
    let target = try catalogRoute("route66")
    let local = try #require(RoadAtlas().roads.first)
    let saved = SavedJourney(road: local, leadsTo: target.info.id)
    let approach = try USRoadTrip(info: saved.info, legs: [local])
    var log = Journal()
    log.beginTrip(task: "Lecture", target: 3600, on: approach, at: depart, saved: saved)
    log.parkTrip(on: approach, at: depart.addingTimeInterval(180))
    log = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(log))
    #expect(log.expedition?.savedRoads?[saved.info.id]?.road == local)
    log.beginTrip(task: "Lecture", target: 3600, on: approach, at: depart)
    #expect(log.expedition?.session?.startPosition == 180)
    let finish = depart.addingTimeInterval(local.drivingSeconds + 1200)
    #expect(log.expedition?.session?.position(on: approach, at: finish) == local.drivingSeconds)
    log.parkTrip(on: approach, at: finish)
    log.parkTrip(on: approach, at: finish)
    #expect(log.expedition?.entries.count == 2)
    #expect(log.expedition?.position(for: target.info.id) == 0)
    #expect(abs((log.expedition?.entries.last?.focusSeconds ?? 0) - local.drivingSeconds - 1200) < 0.001)
}

@Test func scenicTargetEditsPreservePositionAndCountOvertime() throws {
    let scenic = try catalogRoute("stelvio")
    let road = try #require(Road(origin: scenic.road.origin, destination: scenic.road.destination,
                                 meters: scenic.road.meters, drivingSeconds: 1500, points: scenic.road.points, source: .starter))
    let route = try USRoadTrip(info: scenic.info, legs: [road])
    var log = Journal()
    log.beginTrip(task: "Economics", target: 1800, on: route, at: depart)
    let edit = depart.addingTimeInterval(900)
    #expect(log.expedition?.session?.position(on: route, at: edit) == 750)
    log.changeTripTarget(2400, on: route, at: edit)
    #expect(log.expedition?.session?.position(on: route, at: edit) == 750)
    let target = depart.addingTimeInterval(2400)
    #expect(log.expedition?.session?.position(on: route, at: target) == 1500)
    log.parkTrip(on: route, at: target.addingTimeInterval(180))
    #expect(log.expedition?.entries.last?.focusSeconds == 2580)
    #expect(log.expedition?.entries.last?.endPosition == 1500)
}

@Test func teleportAndWakeKeepIndependentPositionsAndLapTotals() throws {
    let expedition = try catalogRoute("route66"), track = try catalogRoute("nord")
    var log = Journal()
    log.beginTrip(task: "", target: 3600, on: expedition, at: depart)
    log.parkTrip(on: expedition, at: depart.addingTimeInterval(3600))
    log.beginTrip(task: "", target: nil, on: track, at: depart, pace: 1.25, lapGoal: 100)
    log.pauseOrResumeTrip(at: depart.addingTimeInterval(3600))
    log = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(log))
    let nextDay = depart.addingTimeInterval(86400)
    #expect(log.expedition?.session?.position(on: track, at: nextDay) == 4500)
    log.parkTrip(on: track, at: nextDay)
    #expect(log.expedition?.lapGoals?[track.info.id] == 100)
    #expect(Int(4500 / track.road.drivingSeconds) > 1)
    #expect(abs(track.totalMeters(at: 4500) - (120 / 3.6) * 4500) < 1)
    log.beginTrip(task: "", target: nil, on: expedition, at: nextDay)
    #expect(log.expedition?.session?.startPosition == 3600)
    #expect(log.expedition?.position(for: track.info.id) == 4500)
}

@Test func worldMapDrawsDrivenSectionsAndHandlesTheTimingLine() throws {
    let route = try catalogRoute("route66")
    let start = 900.0, end = 2000.0
    let segment = try #require(route.trails(from: start, through: end).first)
    #expect(segment.first == route.parkingSpot(at: start).point)
    #expect(segment.last == route.parkingSpot(at: end).point)
    #expect(route.trails(from: end, through: end).isEmpty)

    let circuit = try catalogRoute("monaco")
    let lap = circuit.road.drivingSeconds
    let crossing = circuit.trails(from: lap * 0.9, through: lap * 1.1)
    #expect(crossing.count == 2)
    #expect(crossing.first?.last == circuit.road.points.last)
    #expect(crossing.last?.first == circuit.road.points.first)
    #expect(circuit.trails(from: 0, through: lap * 4) == [circuit.road.points])
}
