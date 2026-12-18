import SwiftUI
import MapKit
import RideCore

struct Dashboard: View {
    @ObservedObject var model: RideModel
    var returnToTrip: (() -> Void)?
    @State private var searchOpen = false
    @State private var endpoint = SearchEndpoint.to
    @State private var query = ""
    @AppStorage("FocusRideSatellite") private var satellite = false
    @State private var follow = false
    @State private var showMap = false
    @State private var exploring = false
    @State private var endPrompt = false
    private var arrived: Arrival? { model.journal.showingArrival ? model.journal.visits.last : nil }
    private var active: Drive? { model.journal.active }
    private var mapOrigin: Place { active?.road.origin ?? arrived?.destination ?? model.origin }
    private var road: Road? { active?.road ?? (arrived == nil ? model.road : nil) }

    private var browsingGuide: CityGuide? {
        guard searchOpen, endpoint == .to, active == nil, arrived == nil else { return nil }
        return CityGuide.named(query)
    }
    private var mapPicks: [Place] {
        guard active == nil, arrived == nil else { return [] }
        if let guide = browsingGuide { return guide.landmarks }
        let picks = CityGuide.near(mapOrigin.point)?.landmarks ?? model.suggestions.map(\.destination)
        return Array(picks.filter { $0.id != road?.destination.id && $0.id != mapOrigin.id }.prefix(3))
    }

    var body: some View {
        Group {
            if let drive = active, !showMap {
                DriveInstrument(model: model, roadName: "Free drive", time: clockText(drive.countdownReading(at: model.now)),
                                subtitle: drive.runningSince == nil ? "Paused" : "To " + drive.road.destination.name,
                                timed: true, progress: drive.fraction(at: model.now),
                                state: .running(paused: drive.runningSince == nil, pause: model.pauseResume,
                                                finishLabel: "End early", finish: { endPrompt = true }),
                                showMap: { showMap = true })
            } else {
                GeometryReader { geo in
                    mapScreen(DriveLayout(size: geo.size))
                }
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.light).tint(Ink.blue)
        .onChange(of: active?.id) { _, _ in
            showMap = false
            follow = false
            endPrompt = false
            closeSearch()
        }
        .sheet(isPresented: $model.logbook) {
            VStack(alignment: .trailing) {
                Button("Done") { model.logbook = false }.keyboardShortcut(.cancelAction).padding([.top,.trailing], 16)
                Logbook(model: model)
            }.frame(width: 650, height: 460).background(Ink.paper)
        }
        .sheet(isPresented: $exploring) { if let arrived { ExploreStop(place: arrived.destination) } }
        .alert("End this drive early?", isPresented: $endPrompt) {
            Button("Keep drive", role: .cancel) {}
            Button("End early", role: .destructive) { model.endEarly() }
        } message: { Text("The unfinished drive will be discarded. Your last arrival stays in your logbook.") }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.tick() }
    }

    private func mapScreen(_ layout: DriveLayout) -> some View {
        ZStack(alignment: .leading) {
            RoadMap(origin: browsingGuide?.departure ?? mapOrigin, road: browsingGuide == nil ? road : nil,
                    progress: active?.fraction(at: model.now), follow: active != nil && follow,
                    satellite: satellite, fitInsets: layout.mapInsets, guide: mapPicks,
                    selectPlace: { model.selectStop($0); closeSearch() }, darkMap: true)
                .driveMapStyle(layout)
                .simultaneousGesture(TapGesture().onEnded { if searchOpen { closeSearch() } })

            if searchOpen {
                DestinationSearch(model: model, expanded: $searchOpen, endpoint: $endpoint, query: $query,
                                  width: min(410, layout.size.width - 70))
                    .padding(.leading, layout.inset)
            } else {
                Group {
                    if let drive = active { driving(drive) }
                    else if let visit = arrived { arrival(visit) }
                    else { planner }
                }
                .frame(width: layout.column, alignment: .leading)
                .padding(.leading, layout.inset)
            }

            VStack(spacing: 0) {
                toolbar.padding(.leading, layout.inset).padding(.trailing, 30).padding(.top, 41)
                Spacer()
                if let message = model.storageMessage {
                    HStack {
                        Text(message)
                        Button("Reload logbook") { model.loadJournal() }
                    }.padding(12).driveGlass(radius: 14)
                }
                if active != nil && !searchOpen {
                    HStack {
                        Button { openSearch(.to) } label: {
                            Label(model.journal.nextStop.map { "Next · " + $0.name } ?? "Add next stop",
                                  systemImage: "plus.circle").lineLimit(1)
                        }.buttonStyle(.plain).padding(.horizontal, 16).frame(height: 38).driveGlass()
                        Spacer()
                        iconButton(follow ? "map" : "location.fill", follow ? "Show whole route" : "Follow car") {
                            follow.toggle()
                        }.driveGlass()
                    }.padding(.leading, layout.inset).padding(.trailing, 32).padding(.bottom, 24)
                }
                if road?.source == .starter {
                    Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                        .font(.caption2).foregroundStyle(DriveInk.light)
                        .padding(.horizontal, 6).padding(.vertical, 3).driveGlass()
                }
            }.padding(.bottom, 8)
        }
        .foregroundStyle(DriveInk.light).environment(\.colorScheme, .dark).tint(DriveInk.sun)
    }

    private var toolbar: some View {
        HStack {
            if searchOpen {
                Button("Back", systemImage: "chevron.left", action: closeSearch)
                    .buttonStyle(.plain).padding(.horizontal, 14).frame(height: 38).driveGlass()
            } else if active != nil || returnToTrip != nil {
                Button(active == nil ? "Back to focus" : "Back to timer", systemImage: "chevron.left") {
                    if active != nil { showMap = false }
                    else {
                        if arrived != nil { model.nextDrive() }
                        returnToTrip?()
                    }
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                    .padding(.horizontal, 14).frame(height: 38).driveGlass()
            } else { DriveWordmark() }
            Spacer()
            HStack(spacing: 3) {
                iconButton("magnifyingglass", "Find a destination") { openSearch(.to) }
                    .keyboardShortcut("f", modifiers: .command)
                iconButton(satellite ? "map" : "globe.americas", "Switch map style") { satellite.toggle() }
                iconButton("book.closed", "Open logbook") { closeSearch(); model.logbook = true }
            }.font(.system(size: 16, weight: .medium)).padding(.horizontal, 6).padding(.vertical, 2).driveGlass()
        }
    }

    private var planner: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Free drive").font(.system(size: 40, weight: .semibold)).tracking(-1)
            VStack(spacing: 0) {
                placeButton(.from, name: model.origin.name)
                Divider().padding(.leading, 35)
                placeButton(.to, name: model.destination?.name ?? "Choose destination")
            }
            if let road {
                HStack(spacing: 12) {
                    Text(driveTime(road)).monospacedDigit()
                    Text(miles(road.meters)).foregroundStyle(DriveInk.secondary)
                    Spacer()
                    Menu {
                        Picker("Timing", selection: $model.timing) {
                            Text("Fixed time").tag(TimingMode.fixed)
                            Text("Live conditions").tag(TimingMode.live)
                        }
                    } label: { Text(model.timing == .fixed ? "Fixed" : "Live") }
                        .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Drive timing")
                }.font(.system(size: 15, weight: .medium))
                if model.timing == .live {
                    Text("Traffic can shift arrival by up to 10% (3 min max).")
                        .font(.callout).foregroundStyle(DriveInk.secondary)
                }
            } else if model.routing {
                ProgressView("Finding route…").controlSize(.small)
            } else if let message = model.routeMessage {
                Button { if let place = model.destination { model.chooseDestination(place) } } label: {
                    Label(message + " Retry", systemImage: "arrow.clockwise")
                }.buttonStyle(.plain).font(.callout).multilineTextAlignment(.leading)
            }
            Button {
                if road == nil { openSearch(.to) } else { model.start() }
            } label: {
                Label(road == nil ? "Find destination" : "Start drive", systemImage: road == nil ? "magnifyingglass" : "power")
            }.buttonStyle(FocusButton()).keyboardShortcut(.defaultAction)
                .disabled(model.routing || model.storageMessage != nil)
        }
    }

    private func placeButton(_ target: SearchEndpoint, name: String) -> some View {
        Button { openSearch(target) } label: {
            HStack(spacing: 12) {
                Image(systemName: target == .from ? "circle" : "mappin")
                    .font(.system(size: 18, weight: .medium)).frame(width: 22).foregroundStyle(DriveInk.sun)
                VStack(alignment: .leading, spacing: 4) {
                    Text(target == .from ? "From" : "To").font(.callout).foregroundStyle(DriveInk.secondary)
                    Text(name).font(.system(size: 18, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold))
            }.frame(height: 68).contentShape(Rectangle())
        }.buttonStyle(.plain).help(target == .from ? "Change departure" : "Change destination")
    }

    private func driving(_ drive: Drive) -> some View {
        let paused = drive.runningSince == nil
        return VStack(alignment: .leading, spacing: 18) {
            Text(drive.road.destination.name).font(.system(size: 23, weight: .semibold)).lineLimit(2)
            Text(clockText(drive.countdownReading(at: model.now))).monospacedDigit()
                .font(.system(size: 72, weight: .light)).tracking(-2).lineLimit(1).minimumScaleFactor(0.6)
            HStack {
                Text(miles(drive.road.meters * (1 - drive.fraction(at: model.now))) + " left")
                Spacer()
                Text(drive.deadline.map { "Arrive " + $0.formatted(date: .omitted, time: .shortened) } ?? "Paused")
            }.foregroundStyle(DriveInk.secondary)
            ProgressView(value: drive.fraction(at: model.now)).tint(DriveInk.sun)
            HStack {
                Button(paused ? "Resume" : "Pause") { model.pauseResume() }
                    .buttonStyle(FocusButton()).keyboardShortcut(.space, modifiers: [])
                Button("End early") { endPrompt = true }.buttonStyle(FocusButton(secondary: true))
            }
            if drive.mode == .live {
                Text(model.trafficStatus.isEmpty ? "Checking traffic" : model.trafficStatus).font(.callout)
                if !model.conditions.isEmpty {
                    Link(model.conditions + " · Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                        .font(.callout)
                }
            }
        }
    }

    private func arrival(_ visit: Arrival) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            Label("Drive complete", systemImage: "flag.checkered")
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(DriveInk.sun)
            Text(visit.destination.name).font(.system(size: 34, weight: .semibold)).lineLimit(3)
            Text(clockText(Int(ceil(visit.focusSeconds))) + " focused  ·  " + miles(visit.meters))
                .font(.system(size: 17)).foregroundStyle(DriveInk.secondary)
            Button("Next drive") { model.nextDrive() }.buttonStyle(FocusButton()).keyboardShortcut(.defaultAction)
            Button("Explore", systemImage: "binoculars") { exploring = true }.buttonStyle(.plain)
        }
    }

    private func iconButton(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 35, height: 38).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
    private func openSearch(_ target: SearchEndpoint) { endpoint = target; query = ""; searchOpen = true }
    private func closeSearch() { searchOpen = false; endpoint = .to; query = "" }
}
