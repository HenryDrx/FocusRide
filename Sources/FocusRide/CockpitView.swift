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
        DriveInstrument(model: model, roadName: route.info.name, time: time, subtitle: subtitle,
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
    let time: String
    let subtitle: String
    let timed: Bool
    let progress: Double
    let state: Phase
    let showMap: () -> Void
    @State private var editing = false
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let scale = min(1.34, width / 1024, height / 700)
            ZStack(alignment: .top) {
                AtlasInk.petrol
                QuietCoast().frame(height: height * 0.28)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .accessibilityHidden(true).allowsHitTesting(false)
                header.padding(.horizontal, max(30, width * 0.045)).padding(.top, max(36, height * 0.06))
                VStack(spacing: 0) {
                    Text(subtitle).font(.system(size: max(16, 18 * scale), weight: .medium))
                        .foregroundStyle(AtlasInk.mist).lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: width * 0.74)
                    clock(scale).padding(.top, 9 * scale)
                    ProgressView(value: progress)
                        .progressViewStyle(QuietProgress())
                        .frame(width: 342 * scale, height: 12)
                        .accessibilityLabel(timed ? "Focus progress" : "Route progress")
                        .padding(.top, 15 * scale)
                    controls.padding(.top, 42 * scale)
                }
                .position(x: width / 2, y: height * 0.455)
                if let error = model.storageMessage {
                    HStack {
                        Text(error)
                        Button("Reload") { model.loadJournal() }.buttonStyle(.bordered)
                    }.padding(.horizontal, 32)
                        .position(x: width / 2, y: height * 0.72)
                }
            }
            .foregroundStyle(AtlasInk.paper)
            .buttonStyle(.plain)
            .environment(\.colorScheme, .dark)
        }
    }

    private var header: some View {
        HStack(spacing: 30) {
            if case .running = state {
                DriveWordmark()
            } else {
                Button { model.departure.back() } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(.system(size: 15, weight: .medium)).frame(height: 38)
                }.keyboardShortcut(.cancelAction).help("Back to mode")
            }
            Spacer(minLength: 0)
            if case .running = state {
                Button(action: showMap) {
                    Label(roadName, systemImage: "map")
                        .font(.system(size: 15, weight: .medium)).lineLimit(1)
                        .frame(height: 38).contentShape(Rectangle())
                }
                .foregroundStyle(AtlasInk.mist)
                .help("Show route map").accessibilityHint("Show route map")
            } else {
                Text(roadName).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(AtlasInk.mist).lineLimit(1)
            }
        }
    }

    @ViewBuilder private func clock(_ scale: CGFloat) -> some View {
        let display = Text(time)
            .font(.system(size: 112 * scale, weight: .regular)).monospacedDigit().tracking(-3 * scale)
            .lineLimit(1).minimumScaleFactor(0.56)
            .padding(.horizontal, 40)
        if let session = model.session {
            Button { editing = true } label: { display }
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
                        .frame(width: 113, height: 42)
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(AtlasInk.mist.opacity(0.64)))
                        .contentShape(Rectangle())
                }
                .help(paused ? "Resume" : "Pause").keyboardShortcut(.space, modifiers: [])
                Button(action: finish) {
                    Text(finishLabel).frame(width: 88, height: 42).contentShape(Rectangle())
                }
            }.font(.system(size: 15, weight: .medium))
        case let .ready(start):
            Button("Start", action: start)
                .buttonStyle(AtlasButton(inverse: true)).frame(width: 190)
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
                Rectangle().fill(AtlasInk.mist.opacity(0.36)).frame(height: 2)
                Rectangle().fill(AtlasInk.paper).frame(width: geometry.size.width * fraction, height: 2)
                Circle().fill(AtlasInk.paper).frame(width: 7, height: 7)
                    .offset(x: (geometry.size.width - 7) * fraction)
            }.frame(maxHeight: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityValue(fraction.formatted(.percent.precision(.fractionLength(0))))
    }
}

/// Three immobile layers keep the headlands below the timer's reading area.
private struct QuietCoast: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            func land(_ outline: [(Double, Double)], ink: Color) {
                var path = Path()
                for (i, point) in outline.enumerated() {
                    let p = CGPoint(x: point.0 * w, y: point.1 * h)
                    if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                path.closeSubpath()
                context.fill(path, with: .color(ink))
            }
            land([(0,0.56),(1,0.56),(1,1),(0,1)], ink: Color(red: 0.087, green: 0.226, blue: 0.268))
            land([(0.32,0.56),(0.37,0.54),(0.43,0.47),(0.48,0.45),(0.50,0.4),(0.54,0.38),
                  (0.58,0.31),(0.64,0.26),(0.66,0.27),(0.69,0.23),(0.74,0.22),(0.78,0.16),
                  (0.83,0.14),(0.89,0.05),(0.94,0.08),(1,0),(1,0.65),(0.56,0.56)],
                 ink: Color(red: 0.112, green: 0.253, blue: 0.28))
            land([(0.48,0.7),(0.55,0.68),(0.56,0.62),(0.6,0.58),(0.63,0.49),(0.69,0.43),
                  (0.72,0.41),(0.74,0.36),(0.81,0.32),(0.86,0.25),(0.94,0.19),(1,0.1),
                  (1,0.83),(0.78,0.8),(0.7,0.74)], ink: Color(red: 0.071, green: 0.191, blue: 0.207))
            land([(0.64,1),(0.71,0.94),(0.74,0.83),(0.76,0.8),(0.79,0.7),(0.85,0.61),(0.88,0.53),
                  (0.91,0.51),(0.94,0.42),(1,0.34),(1,1)], ink: Color(red: 0.046, green: 0.15, blue: 0.166))
        }
    }
}
