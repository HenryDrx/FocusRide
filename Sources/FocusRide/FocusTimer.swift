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
    let layout: AtlasLayout
    let pace: Double
    @Binding var editing: Bool
    let showingMap: Bool
    let toggleMap: () -> Void
    let changeRoad: () -> Void
    let explore: (Place) -> Void
    let start: () -> Void
    let chooseApps: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var session: TripSession? { model.session }
    private var compact: Bool { layout.compact }
    private var departure: Double { model.journal.departure(on: route) }

    var body: some View {
        Group {
            if let session {
                running(session)
            } else if let review {
                finish(review)
            } else if model.departure.step == .mode {
                ModePicker(draft: $model.departure, appCount: model.reminderApps.count,
                           compact: compact, chooseApps: chooseApps) { roadTitle }
            } else {
                duration
            }
        }
        .frame(width: layout.column, alignment: .leading)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: model.departure.step)
    }

    @ViewBuilder private var roadTitle: some View {
        let title = Text(route.info.name)
            .font(.system(size: 26, weight: .medium)).tracking(-0.62)
            .multilineTextAlignment(.leading).lineLimit(2)
            .minimumScaleFactor(0.84).fixedSize(horizontal: false, vertical: true)
        if session != nil {
            title
        } else {
            let hint = showingMap ? "Show travel print" : "Show route map"
            if review == nil && model.departure.step == .duration {
                HStack(spacing: 8) {
                    Button(action: changeRoad) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            title
                            Image(systemName: "chevron.down")
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(AtlasInk.muted)
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Change road")
                    .accessibilityLabel("Change road, " + route.info.name)
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    Button(action: toggleMap) { mapIcon }
                        .buttonStyle(.plain).help(hint).accessibilityLabel(hint)
                        .keyboardShortcut("m", modifiers: [.command, .shift])
                }
            } else {
                Button(action: toggleMap) {
                    HStack(spacing: 7) {
                        title.frame(maxWidth: .infinity, alignment: .leading)
                        mapIcon
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(hint)
                    .accessibilityLabel(route.info.name + ", " + hint)
            }
        }
    }

    private var mapIcon: some View {
        Image(systemName: showingMap ? "photo" : "map")
            .font(.system(size: 17, weight: .medium)).foregroundStyle(AtlasInk.cypress)
            .frame(width: 36, height: 36).contentShape(Rectangle())
    }

    private var itinerary: some View {
        let position = departure
        let local = route.localPosition(position)
        let progress = route.progress(at: position)
        let stop = route.stops.last(where: { $0.seconds <= local }) ?? route.stops[0]
        let traveled = max(0, progress.meters - stop.meters)
        let current = traveled < 1 ? stop.place.name :
            (traveled < 81 ? "Just past " : miles(traveled) + " past ") + stop.place.name
        let next = progress.next?.place.name ?? route.road.destination.name
        let parked = position > 0
        return HStack(spacing: 10) {
            VStack(spacing: 0) {
                Circle().strokeBorder(AtlasInk.cypress, lineWidth: 1.7).frame(width: 9, height: 9)
                Rectangle().fill(AtlasInk.ocean).frame(width: 1.1, height: 17)
                Circle().fill(AtlasInk.vermilion).frame(width: 9, height: 9)
            }.accessibilityHidden(true)
            Grid(alignment: .leading, horizontalSpacing: 13, verticalSpacing: 7) {
                GridRow {
                    Text(parked ? "Parked" : "From").foregroundStyle(AtlasInk.muted)
                    Text(current).help(current)
                }.accessibilityElement(children: .combine)
                GridRow {
                    Text("Next").foregroundStyle(AtlasInk.muted)
                    Text(next).help(next)
                }.accessibilityElement(children: .combine)
            }
            .font(.system(size: 14)).lineLimit(1).minimumScaleFactor(0.92)
        }
    }

    private var estimate: some View {
        let end = route.plannedEnd(from: departure, target: model.departure.target, pace: pace)
        let circuit = route.info.mode == .endurance
        let progress = route.progress(at: departure)
        let distance = end.map { route.totalMeters(at: $0) - route.totalMeters(at: departure) }
            ?? (circuit ? route.road.meters : (progress.next?.meters ?? route.road.meters) - progress.meters)
        return HStack {
            Text(end != nil ? "Estimated distance" : circuit ? "Distance per lap" : "To the next stop")
                .foregroundStyle(AtlasInk.muted)
            Spacer(minLength: 6)
            Text(miles(distance)).monospacedDigit().fontWeight(.medium)
        }
        .font(.system(size: 14)).lineLimit(1).minimumScaleFactor(0.86)
        .accessibilityElement(children: .combine)
    }

    private var duration: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 10)
            roadTitle
            itinerary.padding(.top, compact ? 12 : 18)
            Spacer(minLength: 14)
            Text("Focus time").font(.system(size: 14, weight: .medium)).foregroundStyle(AtlasInk.muted)
            timerButton.padding(.top, 3)
            TimeRuler(minutes: model.departure.minutes) { model.departure.setDuration($0) }
                .frame(height: 54).padding(.top, compact ? 10 : 18)
            estimate.padding(.top, compact ? 14 : 25)
            Spacer(minLength: 16)
            if let daily = model.journal.currentDaily, daily.livePaused == false {
                Text("Ambient pauses while you focus.").font(.callout)
                    .foregroundStyle(AtlasInk.muted).padding(.bottom, 10)
            }
            Button(departure > 0 ? "Continue journey" : "Start focus", action: start)
                .buttonStyle(AtlasButton()).keyboardShortcut(.defaultAction)
                .disabled(editing)
            Button { model.departure.confirmTime() } label: {
                Label("Customize", systemImage: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .medium))
                    .frame(maxWidth: .infinity, minHeight: 36).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(AtlasInk.cypress)
            .padding(.top, compact ? 6 : 12)
        }
    }

    private var timerButton: some View {
        Button { editing = true } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let session {
                    Text(tripClock(session, at: model.now))
                        .font(.system(size: 62, weight: .medium)).monospacedDigit().tracking(-2)
                } else if let minutes = model.departure.minutes {
                    Text(String(minutes))
                        .font(.system(size: 52, weight: .medium)).tracking(-1.6)
                        .contentTransition(reduceMotion ? .identity : .numericText(value: Double(minutes)))
                    Text("min").font(.system(size: 21, weight: .medium)).foregroundStyle(AtlasInk.muted)
                } else {
                    Text("Untimed").font(.system(size: 47, weight: .medium)).tracking(-1.4)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(AtlasInk.muted)
                    .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + 4 }
            }
            .lineLimit(1).minimumScaleFactor(0.55)
            .frame(maxWidth: layout.column, minHeight: 62, alignment: .leading)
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
            }.environment(\.colorScheme, .light).foregroundStyle(AtlasInk.ink)
        }
    }

    private func running(_ session: TripSession) -> some View {
        let paused = session.runningSince == nil
        return VStack(alignment: .leading, spacing: 0) {
            roadTitle
            Text(model.focusSubtitle(on: route)).font(.system(size: 15))
                .foregroundStyle(AtlasInk.muted).lineLimit(2).padding(.top, 9)
            timerButton.padding(.top, compact ? 20 : 40)
            if let target = session.target {
                ProgressView(value: min(1, session.elapsed(at: model.now) / target))
                    .tint(AtlasInk.cypress).controlSize(.small).accessibilityLabel("Focus progress")
            }
            HStack(spacing: 14) {
                Button(paused ? "Resume" : "Pause") { model.pauseTrip() }
                    .buttonStyle(AtlasButton()).keyboardShortcut(.space, modifiers: [])
                Button("Finish") { model.parkTrip() }
                    .buttonStyle(.plain).font(.system(size: 15, weight: .medium)).frame(width: 83, height: 42)
            }.padding(.top, 28)
            if !model.localWeather.isEmpty && model.atmosphere.weatherEnabled {
                HStack {
                    Text(model.localWeather)
                    if let zone = model.localZone {
                        Text(model.now.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone)))
                    }
                }.font(.callout).foregroundStyle(AtlasInk.muted).padding(.top, 16)
            }
        }
    }

    private func finish(_ entry: TripEntry) -> some View {
        let stop = route.parkingSpot(at: entry.endPosition)
        return VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 8)
            HStack {
                Text("Drive complete").fontWeight(.medium).foregroundStyle(AtlasInk.cypress)
                Spacer()
                Text(entry.parked.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(AtlasInk.muted)
            }.font(.system(size: 14))
            roadTitle.padding(.top, compact ? 6 : 11)
            TripPrint(route: route.info)
                .frame(height: compact ? 121 : min(218, layout.size.height * 0.25))
                .padding(.top, compact ? 9 : 18)
            Button { explore(stop) } label: {
                HStack(spacing: 7) {
                    Image(systemName: "mappin.and.ellipse").foregroundStyle(AtlasInk.vermilion)
                    Text(stop.name).lineLimit(1).truncationMode(.tail)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                }.font(.system(size: 14)).frame(minHeight: 36).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Explore " + stop.name)
            Spacer(minLength: 9)
            HStack(spacing: 12) {
                reading("Focused", clockText(Int(entry.focusSeconds)))
                reading("Distance", miles(entry.drivenMeters(on: route)))
            }
            Spacer(minLength: 12)
            Button("Done", action: model.closeTripReview).buttonStyle(AtlasButton()).keyboardShortcut(.defaultAction)
        }
    }

    private func reading(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 14)).foregroundStyle(AtlasInk.muted)
            Text(value).font(.system(size: layout.narrow ? 24 : 29, weight: .medium)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.58)
        }.frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Keep the real photograph and its attribution with the completed journey.
private struct TripPrint: View {
    let route: RouteInfo
    @State private var photo: NSImage?

    var body: some View {
        GeometryReader { geometry in
            if let photo {
                Image(nsImage: photo).resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                    .accessibilityLabel(route.name)
            } else {
                AtlasPrint(route: route)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let url = route.photoSource.flatMap(URL.init(string:)) {
                Link(destination: url) {
                    Image(systemName: "info.circle").foregroundStyle(AtlasInk.ink)
                        .frame(width: 30, height: 30).background(AtlasInk.paper)
                }.buttonStyle(.plain).help(route.credit ?? "Photo credit")
                    .accessibilityLabel(route.credit ?? "Photo credit")
            }
        }
        .padding(6).background(.white)
        .overlay(Rectangle().strokeBorder(AtlasInk.ink.opacity(0.17)))
        .onAppear {
            if let file = route.resource, let url = JourneyCatalog.asset(file, extension: "jpg") {
                photo = NSImage(contentsOf: url)
            }
        }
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
                Text("min").foregroundStyle(AtlasInk.muted)
            }
            HStack(spacing: 6) {
                ForEach([15, 25, 45, 60], id: \.self) { preset in
                    Button { minutes = String(preset) } label: {
                        Text("\(preset)").font(.body.weight(.medium))
                            .frame(maxWidth: .infinity).frame(height: 31)
                            .foregroundStyle(value == preset ? .white : AtlasInk.ink)
                            .background(value == preset ? AtlasInk.cypress : .white, in: RoundedRectangle(cornerRadius: 5))
                    }.buttonStyle(.plain).accessibilityLabel("\(preset) minutes")
                        .accessibilityAddTraits(value == preset ? .isSelected : [])
                }
            }
            if value == nil { Text("Enter 1 to 1,440 minutes.").foregroundStyle(AtlasInk.muted) }
            HStack {
                Button("No time limit") { save(nil) }.buttonStyle(.link)
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                    .padding(.horizontal, 6)
                Button("Done") { if let value { save(value) } }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(value == nil)
            }
        }.padding(18).frame(width: 300).background(AtlasInk.paper).tint(AtlasInk.cypress)
    }
}
