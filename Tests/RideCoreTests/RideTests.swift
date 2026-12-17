import Foundation
import Testing
@testable import RideCore

private let epoch = Date(timeIntervalSince1970: 1_000_000)
private func starter() throws -> Road { try #require(RoadAtlas().roads.first) }

@Test func bundledRoadsConnectEveryPair() throws {
    let atlas = try RoadAtlas()
    #expect(atlas.places.count == 4)
    #expect(atlas.roads.count == 12)
    for from in atlas.places {
        let choices = atlas.suggestions(from: from, minutes: 30)
        #expect(Set(choices.map(\.destination.id)).count == 3)
        let gaps = choices.map { abs(1800 - $0.drivingSeconds) }
        #expect(gaps == gaps.sorted())
        for road in choices {
            #expect(road.points.count > 5)
            #expect(road.points.first!.distance(to: road.origin.point) < 10)
            #expect(road.points.last!.distance(to: road.destination.point) < 10)
            #expect(road.meters > 100)
        }
    }
}

@Test func samplingUsesDistanceAndTurnsAtCorners() throws {
    let fixture = try starter()
    let a = GeoPoint(lat: 0, lon: 0), b = GeoPoint(lat: 0, lon: 0.01), c = GeoPoint(lat: 0.03, lon: 0.01)
    let road = try #require(Road(origin: fixture.origin, destination: fixture.destination, meters: 4448, drivingSeconds: 200,
                                 points: [a, a, b, c], source: .apple))
    let track = RoadTrack(road)
    #expect(track.position(at: -1).point == a)
    #expect(abs(track.position(at: 0.1).heading - 90) < 0.001)
    let half = track.position(at: 0.5)
    #expect(abs(half.point.lat - 0.01) < 0.00001)
    #expect(abs(half.heading) < 0.001)
    #expect(track.position(at: 1.5).point == c)
}

@Test func crossingDateLineUsesShortArc() throws {
    let fixture = try starter()
    let road = try #require(Road(origin: fixture.origin, destination: fixture.destination, meters: 22000, drivingSeconds: 800,
                                 points: [.init(lat: 0, lon: 179.9), .init(lat: 0, lon: -179.9)], source: .apple))
    #expect(abs(abs(RoadTrack(road).position(at: 0.5).point.lon) - 180) < 0.000001)
}

@Test func pausedDriveSurvivesRelaunchAndCompletesOnce() throws {
    let road = try starter()
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = JournalFile(url: dir.appendingPathComponent("journal.json"))
    var journal = try file.read()
    journal.start(road, at: epoch)
    journal.togglePause(at: epoch.addingTimeInterval(20))
    try file.write(journal)
    var loaded = try file.read()
    #expect(loaded.active?.remaining(at: epoch.addingTimeInterval(9_000)) == Int(ceil(road.drivingSeconds - 20)))
    loaded.togglePause(at: epoch.addingTimeInterval(9_000))
    try file.write(loaded)
    var onWake = try file.read()
    let deadline = epoch.addingTimeInterval(9_000 + road.drivingSeconds - 20)
    let early = onWake.reconcile(at: deadline.addingTimeInterval(-0.1))
    let arrived = onWake.reconcile(at: deadline.addingTimeInterval(100))
    let repeated = onWake.reconcile(at: deadline.addingTimeInterval(101))
    #expect(!early && arrived && !repeated)
    #expect(onWake.visits.count == 1)
    #expect(onWake.visits.first?.arrived == deadline)
    #expect(onWake.parkedAt == road.destination)
    #expect(onWake.showingArrival)
    onWake.leaveArrival()
    try file.write(onWake)
    #expect(try file.read() == onWake)
}

@Test func duplicateStartAndCancellationPreserveParkingSpot() throws {
    let road = try starter()
    var journal = Journal()
    journal.start(road, at: epoch)
    let first = journal.active?.id
    journal.start(road, at: epoch)
    #expect(journal.active?.id == first)
    journal.endEarly(at: epoch.addingTimeInterval(road.drivingSeconds))
    #expect(journal.visits.count == 1)
    journal.leaveArrival()
    let next = try #require(RoadAtlas().suggestions(from: road.destination, minutes: 15).first)
    journal.start(next, at: epoch.addingTimeInterval(road.drivingSeconds + 10))
    journal.endEarly(at: epoch.addingTimeInterval(road.drivingSeconds + 15))
    #expect(journal.active == nil)
    #expect(journal.visits.count == 1)
    #expect(journal.parkedAt == road.destination)
}

@Test func corruptJournalIsReportedWithoutOverwritingFile() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: path) }
    let raw = Data("bad json".utf8)
    try raw.write(to: path)
    #expect(throws: (any Error).self) { try JournalFile(url: path).read() }
    #expect(try Data(contentsOf: path) == raw)
}

@Test func mapLinksPreserveThePinInsteadOfTheCameraCenter() throws {
    let url = "https://www.google.com/maps/place/Wrigley+Field/@41.88,-87.7,12z/data=!3d41.9484!4d-87.6553"
    guard case .place(let point) = PlaceLink.resolve(url) else { Issue.record("Missing Google Maps pin"); return }
    #expect(point.name == "Wrigley Field")
    #expect(point.point == .init(lat: 41.9484, lon: -87.6553))
    guard case .place(let apple) = PlaceLink.resolve("https://maps.apple.com/?ll=41.9484,-87.6553&q=Wrigley%20Field") else {
        Issue.record("Missing Apple Maps pin"); return
    }
    #expect(apple.id == point.id)
    if case .unsupported = PlaceLink.resolve("https://maps.app.goo.gl/example") { } else { Issue.record("Unresolved short link") }
}

@Test func importsBookmarksAndRestoresQueuedStop() throws {
    let sample = """
    {"type":"FeatureCollection","features":[
        {"geometry":{"type":"Point","coordinates":[-87.6553,41.9484]},"properties":{"Location":{"BusinessName":"Wrigley Field","Address":"Chicago"}}},
        {"geometry":{"type":"LineString","coordinates":[[0,0],[1,1]]}},
        {"geometry":{"type":"Point","coordinates":[-200,310]}}
    ]}
    """
    let imported = try PlaceImport.geoJSON(Data(sample.utf8))
    #expect(imported.count == 1)
    let place = try #require(imported.first)
    var journal = Journal()
    journal.save(imported + imported)
    #expect(journal.savedPlaces.count == 1)
    let road = try starter()
    journal.start(road, at: epoch)
    journal.queue(place)
    _ = journal.reconcile(at: epoch.addingTimeInterval(road.drivingSeconds))
    let restored = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
    #expect(restored.nextStop == place)
    #expect(restored.parkedAt == road.destination)
    #expect(restored.savedPlaces == [place])
    journal.unsave(place)
    #expect(journal.savedPlaces.isEmpty)
}

@Test func cityGuidesOfferThreeDistinctLandmarksAndRecognizeDC() throws {
    for guide in CityGuide.all {
        #expect(guide.landmarks.count == 3)
        #expect(Set(guide.landmarks.map(\.id)).count == 3)
        #expect(CityGuide.near(guide.departure.point)?.id == guide.id)
    }
    for alias in ["DC", "D.C.", "Washington, DC", "Washington D.C."] {
        let guide = try #require(CityGuide.named(alias))
        #expect(guide.landmarks.map(\.name) == ["U.S. Capitol", "Washington Monument", "White House"])
    }
    #expect(CityGuide.named("Washington Monument") == nil)
    #expect(CityGuide.near(.init(lat: -33.87, lon: 151.21)) == nil)
}

@Test(arguments: [32.25, 853.0, 18_001.5])
func newDriveUsesFullRouteEstimate(seconds: Double) throws {
    let base = try starter()
    let road = try #require(Road(origin: base.origin, destination: base.destination, meters: base.meters,
                                 drivingSeconds: seconds, points: base.points, source: .apple))
    var journal = Journal()
    journal.start(road, at: epoch)
    let drive = try #require(journal.active)
    #expect(drive.duration == seconds)
    #expect(drive.remaining(at: epoch) == Int(ceil(seconds)))
    #expect(drive.fraction(at: epoch.addingTimeInterval(seconds / 2)) == 0.5)
    let arrived = journal.reconcile(at: epoch.addingTimeInterval(seconds))
    #expect(arrived)
    #expect(journal.visits.last?.focusSeconds == seconds)
}

@Test func liveTrafficAdjustmentsPreservePositionAndBoundDeadline() throws {
    let road = try starter()
    var journal = Journal()
    journal.start(road, mode: .live, at: epoch)
    let update = epoch.addingTimeInterval(30)
    let before = try #require(journal.active).fraction(at: update)
    journal.adjustETA(remaining: road.drivingSeconds * 10, at: update)
    let slower = try #require(journal.active)
    let cap = min(180, road.drivingSeconds / 10)
    #expect(slower.duration == road.drivingSeconds + cap)
    #expect(slower.fraction(at: update) == before)
    let later = update.addingTimeInterval(10)
    let beforeSecondUpdate = slower.fraction(at: later)
    journal.adjustETA(remaining: 1, at: later)
    let faster = try #require(journal.active)
    #expect(faster.duration == road.drivingSeconds - cap)
    #expect(faster.fraction(at: later) == beforeSecondUpdate)
    journal.togglePause(at: later)
    journal.adjustETA(remaining: 1000, at: later)
    #expect(journal.active?.deadline == nil)
    #expect(journal.active?.duration == faster.duration)
    let restored = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
    #expect(restored == journal)
}

@Test func fixedDriveIgnoresTrafficAndLegacyDriveDefaultsToFixed() throws {
    var journal = Journal()
    journal.start(try starter(), at: epoch)
    let original = journal
    journal.adjustETA(remaining: 60, at: epoch.addingTimeInterval(15))
    #expect(original == journal)
    var legacy = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(journal.active)) as? [String: Any])
    legacy.removeValue(forKey: "selectedMode")
    let drive = try JSONDecoder().decode(Drive.self, from: JSONSerialization.data(withJSONObject: legacy))
    #expect(drive.mode == .fixed)
    #expect(drive.deadline == journal.active?.deadline)
}
