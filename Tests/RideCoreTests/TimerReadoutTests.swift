import Foundation
import Testing
@testable import RideCore

private let start = Date(timeIntervalSince1970: 10_000)

@Test func activeClockUsesFiveSecondStepsAcrossTheDeadline() throws {
    let road = try USRoadTrip()
    var journal = Journal()
    journal.beginTrip(task: "", target: 30, on: road, at: start)
    let session = try #require(journal.expedition?.session)
    for (elapsed, seconds, overtime) in [
        (0.0, 30, false), (0.1, 30, false), (4.999, 30, false), (5, 25, false),
        (9.999, 25, false), (10, 20, false), (29.999, 5, false),
        (30, 0, true), (34.999, 0, true), (35, 5, true), (47, 15, true)
    ] {
        let reading = session.clockReading(at: start.addingTimeInterval(elapsed))
        #expect(reading.seconds == seconds)
        #expect(reading.overtime == overtime)
    }
    journal.changeTripTarget(nil)
    let untimed = try #require(journal.expedition?.session)
    for (elapsed, seconds) in [(0.0, 0), (4.999, 0), (5, 5), (17, 15)] {
        let reading = untimed.clockReading(at: start.addingTimeInterval(elapsed))
        #expect(reading.seconds == seconds && !reading.overtime)
    }
}

@Test func clockPauseAndResumePreserveExactSecondsAndParking() throws {
    let road = try USRoadTrip()
    var journal = Journal()
    journal.beginTrip(task: "", target: 1800, on: road, at: start)
    journal.pauseOrResumeTrip(at: start.addingTimeInterval(7.25))
    let paused = try #require(journal.expedition?.session)
    let resume = start.addingTimeInterval(150)
    #expect(paused.elapsed(at: resume) == 7.25)
    #expect(paused.clockReading(at: resume).seconds == 1795)
    journal.pauseOrResumeTrip(at: resume)
    let running = try #require(journal.expedition?.session)
    #expect(running.clockReading(at: resume.addingTimeInterval(2.74)).seconds == 1795)
    #expect(running.clockReading(at: resume.addingTimeInterval(2.75)).seconds == 1790)
    let finish = resume.addingTimeInterval(9.75)
    #expect(running.clockReading(at: finish).seconds == 1785)
    #expect(running.focusProgress(on: road, at: finish) == 17.0 / 1800)
    journal.parkTrip(on: road, at: finish)
    let restored = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
    let saved = try #require(restored.expedition?.entries.last)
    #expect(saved.focusSeconds == 17 && saved.endPosition == 17 && saved.target == 1800)
}

@Test func freeDriveClockRespectsTheInitialEstimateAndExactArrival() throws {
    let route = try USRoadTrip().road
    let road = try #require(Road(origin: route.origin, destination: route.destination, meters: 1200,
                                 drivingSeconds: 77.5, points: route.points, source: .apple))
    var log = Journal()
    log.start(road, mode: .fixed, at: start)
    let drive = try #require(log.active)
    for (elapsed, seconds) in [(0.0, 78), (2.49, 78), (2.5, 75), (7.5, 70), (77.49, 5), (77.5, 0)] {
        #expect(drive.countdownReading(at: start.addingTimeInterval(elapsed)) == seconds)
    }
    #expect(drive.remaining(at: start.addingTimeInterval(17)) == 61)
    log.togglePause(at: start.addingTimeInterval(17))
    let resume = start.addingTimeInterval(100)
    #expect(log.active?.countdownReading(at: resume) == 65)
    log.togglePause(at: resume)
    #expect(log.active?.deadline == resume.addingTimeInterval(60.5))
    let early = log.reconcile(at: resume.addingTimeInterval(60.49))
    let arrived = log.reconcile(at: resume.addingTimeInterval(60.5))
    #expect(!early && arrived)
    #expect(log.visits.last?.focusSeconds == 77.5)
}
