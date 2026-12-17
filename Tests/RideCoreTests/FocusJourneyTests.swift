import Foundation
import Testing
@testable import RideCore

private let startTime = Date(timeIntervalSince1970: 5600)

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
