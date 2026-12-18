import SwiftUI
import RideCore

extension RideModel {
    func focusSubtitle(on route: USRoadTrip) -> String {
        guard let session else { return route.info.name }
        if session.runningSince == nil { return "Paused" }
        if reminderVisible { return session.task.isEmpty ? "Back to focus?" : "Return to " + session.task }
        if let target = session.target, session.elapsed(at: now) >= target { return "Overtime" }
        if !session.task.isEmpty { return session.task }
        let position = session.position(on: route, at: now)
        if route.info.mode == .endurance { return "Lap \(Int(position / route.road.drivingSeconds) + 1)" }
        if let next = route.progress(at: position).next { return "Toward " + next.place.name }
        return "Parked · Still timing"
    }
}

struct FocusTimer: View {
    @ObservedObject var model: RideModel
    let route: USRoadTrip
    let review: TripEntry?
    let layout: DriveLayout
    @Binding var editing: Bool
    let start: () -> Void
    let chooseApps: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var session: TripSession? { model.session }
    private var compact: Bool { layout.compact }

    var body: some View {
        Group {
            if let session {
                running(session)
            } else if let review {
                DriveFinish(route: route, entry: review, compact: compact, done: model.closeTripReview)
            } else if model.departure.step == .mode {
                ModePicker(draft: $model.departure, appCount: model.reminderApps.count, chooseApps: chooseApps)
            } else {
                duration
            }
        }
        .frame(width: layout.column, alignment: .leading)
        .foregroundStyle(DriveInk.light)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: model.departure.step)
    }

    private var duration: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Focus time").font(.system(size: 17, weight: .medium))
                .foregroundStyle(DriveInk.secondary)
            timerButton
                .padding(.bottom, compact ? 11 : 21)
            TimeRuler(minutes: model.departure.minutes) { model.departure.setDuration($0) }
                .frame(height: 54).padding(.horizontal, -7)
            HStack(spacing: compact ? 14 : 20) {
                Button(model.journal.departure(on: route) > 0 ? "Continue journey" : "Start focus", action: start)
                    .buttonStyle(FocusButton()).keyboardShortcut(.defaultAction)
                    .disabled(editing)
                Button("Customize") { model.departure.confirmTime() }
                    .buttonStyle(.plain).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(DriveInk.light)
            }
            .padding(.top, compact ? 26 : 36)
            if let daily = model.journal.currentDaily, daily.livePaused == false {
                Text("Ambient pauses while you focus.").font(.callout)
                    .foregroundStyle(DriveInk.secondary).padding(.top, 12)
            }
        }
    }

    private var timerButton: some View {
        Button { editing = true } label: {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                if let session {
                    Text(tripClock(session, at: model.now))
                        .font(.system(size: compact ? 76 : 92, weight: .light)).monospacedDigit().tracking(-3)
                } else if let minutes = model.departure.minutes {
                    Text(String(minutes))
                        .font(.system(size: compact ? 104 : 120, weight: .light)).tracking(minutes > 99 ? -1 : -3)
                        .contentTransition(reduceMotion ? .identity : .numericText(value: Double(minutes)))
                    Text("min").font(.system(size: compact ? 29 : 34, weight: .regular))
                } else {
                    Text("Untimed").font(.system(size: 70, weight: .light)).tracking(-2)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(DriveInk.secondary)
                    .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + 7 }
            }
            .lineLimit(1).minimumScaleFactor(0.46)
            .frame(maxWidth: layout.column, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .help("Change duration or choose no time limit")
        .accessibilityHint("Edit total focus duration")
        .popover(isPresented: $editing, arrowEdge: .trailing) {
            TimerEditor(target: session == nil ? model.departure.target : session?.target, running: session != nil) { minutes in
                if session == nil { model.departure.setDuration(minutes) }
                else { model.setTripTarget(minutes.map { Double($0 * 60) }) }
                editing = false
            }.environment(\.colorScheme, .light).foregroundStyle(Ink.text)
        }
    }

    private func running(_ session: TripSession) -> some View {
        let paused = session.runningSince == nil
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: paused ? "pause.fill" : session.isHyperfocus ? "moon.fill" : "scope")
                    .foregroundStyle(DriveInk.sun)
                Text(model.focusSubtitle(on: route)).lineLimit(1)
            }.font(.system(size: 16, weight: .medium))
            timerButton.padding(.vertical, 10)
            if let target = session.target {
                ProgressView(value: min(1, session.elapsed(at: model.now) / target))
                    .tint(DriveInk.sun).controlSize(.small).accessibilityLabel("Focus progress")
            }
            HStack(spacing: 13) {
                Button { model.pauseTrip() } label: {
                    Image(systemName: paused ? "play.fill" : "pause.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(DriveInk.night)
                        .frame(width: 51, height: 51).background(DriveInk.light, in: Circle())
                }.buttonStyle(.plain).help(paused ? "Resume" : "Pause")
                    .accessibilityLabel(paused ? "Resume" : "Pause").keyboardShortcut(.space, modifiers: [])
                Button("Finish") { model.parkTrip() }.buttonStyle(FocusButton(secondary: true))
            }.padding(.top, 32)
            if !model.localWeather.isEmpty && model.atmosphere.weatherEnabled {
                HStack {
                    Text(model.localWeather)
                    if let zone = model.localZone {
                        Text(model.now.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone)))
                    }
                }.font(.callout).foregroundStyle(DriveInk.secondary).padding(.top, 16)
            }
        }
    }
}

private struct DriveFinish: View {
    let route: USRoadTrip
    let entry: TripEntry
    let compact: Bool
    let done: () -> Void
    @State private var photo: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 16 : 23) {
            Label("Drive complete", systemImage: "flag.checkered")
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(DriveInk.sun)
            ZStack(alignment: .bottomLeading) {
                if let photo {
                    Image(nsImage: photo).resizable().scaledToFill().accessibilityHidden(true)
                } else {
                    Overlook()
                }
            }
            .frame(maxWidth: .infinity).frame(height: compact ? 128 : 166).clipped()
            .overlay {
                LinearGradient(colors: [.clear, DriveInk.night.opacity(0.91)], startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                Text(route.info.name).font(.system(size: 21, weight: .semibold))
                    .lineLimit(2).minimumScaleFactor(0.8).padding(15)
            }
            .overlay(alignment: .topTrailing) {
                if let url = route.info.photoSource.flatMap(URL.init(string:)) {
                    Link(destination: url) {
                        Image(systemName: "info.circle").padding(7).background(DriveInk.night.opacity(0.67), in: Circle())
                    }.buttonStyle(.plain).help(route.info.credit ?? "Photo credit")
                        .accessibilityLabel(route.info.credit ?? "Photo credit").padding(9)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.16)))
            HStack(spacing: 12) {
                reading("Focused", clockText(Int(entry.focusSeconds)))
                reading("Distance", miles(entry.drivenMeters(on: route)))
            }
            Button("Done", action: done).buttonStyle(FocusButton()).keyboardShortcut(.defaultAction)
        }
        .onAppear {
            if let file = route.info.resource, let url = JourneyCatalog.asset(file, extension: "jpg") {
                photo = NSImage(contentsOf: url)
            }
        }
    }

    private func reading(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 14, weight: .medium)).foregroundStyle(DriveInk.secondary)
            Text(value).font(.system(size: compact ? 26 : 31, weight: .medium)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.58)
        }.frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct TimerEditor: View {
    let running: Bool
    let save: (Int?) -> Void
    @State private var minutes: String
    @Environment(\.dismiss) private var dismiss
    private var value: Int? {
        guard let n = Int(minutes.trimmingCharacters(in: .whitespaces)), (1...1440).contains(n) else { return nil }
        return n
    }

    init(target: Double?, running: Bool, save: @escaping (Int?) -> Void) {
        self.running = running
        self.save = save
        _minutes = State(initialValue: String(Int((target ?? 1500) / 60)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(running ? "Total duration" : "Focus duration").font(.headline)
                Spacer()
                TextField("25", text: $minutes).frame(width: 60).accessibilityLabel("Minutes")
                Text("min").foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                ForEach([15, 25, 45, 60], id: \.self) { preset in
                    Button { minutes = String(preset) } label: {
                        Text("\(preset)").font(.body.weight(.medium))
                            .frame(maxWidth: .infinity).frame(height: 31)
                            .foregroundStyle(value == preset ? .white : Ink.text)
                            .background(value == preset ? Ink.blue : Ink.paper, in: Capsule())
                    }.buttonStyle(.plain).accessibilityLabel("\(preset) minutes")
                        .accessibilityAddTraits(value == preset ? .isSelected : [])
                }
            }
            if value == nil { Text("Enter 1 to 1,440 minutes.").foregroundStyle(.secondary) }
            HStack {
                Button("No time limit") { save(nil) }.buttonStyle(.link)
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                    .padding(.horizontal, 6)
                Button("Done") { if let value { save(value) } }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(value == nil)
            }
        }.padding(18).frame(width: 300)
    }
}
