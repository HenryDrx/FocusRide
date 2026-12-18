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
                    Text(subtitle)
                        .font(.system(size: 15)).foregroundStyle(AtlasInk.muted)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 7)
                    clock.padding(.top, layout.compact ? 24 : 36)
                    ProgressView(value: progress)
                        .progressViewStyle(QuietProgress())
                        .frame(height: 12)
                        .accessibilityLabel(timed ? "Focus progress" : "Route progress")
                        .padding(.top, 13)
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
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(AtlasInk.muted)
                        .accessibilityHidden(true)
                }
            }
                .help("Change total duration").accessibilityHint("Change total duration")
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
