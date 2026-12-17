import SwiftUI
import RideCore

extension USRoadTrip {
    func dailyStop(from origin: Double, id: String) -> Stop? {
        let options = stops.filter { $0.seconds > origin }
        return options.first { $0.place.id == id } ?? options.first { $0.seconds - origin >= 900 } ?? options.first
    }
}

// Only the sampled position changes each second. Slice the route once per leg.
private final class DailyLegCache {
    private var key: (String, Double, Double)?
    private var path: [GeoPoint] = []
    func points(on route: USRoadTrip, from start: Double, to end: Double) -> [GeoPoint] {
        let next = (route.info.id, start, end)
        if let key, key == next { return path }
        key = next
        path = route.trails(from: start, through: end).first ?? []
        return path
    }
}

struct DailyRoad: View {
    @State private var leg = DailyLegCache()
    let route: USRoadTrip
    let daily: DailyDrive?
    let start: Double
    let destination: String
    let follow: Bool
    let explore: (Place) -> Void

    var body: some View {
        let origin = daily?.startPosition ?? start
        let end = daily?.goalPosition ?? route.dailyStop(from: origin, id: destination)?.seconds ?? route.road.drivingSeconds
        let position = daily?.position ?? origin
        let from = route.parkingSpot(at: origin)
        let to = daily?.destination ?? route.parkingSpot(at: end)
        let meters = route.totalMeters(at: end) - route.totalMeters(at: origin)
        let startFraction = route.progress(at: origin).fraction
        let width = route.progress(at: end).fraction - startFraction
        let fraction = width > 0 ? (route.progress(at: position).fraction - startFraction) / width : 0
        let road = Road(origin: from, destination: to, meters: meters, drivingSeconds: end - origin,
                        points: leg.points(on: route, from: origin, to: end), source: .starter)
        RoadMap(origin: from, road: road, progress: fraction, follow: follow,
                fitInsets: .init(top: 90, left: 55, bottom: 230, right: 55),
                guide: route.stops.filter { $0.seconds > origin && $0.seconds < end }.map(\.place),
                selectPlace: explore)
    }
}

struct AmbientTicket: View {
    @ObservedObject var model: RideModel
    let route: USRoadTrip
    @Binding var routeID: String
    @Binding var destinationID: String
    @Binding var explore: Place?
    @State private var choosing = false
    @State private var ending = false

    private var routes: [USRoadTrip] { model.catalog.filter { $0.info.mode != .endurance } }
    private var origin: Double { model.journal.dailyStart(on: route) }
    private var options: [USRoadTrip.Stop] { route.stops.filter { $0.seconds > origin } }
    private var selected: USRoadTrip.Stop? {
        route.dailyStop(from: origin, id: destinationID)
    }
    private var cover: NSImage? {
        guard let name = route.info.resource, let url = JourneyCatalog.asset(name, extension: "jpg") else { return nil }
        return NSImage(contentsOf: url)
    }

    var body: some View {
        if let daily = model.journal.currentDaily {
            dashboard(daily)
        } else if let stop = selected {
            HStack(spacing: 18) {
                if let image = cover {
                    Image(nsImage: image).resizable().scaledToFill().frame(width: 132, height: 132)
                        .clipShape(RoundedRectangle(cornerRadius: 9)).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Kicker("Daily destination")
                    HStack {
                        Picker("Route", selection: Binding(get: { route.info.id }, set: { routeID = $0; destinationID = "" })) {
                            ForEach(routes, id: \.info.id) { Text($0.info.name).tag($0.info.id) }
                        }.labelsHidden()
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        Picker("Daily destination", selection: Binding(get: { stop.place.id }, set: { destinationID = $0 })) {
                            ForEach(options, id: \.place.id) { Text($0.place.name).tag($0.place.id) }
                        }.labelsHidden()
                    }
                    Text("Drive in real time while you use your Mac. Ambient pauses when you’re idle.")
                        .font(.callout).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Text(miles(stop.meters - route.totalMeters(at: origin)) + " · " + duration(stop.seconds - origin))
                            .font(.callout.weight(.medium)).monospacedDigit()
                        Spacer()
                        Button("Set destination") { choosing = true }.buttonStyle(ActionButton())
                    }
                }
            }.sheet(isPresented: $choosing) {
                LiveDriveSetup(model: model, route: route, stop: stop, existing: nil)
            }
        }
    }

    private func duration(_ seconds: Double) -> String {
        let minutes = Int(ceil(seconds / 60))
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes) min"
    }
    private func dashboard(_ daily: DailyDrive) -> some View {
        let traveled = route.totalMeters(at: daily.position) - route.totalMeters(at: daily.startPosition)
        let remaining = route.totalMeters(at: daily.goalPosition) - route.totalMeters(at: daily.position)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Kicker(daily.arrived ? "Arrived · " + route.info.name : "Daily destination · " + route.info.name)
                Spacer()
                HStack(spacing: 5) {
                    Circle().fill(model.ambientStatus == .running ? Color.green : Color.secondary)
                        .frame(width: 7, height: 7)
                    Text(model.ambientStatus.title).font(.caption.weight(.medium))
                }.foregroundStyle(Ink.muted)
                if daily.isLive {
                    AmbientExclusions(model: model).controlSize(.small)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(daily.destination.name).font(serif(30)).lineLimit(1)
                Spacer()
                Text(miles(traveled) + " driven · " + miles(remaining) + " left").monospacedDigit()
            }
            ProgressView(value: daily.fraction).tint(Ink.blue)
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(clockText(Int(daily.workSeconds)) + (daily.isLive ? " active" : " saved"))
                        .font(.system(size: 20, weight: .semibold)).monospacedDigit()
                    Text(detail(daily)).lineLimit(1).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(daily.arrived ? "Explore destination" : "Explore stop") { explore = route.parkingSpot(at: daily.position) }
                if let paused = daily.livePaused {
                    Button(paused ? "Resume" : "Pause") { model.setAmbientPaused(!paused, id: daily.id) }
                } else {
                    Button("Continue live") { choosing = true }.buttonStyle(ActionButton())
                }
                Button(daily.arrived ? "Finish day" : "Park") { ending = true }
            }
        }.confirmationDialog("Save this drive and stop counting time?", isPresented: $ending) {
            Button("Save & park") { model.finishDaily() }
            Button("Keep driving", role: .cancel) {}
        } message: { Text("Your logbook will keep your time and distance.") }
        .sheet(isPresented: $choosing) {
            LiveDriveSetup(model: model, route: route, stop: nil, existing: daily)
        }
    }

    private func detail(_ daily: DailyDrive) -> String {
        switch model.ambientStatus {
        case .awaitingConsent: return "Keep your progress and switch to live timing."
        case .paused: return "Resume when you’re ready."
        case .idle, .away: return "Resumes when you use your Mac."
        case .excludedApp: return "Resumes when you switch apps."
        case .manualRide: return "Resumes when you park your ride."
        case .off, .running:
            return daily.arrived ? "Arrived · still recording time" : duration(daily.goalPosition - daily.position) + " of activity to go"
        }
    }
}

private struct LiveDriveSetup: View {
    @ObservedObject var model: RideModel
    let route: USRoadTrip
    let stop: USRoadTrip.Stop?
    let existing: DailyDrive?
    @Environment(\.dismiss) private var dismiss
    @State private var available: [String] = []
    @State private var selected: Set<String> = []
    @State private var earlier = false
    @State private var loading = false
    @State private var importing = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Kicker("Ambient · " + route.info.name)
            Text("Toward " + (existing?.destination.name ?? stop?.place.name ?? "")).font(serif(27))
            if let existing {
                Text("Keep your " + clockText(Int(existing.workSeconds)) + " and continue from here. Later Dayflow updates won’t change this drive.")
                    .fontWeight(.medium)
            }
            Text("While FocusRide is open, every active second on your Mac counts. Timing pauses after five minutes without input, during manual rides and in apps you exclude.")
                .foregroundStyle(.secondary)
            AmbientExclusions(model: model)
            Text("Idle time and app exclusions are checked locally. No keystrokes or window contents are saved.")
                .font(.caption).foregroundStyle(.secondary)
            if existing == nil {
                Divider()
                Toggle("Import earlier work from Dayflow once", isOn: $earlier)
                if earlier {
                    Text("Only activity already classified in these categories will be added at the start. Delayed entries won’t move the car later.")
                        .font(.callout).foregroundStyle(.secondary)
                    if loading { ProgressView().controlSize(.small) }
                    else if !available.isEmpty {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 8) {
                                ForEach(available, id: \.self) { name in
                                    Toggle(name, isOn: Binding(get: { selected.contains(name) }, set: { flag in
                                        if flag { selected.insert(name) } else { selected.remove(name) }
                                    }))
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.frame(height: 108)
                    }
                }
            }
            if let message = errorText ?? model.storageMessage {
                Text(message).font(.callout).foregroundStyle(.red)
            }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(importing ? "Importing…" : existing == nil ? "Start live drive" : "Continue live") {
                    if let existing {
                        model.setAmbientPaused(false, id: existing.id)
                        if model.journal.currentDaily?.isLive == true { dismiss() }
                    } else if earlier {
                        importing = true
                    } else if let stop {
                        model.beginDaily(route: route, stop: stop)
                        if model.journal.currentDaily != nil { dismiss() }
                    }
                }.buttonStyle(ActionButton()).disabled(earlier && (selected.isEmpty || loading))
            }
        }.fixedSize(horizontal: false, vertical: true)
            .padding(22).frame(width: 455).disabled(importing).interactiveDismissDisabled(importing)
            .task(id: earlier) {
                errorText = nil
                guard earlier else { return }
                loading = true
                let list = (try? await DayflowReader.categories()) ?? []
                guard !Task.isCancelled else { return }
                available = list
                selected = (model.journal.dailyDrives.last?.categories ?? []).intersection(list)
                loading = false
                if list.isEmpty { errorText = "Dayflow categories unavailable. Turn off import to start live." }
            }
            .task(id: importing) {
                guard importing, let stop else { return }
                defer { importing = false }
                do {
                    let day = WorkDay(containing: Date())
                    let blocks = try await DayflowReader.timeline(day: day.key)
                    guard !Task.isCancelled else { return }
                    guard day == WorkDay(containing: Date()) else {
                        errorText = "A new day has started. Try again."
                        return
                    }
                    model.beginDaily(route: route, stop: stop, categories: selected, blocks: blocks)
                    if model.journal.currentDaily != nil { dismiss() }
                } catch {
                    errorText = "Couldn’t import earlier work. Try again or turn off import to start live."
                }
            }
    }
}
