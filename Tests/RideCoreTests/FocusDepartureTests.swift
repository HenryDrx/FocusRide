import Foundation
import Testing
@testable import RideCore

private let start = Date(timeIntervalSince1970: 10_000)

@Test func noTimerUntilIgnitionAndOnlyOneSession() throws {
    let road = try USRoadTrip()
    var draft = FocusDeparture(minutes: 45)
    var log = Journal()
    draft.getIn(hasReminderApps: true)
    #expect(draft.step == .duration)
    log.startFocus(draft, on: road, at: start, reminderApps: ["chat"])
    #expect(log == Journal())
    draft.confirmTime()
    draft.task = " Read chapter 3 "
    log.startFocus(draft, on: road, at: start, reminderApps: ["chat"])
    #expect(log == Journal())
    draft.getIn(hasReminderApps: false)
    let ignition = start.addingTimeInterval(30)
    log.startFocus(draft, on: road, at: ignition, reminderApps: ["chat"])
    let session = try #require(log.expedition?.session)
    #expect(session.elapsed(at: ignition) == 0)
    #expect(session.started == ignition)
    #expect(session.target == 2700)
    #expect(session.task == "Read chapter 3")
    #expect(session.watchedApps == nil)
    log.startFocus(draft, on: road, at: ignition.addingTimeInterval(4), reminderApps: [])
    #expect(log.expedition?.session == session)
}

@Test func hyperfocusRequiresAppsAndBackPreservesDraft() throws {
    let route = try USRoadTrip()
    var draft = FocusDeparture()
    draft.confirmTime()
    draft.mode = .hyperfocus
    draft.task = "Writing"
    draft.getIn(hasReminderApps: false)
    #expect(draft.step == .mode)
    draft.getIn(hasReminderApps: true)
    #expect(draft.step == .cockpit)
    draft.back()
    #expect(draft.step == .mode)
    draft.back()
    #expect(draft.step == .duration)
    #expect(draft.task == "Writing" && draft.mode == .hyperfocus)
    draft.setDuration(nil)
    draft.confirmTime()
    draft.getIn(hasReminderApps: true)
    var log = Journal()
    log.startFocus(draft, on: route, at: start, reminderApps: [])
    #expect(log.expedition == nil)
    log.startFocus(draft, on: route, at: start, reminderApps: ["chat"])
    let session = try #require(log.expedition?.session)
    #expect(session.isHyperfocus && session.watchedApps == ["chat"])
    #expect(session.target == nil)
    log.parkTrip(on: route, at: start.addingTimeInterval(30))
    #expect(log.expedition?.entries.last?.hyperfocus == true)
}

@Test func departureDurationBoundsAndBack() {
    var draft = FocusDeparture(minutes: 0)
    #expect(draft.target == 1500)
    draft.setDuration(1440)
    #expect(draft.target == 86400)
    draft.confirmTime()
    draft.setDuration(130)
    #expect(draft.target == 86400)
    draft.back()
    draft.setDuration(1)
    #expect(draft.target == 60)
}
