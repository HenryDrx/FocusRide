import Foundation
import Testing
@testable import RideCore

private let morning = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
private func after(_ minutes: Double) -> Date { morning.addingTimeInterval(minutes * 60) }
private func work(_ a: Double, _ b: Double, category: String = "Econ") -> WorkBlock {
    WorkBlock(start: after(a), end: after(b), category: category)
}

@Test func ambientReconcilesOverlapAndIgnoresManualSessions() throws {
    let route = try USRoadTrip()
    var journal = Journal()
    journal.setDailyDestination(on: route, stop: route.stops[3], categories: ["Econ", "Math"], includeEarlier: false, at: morning)
    let id = try #require(journal.currentDaily?.id)
    journal.beginTrip(task: "Lecture", target: 900, on: route, at: after(10), watchedApps: ["chat"])
    journal.pauseOrResumeTrip(at: after(15))
    let blocks = [work(-5, 30), work(20, 40, category: "Math"), work(40, 60, category: "Idle")]
    journal.syncDaily(id: id, blocks: blocks, at: after(19))
    #expect(journal.currentDaily?.workSeconds == 600)
    journal = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
    #expect(journal.expedition?.session?.watchedApps == ["chat"])
    journal.parkTrip(on: route, at: after(20))
    for _ in 0..<2 { journal.syncDaily(id: id, blocks: blocks, at: after(60)) }
    #expect(journal.expedition?.entries.first?.hyperfocus == true)
    #expect(journal.currentDaily?.workSeconds == 1800)
    #expect(journal.expedition?.position(for: route.info.id) == 300)
    journal.syncDaily(id: id, blocks: [work(25, 30)], at: after(60))
    #expect(journal.currentDaily?.workSeconds == 300)
}

@Test func arrivalAndSecondDailyDriveCannotReuseTime() throws {
    var journal = Journal()
    let route = try USRoadTrip()
    journal.setDailyDestination(on: route, stop: route.stops[1], categories: ["Econ"], includeEarlier: true, at: after(45))
    let first = try #require(journal.currentDaily?.id)
    journal.syncDaily(id: first, blocks: [work(0, 60)], at: after(45))
    #expect(journal.currentDaily?.position == route.stops[1].seconds)
    #expect(journal.currentDaily?.arrived == true)
    journal.endDaily(at: after(45))
    journal.setDailyDestination(on: route, stop: route.stops[3], categories: ["Econ"], includeEarlier: true, at: after(48))
    let second = try #require(journal.currentDaily?.id)
    journal.syncDaily(id: first, blocks: [work(0, 90)], at: after(90))
    #expect(journal.currentDaily?.workSeconds == 0)
    journal.syncDaily(id: second, blocks: [work(0, 55)], at: after(60))
    #expect(journal.currentDaily?.workSeconds == 600)
    #expect(journal.currentDaily?.startPosition == route.stops[1].seconds)
    let end = WorkDay(containing: morning).end
    journal.syncDaily(id: second, blocks: [work(0, 55)], at: end.addingTimeInterval(3600))
    #expect(journal.currentDaily == nil)
    #expect(journal.dailyDrives.last?.closedAt == end)
    #expect(WorkDay(containing: end.addingTimeInterval(-1)).start == WorkDay(containing: morning).start)
    #expect(WorkDay(containing: end).start == end)
}

@Test func hyperfocusOnlyNudgesAfterContinuousDistraction() {
    var check = DistractionCheck()
    let watched: Set<String> = ["chat", "video"]
    let initial = check.shouldRemind(frontmost: "chat", watched: watched, at: morning)
    let switched = check.shouldRemind(frontmost: "video", watched: watched, at: after(0.2))
    let early = check.shouldRemind(frontmost: "video", watched: watched, at: after(0.4))
    let reminder = check.shouldRemind(frontmost: "video", watched: watched, at: after(0.5))
    let paused = check.shouldRemind(frontmost: "video", watched: [], at: after(1))
    let returned = check.shouldRemind(frontmost: "work", watched: watched, at: after(2))
    #expect(!initial && !switched && !early && reminder && !paused && !returned)
}

@Test func lateDayflowBatchCannotJumpALiveTimer() throws {
    let route = try USRoadTrip()
    var journal = Journal()
    var clock = AmbientClock()
    let start = after(20)
    journal.startLiveDaily(on: route, stop: route.stops[3], categories: ["Econ"],
                           blocks: [work(0, 3)], at: start)
    let id = try #require(journal.currentDaily?.id)
    #expect(journal.currentDaily?.workSeconds == 180)
    for tick in 0...6 {
        let now = start.addingTimeInterval(Double(tick))
        let state = clock.sample(&journal, at: now, idleSeconds: 1, excluded: false)
        #expect(state == .running)
        if tick == 3 { journal.syncDaily(id: id, blocks: [work(0, 18)], at: now) }
        if tick == 4 { journal.syncDaily(id: id, blocks: [], at: now) }
        #expect(journal.currentDaily?.workSeconds == Double(180 + tick))
        #expect(journal.currentDaily?.position == Double(180 + tick))
    }
}

@Test func previousDailyKeepsSavedTimeUntilLiveOptIn() throws {
    let route = try USRoadTrip()
    var journal = Journal()
    journal.setDailyDestination(on: route, stop: route.stops[3], categories: ["Econ"], includeEarlier: true, at: after(20))
    let id = try #require(journal.currentDaily?.id)
    journal.syncDaily(id: id, blocks: [work(0, 18.15)], at: after(20))
    let saved = try JSONEncoder().encode(journal)
    #expect(!String(decoding: saved, as: UTF8.self).contains("livePaused"))
    journal = try JSONDecoder().decode(Journal.self, from: saved)
    var clock = AmbientClock()
    let status = clock.sample(&journal, at: after(25), idleSeconds: 0, excluded: false)
    #expect(status == .awaitingConsent)
    #expect(journal.currentDaily?.workSeconds == 1089)
    journal.setLivePaused(false, id: id)
    _ = clock.sample(&journal, at: after(26), idleSeconds: 0, excluded: false)
    _ = clock.sample(&journal, at: after(26).addingTimeInterval(1), idleSeconds: 0, excluded: false)
    #expect(journal.currentDaily?.workSeconds == 1090)
    #expect(journal.currentDaily?.id == id)
    journal.setLivePaused(true, id: id)
    let restored = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
    #expect(restored.currentDaily?.livePaused == true)
    #expect(restored.currentDaily?.workSeconds == 1090)
}

@Test func ambientCountsOnlyConsecutiveActiveSamples() throws {
    let route = try USRoadTrip()
    var journal = Journal()
    journal.startLiveDaily(on: route, stop: route.stops[3], at: morning)
    let id = try #require(journal.currentDaily?.id)
    var clock = AmbientClock()
    func check(_ seconds: Double, _ expected: AmbientStatus, _ total: Double,
               idle: Double = 0, excluded: Bool = false, away: Bool = false) {
        let state = clock.sample(&journal, at: morning.addingTimeInterval(seconds),
                                 idleSeconds: idle, excluded: excluded, away: away)
        #expect(state == expected)
        #expect(journal.currentDaily?.workSeconds == total)
    }
    check(0, .running, 0)
    check(1, .running, 1)
    check(2, .excludedApp, 1, excluded: true)
    check(3, .idle, 1, idle: 300)
    check(4, .away, 1, away: true)
    check(5, .running, 1)
    check(6, .running, 2)
    check(906, .running, 2)
    check(907, .running, 3)
    journal.beginTrip(task: "Lecture", target: nil, on: route, at: morning.addingTimeInterval(907))
    check(908, .manualRide, 3)
    journal.pauseOrResumeTrip(at: morning.addingTimeInterval(908))
    check(909, .manualRide, 3)
    journal.parkTrip(on: route, at: morning.addingTimeInterval(909))
    check(910, .running, 3)
    check(911, .running, 4)
    journal.setLivePaused(true, id: id)
    check(912, .paused, 4)
    journal.setLivePaused(false, id: id)
    check(913, .running, 4)
    clock = AmbientClock()
    check(914, .running, 4)
    check(915, .running, 5)
    let end = WorkDay(containing: morning).end
    _ = clock.sample(&journal, at: end.addingTimeInterval(-1), idleSeconds: 0, excluded: false)
    let state = clock.sample(&journal, at: end.addingTimeInterval(1), idleSeconds: 0, excluded: false)
    #expect(state == .off)
    #expect(journal.currentDaily == nil)
    #expect(journal.dailyDrives.last?.closedAt == end)
    #expect(journal.dailyDrives.last?.workSeconds == 6)
}
