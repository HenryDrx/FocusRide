import SwiftUI
import AppKit
import Combine
import RideCore

@main
struct FocusRideApp: App {
    @StateObject private var model: RideModel
    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let testFile = ProcessInfo.processInfo.environment["FOCUSRIDE_TEST_JOURNAL"].map { URL(fileURLWithPath: $0) }
        let file = JournalFile(url: testFile ?? support.appendingPathComponent("FocusRide/journal.json"))
        _model = StateObject(wrappedValue: RideModel(file: file))
    }
    var body: some Scene {
        Window("FocusRide", id: "dashboard") {
            FocusRideHome(model: model).frame(minWidth: 770, minHeight: 550)
        }.defaultSize(width: 1060, height: 720).windowStyle(.hiddenTitleBar)
        MenuBarExtra {
            RideMenu(model: model)
        } label: {
            if let session = model.journal.expedition?.session {
                let time = tripClock(session, at: model.now)
                if session.runningSince == nil { Label(time, systemImage: "pause.fill") }
                else if model.reminderVisible { Label(time, systemImage: "arrow.uturn.left.circle.fill") }
                else if session.isHyperfocus { Label(time, systemImage: "moon.fill") }
                else { Label { Text(time) } icon: { BendMark.image } }
            } else if let drive = model.journal.active {
                let time = clockText(drive.countdownReading(at: model.now))
                if drive.runningSince == nil { Label(time, systemImage: "pause.fill") }
                else { Label { Text(time) } icon: { BendMark.image } }
            } else { BendMark.image.accessibilityLabel("FocusRide") }
        }
    }
}

private struct RideMenu: View {
    @ObservedObject var model: RideModel
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        if let session = model.journal.expedition?.session {
            if model.reminderVisible { Text("Ready to return to your task?") }
            Text(session.task.isEmpty ? model.tripRoute?.info.name ?? "FocusRide" : session.task)
            Button(session.runningSince == nil ? "Resume" : "Pause") { model.pauseTrip() }
            Button("Finish focus") { model.parkTrip() }
        } else if let drive = model.journal.active {
            Text("To \(drive.road.destination.name)")
            Button(drive.runningSince == nil ? "Resume drive" : "Pause drive") { model.pauseResume() }
        } else if model.journal.showingArrival, let stop = model.journal.parkedAt {
            Text("Arrived at \(stop.name)")
        }
        if let daily = model.journal.currentDaily {
            Text("Ambient · " + daily.destination.name + " · " + String(Int(daily.fraction * 100)) + "%")
            Text(model.ambientStatus.title + " · " + clockText(Int(daily.workSeconds)))
            if let paused = daily.livePaused {
                Button(paused ? "Resume Ambient" : "Pause Ambient") { model.setAmbientPaused(!paused, id: daily.id) }
            } else {
                Button("Set up live tracking…") {
                    model.showingAmbient = true
                    openWindow(id: "dashboard"); NSApp.activate(ignoringOtherApps: true)
                }.disabled(model.session != nil || model.journal.active != nil)
            }
        }
        Toggle("Menu bar only", isOn: $model.menuOnly)
        if let id = model.session?.id ?? model.journal.active?.id, !model.menuOnly {
            Button(model.hiddenPillSession == id ? "Show floating timer" : "Hide floating timer") {
                model.hiddenPillSession = model.hiddenPillSession == id ? nil : id
            }
        }
        Button("Open FocusRide") { openWindow(id: "dashboard"); NSApp.activate(ignoringOtherApps: true) }
        Divider()
        Button("Quit FocusRide") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
