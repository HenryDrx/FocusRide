import Foundation
import Testing
@testable import RideCore

@Test func barDistanceExcludesParkingAndCountsCompleteLaps() throws {
    let catalog = try JourneyCatalog.load()
    let circuit = try #require(catalog.first { $0.info.mode == .endurance })
    let road = try #require(catalog.first { $0.info.mode == .expedition })
    for route in [circuit, road] {
        var journal = Journal()
        let start = Date(timeIntervalSince1970: 1000)
        let parked = route.info.mode == .endurance ? route.road.drivingSeconds - 2 : 120
        let restart = start.addingTimeInterval(parked + 60)
        journal.beginTrip(task: "", target: nil, on: route, at: start)
        journal.parkTrip(on: route, at: start.addingTimeInterval(parked))
        journal.beginTrip(task: "", target: nil, on: route, at: restart, pace: 2)
        let session = try #require(journal.expedition?.session)
        #expect(session.startPosition > 0)
        #expect(session.drivenMeters(on: route, at: restart) == 0)
        let before = session.drivenMeters(on: route, at: restart.addingTimeInterval(0.99))
        let after = session.drivenMeters(on: route, at: restart.addingTimeInterval(1.01))
        #expect(before > 0 && after > before)
        let stop = restart.addingTimeInterval(route.info.mode == .endurance ? route.road.drivingSeconds + 2 : 17)
        let distance = session.drivenMeters(on: route, at: stop)
        if route.info.mode == .endurance { #expect(distance > route.road.meters * 2) }
        journal.pauseOrResumeTrip(at: stop)
        let later = stop.addingTimeInterval(200)
        #expect(journal.expedition?.session?.drivenMeters(on: route, at: later) == distance)
        journal.parkTrip(on: route, at: later)
        #expect(journal.expedition?.entries.last?.drivenMeters(on: route) == distance)
    }
}
