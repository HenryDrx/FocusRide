import Foundation
import Testing
@testable import RideCore

private let departure = Date(timeIntervalSince1970: 100_000)
private func later(_ seconds: Double) -> Date { departure.addingTimeInterval(seconds) }

@Test func timerKeepsLastSlidesAndResumesAtParkingSpot() throws {
    let route = try USRoadTrip()
    var journal = Journal()
    journal.beginTrip(task: "  Economics lecture  ", target: 3600, on: route, at: departure)
    let finishedAtTarget = journal.reconcile(at: later(3600))
    #expect(!finishedAtTarget)
    #expect(journal.expedition?.session?.elapsed(at: later(3780)) == 3780)
    journal.parkTrip(on: route, at: later(3780))
    journal.parkTrip(on: route, at: later(3781))
    let entry = try #require(journal.expedition?.entries.last)
    #expect(entry.focusSeconds == 3780 && entry.endPosition == 3780 && entry.task == "Economics lecture")
    #expect(journal.expedition?.entries.count == 1)
    #expect(route.passed(from: 0, through: entry.endPosition).map(\.name) == ["Buckingham Fountain", "Willis Tower"])
    let parked = route.parkingSpot(at: entry.endPosition)
    let restored = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
    journal = restored
    journal.beginTrip(task: "", target: nil, on: route, at: later(86_400))
    let next = try #require(journal.expedition?.session)
    #expect(next.startPosition == entry.endPosition && next.elapsed(at: later(86_400)) == 0)
    #expect(route.parkingSpot(at: next.startPosition) == parked)
    #expect(route.passed(from: next.startPosition, through: next.startPosition + 60).isEmpty)
}

@Test func freestyleAndEditedTargetsExcludePausedTimeAcrossReload() throws {
    let route = try USRoadTrip()
    var journal = Journal()
    journal.beginTrip(task: "", target: nil, on: route, at: departure)
    journal.pauseOrResumeTrip(at: later(90))
    journal = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
    #expect(journal.expedition?.session?.elapsed(at: later(500)) == 90)
    journal.changeTripTarget(600)
    journal.pauseOrResumeTrip(at: later(500))
    journal.changeTripTarget(60)
    #expect(journal.expedition?.session?.elapsed(at: later(515)) == 105)
    journal.changeTripTarget(nil)
    journal.parkTrip(on: route, at: later(515))
    #expect(journal.expedition?.entries.last?.focusSeconds == 105)
    #expect(journal.expedition?.entries.last?.target == nil)
}

@Test func scenicStopsCountOnceAndCircuitCompletionKeepsRecording() throws {
    let route = try USRoadTrip()
    let stop = route.stops[1]
    #expect(route.passed(from: 0, through: stop.seconds).count == 1)
    #expect(route.passed(from: stop.seconds, through: stop.seconds + 1).isEmpty)
    #expect(route.parkingSpot(at: stop.seconds) == stop.place)
    let fraction = route.progress(at: stop.seconds).fraction
    #expect(RoadTrack(route.road).position(at: fraction).point.distance(to: stop.place.point) < 1)
    var journal = Journal()
    journal.beginTrip(task: "", target: 60, on: route, at: departure)
    journal.start(route.road, at: departure)
    #expect(journal.active == nil)
    let total = route.road.drivingSeconds
    journal.parkTrip(on: route, at: later(total + 300))
    let entry = try #require(journal.expedition?.entries.last)
    #expect(entry.endPosition == total)
    #expect(abs(entry.focusSeconds - total - 300) < 0.01)
    journal.beginTrip(task: "", target: nil, on: route, at: later(total + 3600))
    #expect(journal.expedition?.session?.startPosition == 0)
}

@Test func oldLogbookCanStartTripAndCannotOverlapFreeDrive() throws {
    let data = Data(#"{"visits":[],"showingArrival":false}"#.utf8)
    var journal = try JSONDecoder().decode(Journal.self, from: data)
    let route = try USRoadTrip()
    journal.start(route.road, at: departure)
    journal.beginTrip(task: "Lecture", target: 3600, on: route, at: departure)
    #expect(journal.expedition == nil)
    journal.endEarly(at: later(1))
    journal.beginTrip(task: "Lecture", target: 3600, on: route, at: later(2))
    #expect(journal.expedition?.session != nil)
}
