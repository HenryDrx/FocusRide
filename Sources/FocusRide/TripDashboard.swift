import SwiftUI
import RideCore

func tripClock(_ session: TripSession, at date: Date) -> String {
    let elapsed = session.elapsed(at: date)
    guard let target = session.target else { return clockText(Int(elapsed)) }
    return elapsed < target ? clockText(Int(ceil(target - elapsed))) : "+" + clockText(Int(elapsed - target))
}

struct FocusRideHome: View {
    @ObservedObject var model: RideModel
    @State private var freeDrive = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        dashboard.background(DashboardWindow(timer: model.floatingTimer)).onAppear {
            let open = openWindow
            model.openDashboard = { open(id: "dashboard"); NSApp.activate(ignoringOtherApps: true) }
        }
    }

    @ViewBuilder private var dashboard: some View {
        if let route = model.tripRoute, model.journal.active == nil, !model.journal.showingArrival,
           !freeDrive || model.journal.expedition?.session != nil {
            TripDashboard(model: model, manualRoute: route, freeDrive: { freeDrive = true })
        } else {
            Dashboard(model: model, returnToTrip: model.tripRoute == nil ? nil : { freeDrive = false })
        }
    }
}

private struct TripDashboard: View {
    @ObservedObject var model: RideModel
    let manualRoute: USRoadTrip
    let freeDrive: () -> Void
    @State private var selected: USRoadTrip?
    @State private var saved: SavedJourney?
    @State private var dailyRouteID = ""
    @State private var dailyDestinationID = ""
    @State private var follow = false
    @State private var editing = false
    @State private var ambience = false
    @State private var browse = false
    @State private var reminders = false
    @State private var book = false
    @State private var explore: Place?

    private var session: TripSession? { model.session }
    private var ambient: Bool { model.showingAmbient && session == nil }
    private var review: TripEntry? {
        model.journal.expedition?.reviewing == true ? model.journal.expedition?.entries.last : nil
    }
    private var route: USRoadTrip {
        if ambient {
            let id = model.journal.currentDaily?.routeID ?? dailyRouteID
            return model.journey(id) ?? model.catalog.first(where: { $0.info.mode == .expedition }) ?? manualRoute
        }
        if session != nil || review != nil { return manualRoute }
        return selected ?? manualRoute
    }
    private var inCar: Bool {
        !ambient && session == nil && review == nil && model.departure.step == .cockpit
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var pace: Double {
        guard route.info.mode == .endurance else { return 1 }
        let speed = UserDefaults.standard.double(forKey: "endurancePace")
        return speed > 0 && speed.isFinite ? speed : 1
    }

    @ViewBuilder private var map: some View {
        if ambient {
            DailyRoad(route: route, daily: model.journal.currentDaily, start: model.journal.dailyStart(on: route),
                      destination: dailyDestinationID, follow: follow, explore: { explore = $0 })
        } else {
            let start = session?.startPosition ?? review?.startPosition ?? model.journal.departure(on: route)
            let current = session?.position(on: route, at: model.now) ?? review?.endPosition ?? start
            let duration = session.map(\.target) ?? review.map(\.target) ?? model.departure.target
            FocusRoad(route: route, start: start, position: current, target: duration, pace: session?.pace ?? pace,
                      follow: follow, explore: { explore = $0 })
        }
    }

    private var dashboard: some View {
        ZStack {
            VStack(spacing: 12) {
                toolbar
                Spacer()
                if let message = model.storageMessage {
                    HStack {
                        Text(message)
                        Button("Reload") { model.loadJournal() }
                    }.padding(12).glassPanel(14)
                }
                if ambient {
                    AmbientTicket(model: model, route: route, routeID: $dailyRouteID,
                                  destinationID: $dailyDestinationID, explore: $explore)
                        .padding(17).frame(width: 640).atlasCard()
                        .shadow(color: .black.opacity(0.13), radius: 10, y: 3)
                } else {
                    FocusTimer(model: model, route: route, review: review, editing: $editing,
                               chooseApps: { reminders = true })
                }
            }.padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 42)
            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                        .font(.caption2).foregroundStyle(Ink.muted).padding(.horizontal, 5).padding(.vertical, 2)
                        .background(.regularMaterial, in: Capsule())
                    Spacer()
                    if !ambient {
                        tool(follow ? "map" : "location", follow ? "Show drive" : "Follow car") { follow.toggle() }
                            .background(.white.opacity(0.94), in: Circle())
                            .shadow(color: Ink.forest.opacity(0.16), radius: 6, y: 2)
                            .padding(.bottom, 18).padding(.trailing, 12)
                    }
                }
            }.padding(.horizontal, 8).padding(.bottom, 23)
        }
    }

    var body: some View {
        ZStack {
            map.ignoresSafeArea()
                .allowsHitTesting(!inCar).accessibilityHidden(inCar)
            if inCar {
                CockpitView(draft: model.departure, road: route.info.name, error: model.storageMessage,
                            back: { model.departure.back() }, start: start)
                    .ignoresSafeArea()
                    .transition(.opacity)
            } else {
                dashboard.transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.38), value: inCar)
        .preferredColorScheme(.light).tint(Ink.blue)
        .sheet(item: $explore) { ExploreStop(place: $0) }
        .sheet(isPresented: $book) { TripBook(model: model) }
        .sheet(isPresented: $reminders) {
            ActivityAppPicker(selected: $model.reminderApps, ambient: false)
        }
        .sheet(isPresented: $browse) {
            RouteBrowser(model: model, current: route) { road, custom in
                selected = road
                saved = custom
                follow = false
                browse = false
            }
        }
        .onChange(of: model.showingAmbient) { _, _ in follow = false }
        .onChange(of: model.departure.minutes) { _, _ in follow = false }
        .onChange(of: session?.id) { _, id in
            editing = false
            if id == nil { follow = false }
        }
        .onChange(of: model.journal.currentDaily?.id) { old, new in
            if old != nil && new == nil { model.showingAmbient = false }
        }
    }

    private var toolbar: some View {
        HStack {
            if ambient {
                Button("Back to timer", systemImage: "chevron.left") {
                    model.showingAmbient = false
                }.buttonStyle(.plain).padding(.horizontal, 14).frame(height: 38).glassPanel(19)
            }
            Spacer()
            HStack(spacing: 0) {
                tool("waveform", "Drive sounds and appearance") { ambience.toggle() }
                    .popover(isPresented: $ambience) { AtmosphereSettings(settings: model.atmosphere) }
                tool("book.closed", "Logbook") { book = true }
                if !ambient {
                    Menu {
                        if let review {
                            Button("Explore parking spot") { explore = route.parkingSpot(at: review.endPosition) }
                            ForEach(route.passed(from: review.startPosition, through: review.endPosition)) { stop in
                                Button(stop.name) { explore = stop }
                            }
                        } else if session == nil {
                            if model.departure.step == .duration {
                                Button("Change duration…") { editing = true }
                            } else {
                                Button("Change duration…") { model.departure.back() }
                            }
                            Button("Hyperfocus apps…") { reminders = true }
                            Divider()
                            Button("Change road…") { browse = true }
                            Button("Free drive…", action: freeDrive)
                            Button(model.journal.currentDaily == nil ? "Set up Ambient…" : "View Ambient drive") {
                                model.showingAmbient = true
                            }
                        } else {
                            Button("Change duration…") { editing = true }
                        }
                        Divider()
                        Toggle("Menu bar only", isOn: $model.menuOnly)
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold))
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden)
                        .frame(width: 38, height: 38).tint(Ink.text)
                        .help("More options").accessibilityLabel("More options")
                }
            }
            .padding(.horizontal, 4).padding(.vertical, 2)
            .background {
                Capsule().fill(.white.opacity(0.95))
                    .shadow(color: Ink.forest.opacity(0.14), radius: 8, y: 2)
            }
        }.padding(.leading, 64).foregroundStyle(Ink.text)
    }

    private func tool(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .medium))
                .foregroundStyle(Ink.text).frame(width: 38, height: 38).contentShape(Rectangle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }

    private func start() {
        model.ignite(on: route, pace: pace, saved: saved)
        if session != nil {
            selected = nil
            saved = nil
        }
    }
}

private struct TripBook: View {
    @ObservedObject var model: RideModel
    @State private var history: TravelHistory?
    private enum Page: String, CaseIterable { case sessions = "Sessions", map = "Journey map", album = "Postcards" }
    @State private var page = Page.sessions
    @Environment(\.dismiss) private var dismiss
    @State private var place: Place?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading) {
                    Kicker("FocusRide")
                    Text("Road trip logbook").font(serif(32))
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let history {
                HStack {
                    let delta = liveChange(since: history)
                    Text(clockText(Int(history.seconds + delta.seconds)) + " recorded")
                    Text(miles(history.meters + delta.meters))
                    Text("\(history.visited.count) places · \(history.laps) laps")
                    Spacer()
                }.font(.caption).monospacedDigit()
            }
            Picker("Logbook view", selection: $page) {
                ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            if page == .map, let history { TravelMap(lines: history.lines).id(history.meters) }
            else if page == .album, let history { PostcardAlbum(cards: history.postcards, selected: $place) }
            else if history?.entries.isEmpty == true {
                Text("Your first entry appears when you park.").foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(history?.entries ?? []) { entry in
                            historyCard(entry)
                        }
                    }
                }
            }
        }.padding(22).frame(width: 590, height: 460).background(Ink.paper)
            .onAppear { history = TravelHistory(model) }
            // Snapshot trails and postcards when opening a page. Rebuilding the
            // entire atlas for every live second would also reset the map zoom.
            .onChange(of: page) { _,_ in history = TravelHistory(model) }
            .onChange(of: model.journal.currentDaily?.id) { _,_ in history = TravelHistory(model) }
            .onChange(of: model.journal.expedition?.entries.count) { _,_ in history = TravelHistory(model) }
            .onChange(of: model.journal.visits.count) { _,_ in history = TravelHistory(model) }
            .sheet(item: $place) { ExploreStop(place: $0) }
    }

    private func liveChange(since history: TravelHistory) -> (seconds: Double, meters: Double) {
        guard case .daily(let saved) = history.entries.first, let live = model.journal.currentDaily,
              live.id == saved.id, let route = model.journey(live.routeID) else { return (0, 0) }
        return (live.workSeconds - saved.workSeconds,
                route.totalMeters(at: live.position) - route.totalMeters(at: saved.position))
    }

    @ViewBuilder private func historyCard(_ item: TravelHistory.Entry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch item {
            case .daily(let saved):
                let daily = model.journal.currentDaily.flatMap { $0.id == saved.id ? $0 : nil } ?? saved
                if let route = model.journey(daily.routeID) {
                    Kicker("Ambient · " + daily.day.start.formatted(date: .abbreviated, time: .omitted)
                           + (daily.closedAt == nil ? " · In progress" : ""))
                    Text(daily.destination.name).font(serif(21))
                    Text(clockText(Int(daily.workSeconds)) + " recorded · " + route.info.name + " · " + miles(route.totalMeters(at: daily.position) - route.totalMeters(at: daily.startPosition)))
                    stops(on: route, from: daily.startPosition, through: daily.position)
                }
            case .session(let entry):
                if let route = model.journey(entry.routeID) {
                    Kicker((entry.hyperfocus == true ? "Hyperfocus · " : "Focus · ") + entry.parked.formatted(date: .abbreviated, time: .shortened))
                    Text(entry.task.isEmpty ? route.info.name : entry.task).font(serif(21))
                    Text(clockText(Int(entry.focusSeconds)) + " focused · " + (entry.target.map { "\(Int($0 / 60)) min target" } ?? "No time limit"))
                    Text(route.info.name + " · " + miles(route.totalMeters(at: entry.endPosition) - route.totalMeters(at: entry.startPosition))).font(.caption)
                    stops(on: route, from: entry.startPosition, through: entry.endPosition)
                }
            case .free(let visit):
                Kicker("Free drive · " + visit.arrived.formatted(date: .abbreviated, time: .shortened))
                Text(visit.destination.name).font(serif(21))
                Text(clockText(Int(visit.focusSeconds)) + " focused · " + miles(visit.meters))
                Button("Explore destination") { place = visit.destination }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding().atlasCard()
    }

    @ViewBuilder private func stops(on route: USRoadTrip, from start: Double, through end: Double) -> some View {
        Button("Explore stop", systemImage: "mappin.and.ellipse") { place = route.parkingSpot(at: end) }
        ForEach(route.passed(from: start, through: end)) { stop in
            Button(stop.name, systemImage: "binoculars") { place = stop }
        }
    }
}
