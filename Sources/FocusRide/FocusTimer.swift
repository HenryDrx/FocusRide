import SwiftUI
import RideCore

struct FocusTimer: View {
    @ObservedObject var model: RideModel
    let route: USRoadTrip
    let review: TripEntry?
    let target: Double?
    let start: () -> Void
    @Binding var task: String
    @Binding var editing: Bool
    let setTarget: (Double?) -> Void
    private var session: TripSession? { model.session }

    var body: some View {
        VStack(spacing: 13) {
            if let session {
                running(session)
            } else if let review {
                finished(review)
            } else {
                HStack(spacing: 18) {
                    timerButton
                    Spacer(minLength: 0)
                    Button(action: start) {
                        Label("Start focus", systemImage: "play.fill")
                    }.buttonStyle(FocusButton()).keyboardShortcut(.defaultAction)
                }
                if let daily = model.journal.currentDaily, daily.livePaused == false {
                    Text("Ambient pauses while you focus.").font(.callout).foregroundStyle(Ink.muted)
                }
            }
        }
        .foregroundStyle(Ink.text)
        .padding(.horizontal, 22).padding(.vertical, 18)
        .frame(width: 412)
        .background {
            RoundedRectangle(cornerRadius: 27, style: .continuous)
                .fill(.white.opacity(0.97))
                .shadow(color: Ink.forest.opacity(0.16), radius: 17, y: 6)
                .shadow(color: Ink.forest.opacity(0.08), radius: 3, y: 1)
        }
    }

    private var timerButton: some View {
        Button { editing = true } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if let session {
                        Text(tripClock(session, at: model.now)).monospacedDigit()
                    } else if let target {
                        Text(String(Int(target / 60))).monospacedDigit()
                        Text("min").font(.system(size: 22, weight: .medium, design: .rounded))
                    } else {
                        Text("Untimed").font(.system(size: 33, weight: .semibold, design: .rounded))
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(Ink.muted)
                        .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + 7 }
                        .padding(.leading, 3)
                }.font(.system(size: 40, weight: .semibold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.70)
                HStack(spacing: 6) {
                    if session?.isHyperfocus ?? (model.remindersEnabled && !model.reminderApps.isEmpty) {
                        Image(systemName: "bell.fill").accessibilityLabel("Reminders on")
                    }
                    Text(subtitle).lineLimit(1)
                }.font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.muted)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .help(session == nil ? "Change duration or add a task" : "Change duration")
        .accessibilityHint(session == nil ? "Edit focus duration and task" : "Edit total focus duration")
        .popover(isPresented: $editing, arrowEdge: .top) {
            TimerEditor(target: session == nil ? target : session?.target, task: session == nil ? $task : nil) { seconds in
                if session == nil { setTarget(seconds) } else { model.setTripTarget(seconds) }
                editing = false
            }
        }
    }

    private var subtitle: String {
        guard let session else { return task.isEmpty ? route.info.name : task }
        if session.runningSince == nil { return "Paused" }
        if model.reminderVisible { return session.task.isEmpty ? "Back to focus?" : "Return to " + session.task }
        if let target = session.target, session.elapsed(at: model.now) >= target { return "Overtime" }
        if !session.task.isEmpty { return session.task }
        let position = session.position(on: route, at: model.now)
        if route.info.mode == .endurance { return "Lap \(Int(position / route.road.drivingSeconds) + 1)" }
        if let next = route.progress(at: position).next { return "Toward " + next.place.name }
        return "Parked · Still timing"
    }

    @ViewBuilder private func running(_ session: TripSession) -> some View {
        let paused = session.runningSince == nil
        HStack(spacing: 10) {
            timerButton
            Spacer(minLength: 0)
            Button { model.pauseTrip() } label: {
                Image(systemName: paused ? "play.fill" : "pause.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 46, height: 46).background(Ink.paper, in: Circle())
            }.buttonStyle(.plain).help(paused ? "Resume" : "Pause")
                .accessibilityLabel(paused ? "Resume" : "Pause").keyboardShortcut(.space, modifiers: [])
            Button("Finish") { model.parkTrip() }.buttonStyle(FocusButton())
        }
        if let target = session.target {
            ProgressView(value: min(1, session.elapsed(at: model.now) / target))
                .tint(Ink.blue).controlSize(.small).accessibilityLabel("Focus progress")
        }
        if !model.localWeather.isEmpty && model.atmosphere.weatherEnabled {
            HStack {
                Text(model.localWeather)
                if let zone = model.localZone {
                    Text(model.now.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone)))
                }
            }.font(.callout).foregroundStyle(Ink.muted)
        }
    }

    private func finished(_ entry: TripEntry) -> some View {
        let distance = route.totalMeters(at: entry.endPosition) - route.totalMeters(at: entry.startPosition)
        return HStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 29)).foregroundStyle(Ink.blue)
            VStack(alignment: .leading, spacing: 5) {
                Text(clockText(Int(entry.focusSeconds)) + " focused")
                    .font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(miles(distance) + " · " + route.info.name).font(.callout).foregroundStyle(Ink.muted)
            }.lineLimit(1).minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            Button("Done") { model.closeTripReview() }.buttonStyle(FocusButton()).keyboardShortcut(.defaultAction)
        }
    }
}

private struct FocusButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 15, weight: .semibold))
            .lineLimit(1).fixedSize().padding(.horizontal, 23).frame(height: 46)
            .foregroundStyle(.white).background(Ink.blue, in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.45)
    }
}

private struct TimerEditor: View {
    let task: Binding<String>?
    let save: (Double?) -> Void
    @State private var minutes: String
    @State private var title: String
    @Environment(\.dismiss) private var dismiss
    private var value: Int? {
        guard let n = Int(minutes.trimmingCharacters(in: .whitespaces)), (1...1440).contains(n) else { return nil }
        return n
    }

    init(target: Double?, task: Binding<String>?, save: @escaping (Double?) -> Void) {
        self.task = task
        self.save = save
        _minutes = State(initialValue: String(Int((target ?? 1500) / 60)))
        _title = State(initialValue: task?.wrappedValue ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(task == nil ? "Total duration" : "Focus duration").font(.headline)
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
            if task != nil {
                TextField("Add a task (optional)", text: $title)
                    .accessibilityLabel("Task").textFieldStyle(.roundedBorder)
            }
            HStack {
                Button("No time limit") { apply(nil) }.buttonStyle(.link)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Done") { if let value { apply(Double(value * 60)) } }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(value == nil)
            }
        }.padding(18).frame(width: 300)
    }

    private func apply(_ seconds: Double?) {
        task?.wrappedValue = title.trimmingCharacters(in: .whitespacesAndNewlines)
        save(seconds)
    }
}
