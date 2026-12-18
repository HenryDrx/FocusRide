import SwiftUI
import RideCore

/// The parked car and the running timer share the same instrument.
struct CockpitView: View {
    @ObservedObject var model: RideModel
    let route: USRoadTrip
    let start: () -> Void
    let showMap: () -> Void

    private var session: TripSession? { model.session }
    private var timed: Bool {
        if let session { return session.target != nil }
        return model.departure.minutes != nil
    }
    private var progress: Double {
        if let session { return session.focusProgress(on: route, at: model.now) }
        if timed { return 0 }
        return route.progress(at: model.journal.departure(on: route)).meters / route.road.meters
    }
    private var subtitle: String {
        if session != nil { return model.focusSubtitle(on: route) }
        let task = model.departure.task.trimmingCharacters(in: .whitespacesAndNewlines)
        return task.isEmpty ? model.departure.mode.rawValue : task
    }

    var body: some View {
        let time = session.map { tripClock($0, at: model.now) }
            ?? model.departure.minutes.map { clockText($0 * 60) } ?? "Untimed"
        DriveInstrument(model: model, roadName: route.info.name,
                        resource: route.info.resource ?? route.info.id.components(separatedBy: "-v")[0],
                        time: time, subtitle: subtitle,
                        timed: timed, progress: progress,
                        state: session.map { .running(paused: $0.runningSince == nil, pause: model.pauseTrip,
                                                      finishLabel: "Finish", finish: model.parkTrip) }
                            ?? .ready(start), showMap: showMap)
    }
}

struct DriveInstrument: View {
    enum Phase {
        case ready(() -> Void)
        case running(paused: Bool, pause: () -> Void, finishLabel: String, finish: () -> Void)
    }

    @ObservedObject var model: RideModel
    let roadName: String
    var resource: String = "custom"
    let time: String
    let subtitle: String
    let timed: Bool
    let progress: Double
    let state: Phase
    let showMap: () -> Void
    @State private var editing = false
    @EnvironmentObject private var playback: PrintPlayback
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var showsSubtitle: Bool {
        guard let session = model.session else { return true }
        // Avoid repeating the next stop or lap beside the route.
        return !session.task.isEmpty || session.runningSince == nil || model.reminderVisible
            || (session.target.map { session.elapsed(at: model.now) >= $0 } ?? false)
    }

    private var motionClock: PrintClock {
        if let trip = model.session {
            return PrintClock(sessionID: trip.id, since: trip.runningSince,
                              banked: trip.elapsed(at: trip.runningSince ?? model.now))
        }
        if let drive = model.journal.active {
            return PrintClock(sessionID: drive.id, since: drive.runningSince, banked: drive.bankedSeconds)
        }
        return PrintClock()
    }

    var body: some View {
        GeometryReader { geometry in
            let layout = AtlasLayout(size: geometry.size)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    header.padding(.top, layout.top)
                    Spacer(minLength: 16)
                    heading(layout)
                    if showsSubtitle {
                        Text(subtitle)
                            .font(.system(size: 15)).foregroundStyle(AtlasInk.muted)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 7)
                    }
                    clock.padding(.top, layout.compact ? 18 : 30)
                    ProgressView(value: progress)
                        .progressViewStyle(QuietProgress())
                        .frame(height: 12)
                        .accessibilityLabel(timed ? "Focus progress" : "Route progress")
                        .padding(.top, 10)
                    if let trip = model.session, let route = model.tripRoute {
                        RoadProgress(route: route, reading: JourneyReading(trip, on: route, at: model.now),
                                     compact: layout.compact || layout.narrow)
                            .padding(.top, layout.compact ? 20 : 30)
                    }
                    Spacer(minLength: 16)
                    if let error = model.storageMessage {
                        HStack {
                            Text(error)
                            Button("Reload") { model.loadJournal() }.buttonStyle(.bordered)
                        }.padding(.bottom, 12)
                    }
                    controls
                }
                .padding(.horizontal, layout.inset)
                .padding(.bottom, layout.bottom)
                .frame(width: layout.panel)
                .background(AtlasInk.paper)

                LivingPrint(key: resource, clock: motionClock, playback: playback)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .foregroundStyle(AtlasInk.ink)
            .tint(AtlasInk.cypress)
            .buttonStyle(.plain)
            .environment(\.colorScheme, .light)
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            if case .running = state {
                DriveWordmark(color: AtlasInk.ink)
                Spacer(minLength: 0)
                let hint = reduced ? "Reduce Motion is on" : playback.still ? "Animate print" : "Keep print still"
                Button { playback.still.toggle() } label: {
                    Image(systemName: playback.still || reduced ? "livephoto.slash" : "livephoto")
                        .frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .help(hint).accessibilityLabel(hint).disabled(reduced)
                Button(action: showMap) {
                    Image(systemName: "map")
                        .frame(width: 36, height: 36).contentShape(Rectangle())
                }.help("Show route map").accessibilityLabel("Show route map")
                    .keyboardShortcut("m", modifiers: [.command, .shift])
            } else {
                Button { model.departure.back() } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(.system(size: 15, weight: .medium)).frame(height: 36)
                }.keyboardShortcut(.cancelAction).help("Back to mode")
            }
        }.font(.system(size: 17))
    }

    @ViewBuilder private func heading(_ layout: AtlasLayout) -> some View {
        let title = Text(roadName)
            .font(.system(size: layout.narrow ? 23 : 26, weight: .medium))
            .tracking(-0.5).lineLimit(2).minimumScaleFactor(0.8)
            .multilineTextAlignment(.leading)
        if case .running = state {
            Button(action: showMap) { title }
                .help("Show route map").accessibilityHint("Show route map")
        } else {
            title
        }
    }

    @ViewBuilder private var clock: some View {
        let display = Text(time)
            .font(.system(size: 48, weight: .medium)).monospacedDigit().tracking(-1)
            .lineLimit(1).minimumScaleFactor(0.7)
        if let session = model.session {
            Button { editing = true } label: {
                HStack(spacing: 10) {
                    display
                    Spacer(minLength: 0)
                    Label("Edit duration", systemImage: "pencil")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(AtlasInk.cypress)
                        .lineLimit(1).minimumScaleFactor(0.85)
                        .frame(minHeight: 34)
                }
            }
                .help("Edit duration").accessibilityHint("Change total duration")
                .popover(isPresented: $editing) {
                    TimerEditor(target: session.target, running: true) { minutes in
                        model.setTripTarget(minutes.map { Double($0 * 60) })
                        editing = false
                    }.environment(\.colorScheme, .light).foregroundStyle(AtlasInk.ink)
                }
        } else {
            display
        }
    }

    @ViewBuilder private var controls: some View {
        switch state {
        case let .running(paused, pause, finishLabel, finish):
            HStack(spacing: 17) {
                Button(action: pause) {
                    Label(paused ? "Resume" : "Pause", systemImage: paused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(AtlasButton())
                .help(paused ? "Resume" : "Pause").keyboardShortcut(.space, modifiers: [])
                Button(action: finish) {
                    Text(finishLabel).frame(width: 88, height: 46).contentShape(Rectangle())
                }
            }.font(.system(size: 15, weight: .medium))
        case let .ready(start):
            Button("Start", action: start)
                .buttonStyle(AtlasButton())
                .keyboardShortcut(.defaultAction)
                .accessibilityLabel("Start " + model.departure.mode.rawValue)
        }
    }
}

private struct QuietProgress: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        let fraction = configuration.fractionCompleted ?? 0
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle().fill(AtlasInk.rule).frame(height: 2)
                Rectangle().fill(AtlasInk.cypress).frame(width: geometry.size.width * fraction, height: 2)
                Circle().fill(AtlasInk.vermilion).frame(width: 7, height: 7)
                    .offset(x: (geometry.size.width - 7) * fraction)
            }.frame(maxHeight: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityValue(fraction.formatted(.percent.precision(.fractionLength(0))))
    }
}

/// One reading for the dashboard and floating bar. All positions below are
/// route seconds, so re-timing a scenic drive keeps its existing anchor.
struct JourneyReading {
    let start, end, fraction, remainingMeters: Double
    let lap: Int?
    let next: String?
    let nextFraction: Double
    let secondsToStop: Double?
    let eta: String?

    init(_ session: TripSession, on route: USRoadTrip, at now: Date) {
        let position = session.position(on: route, at: now)
        let local = route.localPosition(position)
        let progress = route.progress(at: position)
        let circuit = route.info.mode == .endurance
        let previous = route.stops.dropLast().last { $0.seconds <= local }
        let a = circuit ? 0 : previous?.seconds ?? 0
        let b = circuit ? route.road.drivingSeconds : progress.next?.seconds ?? route.road.drivingSeconds
        start = a
        end = b
        lap = circuit ? Int(position / b) + 1 : nil
        fraction = b > a ? (local - a) / (b - a) : 1
        remainingMeters = max(0, (circuit ? route.road.meters : progress.next?.meters ?? route.road.meters) - progress.meters)
        next = progress.next?.place.name
        nextFraction = b > a ? ((progress.next?.seconds ?? b) - a) / (b - a) : 1
        let pace = session.pace ?? 1
        if let stop = progress.next, pace > 0 {
            let seconds = (stop.seconds - local) / pace
            secondsToStop = seconds
            eta = session.runningSince == nil ? "\(Int(ceil(seconds / 60))) min"
                : now.addingTimeInterval(seconds).formatted(date: .omitted, time: .shortened)
        } else {
            secondsToStop = nil
            eta = nil
        }
    }
}

private struct RoadProgress: View {
    let route: USRoadTrip
    let reading: JourneyReading
    let compact: Bool

    var body: some View {
        let percent = "\(Int(reading.fraction * 100))%"
        HStack(spacing: 13) {
            Group {
                if reading.next == nil {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 26)).foregroundStyle(AtlasInk.cypress)
                } else {
                    RouteInset(route: route, reading: reading)
                        .id(route.info.id + "/" + String(reading.start))
                }
            }
                .frame(width: compact ? 94 : 118, height: compact ? 62 : 70)
                .background(AtlasInk.wash, in: RoundedRectangle(cornerRadius: 7))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(reading.next ?? route.road.destination.name)
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(AtlasInk.ink)
                    .help(reading.next ?? route.road.destination.name)
                if let eta = reading.eta {
                    Text("ETA " + eta)
                } else {
                    Text("Arrived")
                }
                if let lap = reading.lap {
                    Text("Lap \(lap) · \(percent) complete")
                } else if reading.next != nil {
                    Text(miles(reading.remainingMeters) + " left · " + percent)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.85)
            .font(.system(size: 13)).foregroundStyle(AtlasInk.muted)
        }.accessibilityElement(children: .combine)
    }
}

/// Cache a small north-up outline for the current leg or lap. Sampling the
/// existing track by route seconds also gives the moving marker its index.
private struct RouteInset: View {
    let route: USRoadTrip
    let reading: JourneyReading
    @State private var points: [CGPoint] = []
    @State private var span = CGSize(width: 1, height: 1)

    var body: some View {
        Canvas { [points, span] context, size in
            guard points.count > 1 else { return }
            let count = points.count - 1
            let scale = min((size.width - 19) / span.width, (size.height - 19) / span.height)
            let path = points.map { CGPoint(x: size.width / 2 + $0.x * scale, y: size.height / 2 + $0.y * scale) }
            func marker(_ part: Double) -> CGPoint {
                let index = min(CGFloat(count), max(0, part * Double(count)))
                let i = min(count - 1, Int(index)), t = index - CGFloat(i)
                return CGPoint(x: path[i].x + (path[i+1].x - path[i].x) * t,
                               y: path[i].y + (path[i+1].y - path[i].y) * t)
            }
            let here = marker(reading.fraction)
            var base = Path()
            base.addLines(path)
            context.stroke(base, with: .color(AtlasInk.ocean.opacity(0.65)), lineWidth: 2)
            var done = Path()
            done.addLines(Array(path.prefix(Int(reading.fraction * Double(count)) + 1)))
            done.addLine(to: here)
            context.stroke(done, with: .color(AtlasInk.cypress), lineWidth: 2.6)
            func dot(_ point: CGPoint, _ size: CGFloat, _ color: Color) {
                let rect = CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size)
                let circle = Path(ellipseIn: rect)
                context.fill(circle, with: .color(color))
                context.stroke(circle, with: .color(AtlasInk.paper), lineWidth: 1.5)
            }
            if reading.next != nil { dot(marker(reading.nextFraction), 7, AtlasInk.ink) }
            dot(here, 10, AtlasInk.vermilion)
        }.onAppear {
            guard points.isEmpty else { return }
            let origin = route.parkingSpot(at: reading.start).point
            let longitudeScale = cos(origin.lat * .pi / 180)
            let samples: [CGPoint] = (0...128).map { i in
                let stamp = reading.start + (reading.end - reading.start) * Double(i) / 128
                let point = route.parkingSpot(at: stamp).point
                let dx = (point.lon - origin.lon + 540).truncatingRemainder(dividingBy: 360) - 180
                return CGPoint(x: dx * longitudeScale, y: origin.lat - point.lat)
            }
            let x = (samples.map(\.x).min()! + samples.map(\.x).max()!) / 2
            let y = (samples.map(\.y).min()! + samples.map(\.y).max()!) / 2
            span = CGSize(width: max(0.000001, samples.map(\.x).max()! - samples.map(\.x).min()!),
                          height: max(0.000001, samples.map(\.y).max()! - samples.map(\.y).min()!))
            points = samples.map { CGPoint(x: $0.x - x, y: $0.y - y) }
        }
    }
}
