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
    private let charcoal = Color(red: 0.098, green: 0.106, blue: 0.11)
    private let silver = Color(red: 0.72, green: 0.74, blue: 0.76)

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let scale = min(1.55, size.width / 960, size.height / 640)
            let middle = size.width / 2
            ZStack {
                charcoal
                header
                    .padding(.horizontal, 38 * scale)
                    .position(x: middle, y: max(42, 41 * scale))
                clock(scale)
                    .position(x: middle, y: size.height * 0.315 - 9 * scale)
                Text(subtitle)
                    .font(.system(size: 26 * scale, weight: .medium)).tracking(scale)
                    .foregroundStyle(silver).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: size.width * 0.86)
                    .position(x: middle, y: size.height * 0.457)
                if let error = model.storageMessage {
                    HStack {
                        Text(error)
                        Button("Reload") { model.loadJournal() }.buttonStyle(.bordered)
                    }.padding(.horizontal, 32)
                        .position(x: middle, y: size.height * 0.55)
                }
                ProgressView(value: progress)
                    .progressViewStyle(DriveProgressStyle(timed: timed, scale: scale))
                    .frame(height: 100 * scale)
                    .padding(.horizontal, size.width * 0.046)
                    .position(x: middle, y: size.height * 0.697)
                    .accessibilityLabel(timed ? "Focus progress" : "Route progress")
                controls(scale)
                    .position(x: middle, y: size.height * 0.86)
            }
            .foregroundStyle(DriveInk.light)
            .buttonStyle(.plain)
            .environment(\.colorScheme, .dark)
        }
    }

    private var header: some View {
        HStack(spacing: 30) {
            if case .running = state {
                DriveWordmark()
            } else {
                Button {
                    model.departure.back()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(.system(size: 17, weight: .medium)).frame(height: 40)
                }.keyboardShortcut(.cancelAction).help("Back to mode")
            }
            Spacer(minLength: 0)
            let road = HStack(spacing: 14) {
                Image(systemName: "road.lanes").font(.system(size: 21))
                    .foregroundStyle(DriveInk.light)
                Text(roadName).font(.system(size: 18, weight: .medium)).lineLimit(1)
                    .foregroundStyle(silver)
            }.frame(height: 40).contentShape(Rectangle())
            if case .running = state {
                Button(action: showMap) { road }
                    .help("Show route map").accessibilityHint("Show route map")
            } else {
                road
            }
        }
    }

    private func readout(_ scale: CGFloat) -> Text {
        // DIN's punctuation sits at the lowercase baseline. Use a centered
        // separator so the clock is still a single accessible string.
        var digits = AttributedString(time)
        for index in digits.characters.indices where digits.characters[index] == ":" {
            digits[index...index].font = .system(size: 153 * scale)
            digits[index...index].baselineOffset = 19 * scale
        }
        return Text(digits).font(.custom("DINAlternate-Bold", fixedSize: 159 * scale))
            .monospacedDigit().tracking(7 * scale)
    }

    @ViewBuilder private func clock(_ scale: CGFloat) -> some View {
        let display = readout(scale)
            .lineLimit(1).minimumScaleFactor(0.45)
            .padding(.horizontal, 40)
        if let session = model.session {
            Button { editing = true } label: { display }
                .help("Change total duration").accessibilityHint("Change total duration")
                .popover(isPresented: $editing) {
                    TimerEditor(target: session.target, running: true) { minutes in
                        model.setTripTarget(minutes.map { Double($0 * 60) })
                        editing = false
                    }.environment(\.colorScheme, .light).foregroundStyle(Ink.text)
                }
        } else {
            display
        }
    }

    @ViewBuilder private func controls(_ scale: CGFloat) -> some View {
        switch state {
        case let .running(paused, pause, finishLabel, finish):
            HStack(spacing: 36 * scale) {
                Button(action: pause) {
                    Image(systemName: paused ? "play.fill" : "pause.fill")
                        .font(.system(size: 22 * scale, weight: .medium))
                        .foregroundStyle(charcoal)
                        .frame(width: 57 * scale, height: 57 * scale)
                        .background(DriveInk.light, in: Circle()).contentShape(Circle())
                }
                .accessibilityLabel(paused ? "Resume" : "Pause")
                .help(paused ? "Resume" : "Pause").keyboardShortcut(.space, modifiers: [])
                Button(action: finish) {
                    Text(finishLabel).font(.system(size: 23 * scale, weight: .medium)).tracking(0.4 * scale)
                        .frame(height: 52 * scale).contentShape(Rectangle())
                }
            }
        case let .ready(start):
            Button(action: start) {
                Label("Start", systemImage: "power")
            }.buttonStyle(FocusButton()).keyboardShortcut(.defaultAction)
                .accessibilityLabel("Start " + model.departure.mode.rawValue)
        }
    }
}

private struct DriveProgressStyle: ProgressViewStyle {
    let timed: Bool
    let scale: CGFloat
    private static let coupe = JourneyCatalog.asset("Coupe", extension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { geo in
            let fraction = configuration.fractionCompleted ?? 0
            let width = geo.size.width - (timed ? 23 * scale : 0)
            let baseline = geo.size.height / 2
            let carWidth = 117 * scale
            let carHeight = carWidth * 713 / 2206
            ZStack(alignment: .topLeading) {
                Path { line in
                    line.move(to: CGPoint(x: 0, y: baseline))
                    line.addLine(to: CGPoint(x: width, y: baseline))
                    for tick in 0...20 {
                        let x = width * CGFloat(tick) / 20
                        line.move(to: CGPoint(x: x, y: baseline))
                        line.addLine(to: CGPoint(x: x, y: baseline + 10 * scale))
                    }
                }
                .stroke(LinearGradient(stops: [.init(color: DriveInk.light, location: fraction),
                                               .init(color: Color(red: 0.47, green: 0.49, blue: 0.51), location: fraction)],
                                       startPoint: .leading, endPoint: .trailing), lineWidth: 1.8 * scale)
                .frame(width: width)
                if timed {
                    Image(systemName: "flag.checkered")
                        .resizable().frame(width: 24 * scale, height: 32 * scale)
                        .position(x: width + 11 * scale, y: baseline - 16 * scale)
                }
                if let car = Self.coupe {
                    Image(nsImage: car).resizable().interpolation(.high)
                        .frame(width: carWidth, height: carHeight)
                        .position(x: carWidth / 2 + (width - carWidth) * fraction,
                                  y: baseline - carHeight / 2 + scale)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityValue(fraction.formatted(.percent.precision(.fractionLength(0))))
        }
    }
}
