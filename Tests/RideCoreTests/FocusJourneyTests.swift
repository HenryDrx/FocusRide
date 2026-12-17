import Foundation
import Testing
@testable import RideCore

private let startTime = Date(timeIntervalSince1970: 5600)

@Test func focusProgressStopsWithTheTimerAndAtTheFlag() throws {
    let route = try #require(JourneyCatalog.load().first)
    var journal = Journal()
    func progress(_ seconds: Double) throws -> Double {
        let session = try #require(journal.expedition?.session)
        return session.focusProgress(on: route, at: startTime.addingTimeInterval(seconds))
    }
    journal.beginTrip(task: "", target: 600, on: route, at: startTime)
    #expect(try progress(0) == 0)
    journal.pauseOrResumeTrip(at: startTime.addingTimeInterval(150))
    #expect(try progress(950) == 0.25)
    journal.pauseOrResumeTrip(at: startTime.addingTimeInterval(1000))
    #expect(try progress(1150) == 0.5)
    journal.changeTripTarget(1200, on: route, at: startTime.addingTimeInterval(1150))
    #expect(try progress(1150) == 0.25)
    #expect(try progress(2050) == 1)
    #expect(try progress(3500) == 1)
}

@Test func untimedProgressUsesRoadDistanceIncludingThePreviousDrive() throws {
    let route = try #require(JourneyCatalog.load().first { $0.info.id == "pch-v1" })
    var journal = Journal()
    journal.beginTrip(task: "", target: 600, on: route, at: startTime)
    let parked = startTime.addingTimeInterval(300)
    journal.parkTrip(on: route, at: parked)
    journal.leaveTripReview()
    journal.beginTrip(task: "", target: nil, on: route, at: parked)
    let session = try #require(journal.expedition?.session)
    #expect(session.focusProgress(on: route, at: parked) == route.totalMeters(at: 300) / route.road.meters)
    #expect(session.focusProgress(on: route, at: parked.addingTimeInterval(route.road.drivingSeconds)) == 1)
}

@Test func newTimerCanStartWithoutSelectingARoad() throws {
    let routes = try JourneyCatalog.load()
    var journal = Journal()
    let road = try #require(journal.focusRoute(in: routes))
    #expect(road.info.id == "pch-v1")
    #expect(journal.departure(on: road) == 0)
    journal.beginTrip(task: "", target: 1500, on: road, at: startTime)
    journal.pauseOrResumeTrip(at: startTime.addingTimeInterval(300))
    journal = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
    #expect(journal.focusRoute(in: routes)?.info.id == road.info.id)
    #expect(journal.expedition?.session?.runningSince == nil)
    journal.parkTrip(on: road, at: startTime.addingTimeInterval(3600))
    journal.leaveTripReview()
    let resumed = try #require(journal.focusRoute(in: routes))
    #expect(resumed.info.id == road.info.id)
    #expect(journal.departure(on: resumed) == 300)
    journal.beginTrip(task: "", target: nil, on: resumed, at: startTime.addingTimeInterval(3700))
    #expect(journal.expedition?.session?.startPosition == 300)
}

@Test func completedRouteAdvancesOnlyWhenReviewCloses() throws {
    let routes = try JourneyCatalog.load()
    var journal = Journal()
    let road = try #require(routes.last { $0.info.mode == .scenic })
    journal.beginTrip(task: "", target: 1500, on: road, at: startTime)
    journal.parkTrip(on: road, at: startTime.addingTimeInterval(1501))
    #expect(journal.focusRoute(in: routes)?.info.id == road.info.id)
    journal.leaveTripReview()
    let next = try #require(journal.focusRoute(in: routes))
    #expect(next.info.mode != .endurance)
    #expect(next.info.id != road.info.id)
    #expect(journal.departure(on: road) == 0)
    #expect(journal.focusRoute(in: []) == nil)
}

@Test func mapPreviewMatchesRealTimerAfterParkingAndTargetEdits() throws {
    let routes = try JourneyCatalog.load()
    let road = try #require(routes.first)
    var journal = Journal()
    journal.beginTrip(task: "", target: nil, on: road, at: startTime)
    journal.parkTrip(on: road, at: startTime.addingTimeInterval(720))
    let departure = journal.departure(on: road)
    let later = startTime.addingTimeInterval(900)
    journal.beginTrip(task: "", target: 1500, on: road, at: later)
    for target in [1500.0, 2700, 60, 86400] {
        journal.changeTripTarget(target, on: road, at: later.addingTimeInterval(15))
        let session = try #require(journal.expedition?.session)
        let segment = try #require(road.focusStretch(from: departure, target: target, pace: 1))
        let end = session.position(on: road, at: later.addingTimeInterval(target))
        #expect(segment.points.first == road.parkingSpot(at: departure).point)
        #expect(segment.points.last == road.parkingSpot(at: end).point)
        #expect(segment.meters == road.totalMeters(at: end) - road.totalMeters(at: departure))
    }
    #expect(road.focusStretch(from: 0, target: nil, pace: 1) == nil)
    for special in routes where special.info.mode != .expedition {
        #expect(special.focusStretch(from: 0, target: 1500, pace: 1) == nil)
    }
}

@Test func completedApproachStillLeadsToChosenRoad() throws {
    let routes = try JourneyCatalog.load()
    let destination = try #require(routes.first { $0.info.mode == .endurance })
    let road = try #require(RoadAtlas().roads.first)
    let saved = SavedJourney(road: road, leadsTo: destination.info.id)
    let approach = try USRoadTrip(info: saved.info, legs: [road])
    let custom = [saved.info.id: approach]
    var journal = Journal()
    journal.beginTrip(task: "", target: nil, on: approach, at: startTime, saved: saved)
    #expect(journal.focusRoute(in: routes, saved: custom)?.info.id == approach.info.id)
    journal.parkTrip(on: approach, at: startTime.addingTimeInterval(road.drivingSeconds + 1))
    journal.leaveTripReview()
    #expect(journal.focusRoute(in: routes, saved: custom)?.info.id == destination.info.id)
}

private func verifyDrivenStretch(_ entry: TripEntry, on route: USRoadTrip) throws {
    let road = try #require(route.drivenStretch(for: entry))
    #expect(road.points.first == route.parkingSpot(at: entry.startPosition).point)
    #expect(road.points.last == route.parkingSpot(at: entry.endPosition).point)
    #expect(road.meters == route.totalMeters(at: entry.endPosition) - route.totalMeters(at: entry.startPosition))
    #expect(road.drivingSeconds == entry.endPosition - entry.startPosition)
}

@Test func finishedTourShowsOnlyTheDrivenSection() throws {
    let route = try #require(JourneyCatalog.load().first { $0.info.id == "pch-v1" })
    var log = Journal()
    for (target, elapsed) in [(1200.0 as Double?, 128.0), (60, 90), (nil, 30), (60, 60), (60, 0.01), (60, 0)] {
        let start = log.departure(on: route)
        log.beginTrip(task: "", target: target, on: route, at: startTime)
        log.parkTrip(on: route, at: startTime.addingTimeInterval(elapsed))
        let entry = try #require(log.expedition?.entries.last)
        #expect(entry.startPosition == start)
        #expect(abs(entry.endPosition - start - elapsed) < 0.00001)
        if elapsed == 0 {
            #expect(route.drivenStretch(for: entry) == nil)
            #expect(entry.drivenMeters(on: route) == 0)
        } else {
            try verifyDrivenStretch(entry, on: route)
            #expect(route.drivenStretch(for: entry)?.points == route.trails(from: start, through: entry.endPosition).first)
        }
        log.leaveTripReview()
    }
}

@Test func finishedScenicDriveUsesTheSavedPositionAfterPaceChanges() throws {
    let route = try #require(JourneyCatalog.load().first { $0.info.mode == .scenic })
    var log = Journal()
    log.beginTrip(task: "", target: 600, on: route, at: startTime)
    log.changeTripTarget(1200, on: route, at: startTime.addingTimeInterval(300))
    log.parkTrip(on: route, at: startTime.addingTimeInterval(750))
    let entry = try #require(log.expedition?.entries.last)
    #expect(abs(entry.endPosition - route.road.drivingSeconds * 0.75) < 0.00001)
    try verifyDrivenStretch(entry, on: route)
}

@Test func finishedCircuitKeepsPartialLapsAndBoundsRepeatedGeometry() throws {
    let route = try #require(JourneyCatalog.load().first { $0.info.id == "monaco-v1" })
    let lap = route.road.drivingSeconds
    var log = Journal()
    for laps in [0.9, 0.2, 3.8, 100.3] {
        log.beginTrip(task: "", target: 60, on: route, at: startTime, pace: 2)
        log.parkTrip(on: route, at: startTime.addingTimeInterval(lap * laps / 2))
        let entry = try #require(log.expedition?.entries.last)
        try verifyDrivenStretch(entry, on: route)
        let road = try #require(route.drivenStretch(for: entry))
        if laps < 1 {
            #expect(road.points == route.trails(from: entry.startPosition, through: entry.endPosition).flatMap { $0 })
        } else {
            #expect(road.points.count <= 2 * route.road.points.count + 4)
            #expect(road.meters > route.road.meters * 3)
        }
        log.leaveTripReview()
    }
}

@Test func circuitSessionStartsAtSavedPointAndWrapsWithoutACutAcrossTheTrack() throws {
    for route in try JourneyCatalog.load() where route.info.mode == .endurance {
        let lap = route.road.drivingSeconds
        var journal = Journal()
        journal.beginTrip(task: "", target: nil, on: route, at: startTime)
        journal.parkTrip(on: route, at: startTime.addingTimeInterval(lap * 0.9))
        journal.leaveTripReview()
        let start = journal.departure(on: route)
        let target = lap * 0.1
        let end = try #require(route.plannedEnd(from: start, target: target, pace: 2))
        let path = route.sessionPath(from: start, through: end)
        #expect(path.fullLaps == 0)
        #expect(path.highlight.first == route.parkingSpot(at: start).point)
        #expect(path.highlight.contains(route.road.origin.point))
        #expect(path.highlight.last == route.parkingSpot(at: end).point)
        #expect(path.goal?.point == path.highlight.last)
        #expect(path.meters == route.totalMeters(at: end) - route.totalMeters(at: start))
        journal.beginTrip(task: "", target: target, on: route, at: startTime, pace: 2)
        let session = try #require(journal.expedition?.session)
        let actual = session.position(on: route, at: startTime.addingTimeInterval(target))
        #expect(abs(actual - end) < 0.00001)
    }
}

@Test func multipleLapsKeepOnlyTheFinalExtraSectionAndTheCorrectGoal() throws {
    for route in try JourneyCatalog.load() where route.info.mode == .endurance {
        let lap = route.road.drivingSeconds
        let start = lap * 0.75
        for count in [1, 2, 120] {
            let end = start + Double(count) * lap
            let exact = route.sessionPath(from: start, through: end)
            #expect(exact.fullLaps == count)
            #expect(exact.highlight.isEmpty)
            #expect(abs(exact.meters - Double(count) * route.road.meters) < 0.001)
            let extra = route.sessionPath(from: start, through: end + lap / 2)
            #expect(extra.fullLaps == count)
            #expect(extra.highlight.count <= route.road.points.count + 4)
            let first = try #require(extra.highlight.first)
            #expect(first.distance(to: extra.start.point) < 0.01)
            #expect(extra.highlight.last == extra.goal?.point)
        }
    }
}

@Test func overviewTracksTargetEditsUntimedDrivesAndEarlyParking() throws {
    for route in try JourneyCatalog.load() {
        let start = 0.0
        let open = route.sessionPath(from: start, through: route.plannedEnd(from: start, target: nil, pace: 1))
        #expect(open.highlight.isEmpty && open.goal == nil && open.fullLaps == 0)
        for duration in [60.0, 1500, 86400] {
            let end = try #require(route.plannedEnd(from: start, target: duration, pace: 1))
            let preview = route.sessionPath(from: start, through: end)
            #expect(preview.goal?.point == route.parkingSpot(at: end).point)
            #expect(preview.meters == route.totalMeters(at: end))
            if route.info.mode != .endurance {
                #expect(preview.highlight.first == route.road.points.first)
                #expect(preview.highlight.last == preview.goal?.point)
            }
        }
        let parked = route.sessionPath(from: start, through: 15)
        #expect(parked.highlight.last == route.parkingSpot(at: 15).point)
        #expect(route.sessionPath(from: start, through: start).highlight.isEmpty)
    }
}

@Test func americanCircuitCloseUpMatchesTheOverviewFromASavedStop() throws {
    let route = try USRoadTrip()
    let start = route.stops[2].seconds + 27
    for seconds in [600.0, 1500, 3600] {
        let end = try #require(route.plannedEnd(from: start, target: seconds, pace: 1))
        let path = route.sessionPath(from: start, through: end)
        let detail = try #require(path.closeUp)
        #expect(detail.points == path.highlight)
        #expect(detail.points.first == route.parkingSpot(at: start).point)
        #expect(detail.points.last == route.parkingSpot(at: end).point)
        #expect(detail.meters == path.meters)
        #expect(detail.drivingSeconds == seconds)
        #expect(path.fullLaps == 0)
        #expect(detail.points.count < route.road.points.count)
    }
}
