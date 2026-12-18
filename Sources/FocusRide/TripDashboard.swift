import SwiftUI
import RideCore

func tripClock(_ session: TripSession, at date: Date) -> String {
    let reading = session.clockReading(at: date)
    return (reading.overtime ? "+" : "") + clockText(reading.seconds)
}

struct FocusRideHome: View {
    @ObservedObject var model: RideModel
    @Environment(\.openWindow) private var openWindow
    @StateObject private var playback = PrintPlayback()

    var body: some View {
        dashboard.environmentObject(playback).background(DashboardWindow(timer: model.floatingTimer)).onAppear {
            let open = openWindow
            model.openDashboard = { open(id: "dashboard"); NSApp.activate(ignoringOtherApps: true) }
        }
    }

    @ViewBuilder private var dashboard: some View {
        if let route = model.tripRoute {
            TripDashboard(model: model, manualRoute: route)
        } else {
            Dashboard(model: model)
        }
    }
}

private struct TripDashboard: View {
    @ObservedObject var model: RideModel
    let manualRoute: USRoadTrip
    @State private var freeDrive = false
    @State private var selected: USRoadTrip?
    @State private var saved: SavedJourney?
    @State private var dailyRouteID = ""
    @State private var dailyDestinationID = ""
    @State private var follow = false
    @State private var preview = false
    @State private var liveMap = false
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

    private var planning: Bool { !ambient && session == nil && review == nil }
    private var showingTimer: Bool { inCar || (session != nil && !liveMap) }
    private var showingMap: Bool { session != nil || (review == nil ? preview : !preview) }

    private func map(_ layout: AtlasLayout) -> some View {
        let start = session?.startPosition ?? review?.startPosition ?? model.journal.departure(on: route)
        let current = session?.position(on: route, at: model.now) ?? review?.endPosition ?? start
        let duration = session.map(\.target) ?? model.departure.target
        return FocusRoad(route: route, start: start, position: current, target: duration, pace: session?.pace ?? pace,
                         review: review, follow: follow, insets: layout.mapInsets, explore: { explore = $0 })
            .environment(\.colorScheme, .dark)
            .overlay(alignment: .topTrailing) {
                tool(follow ? "map" : "location.fill", follow ? "Show drive" : "Follow car") { follow.toggle() }
                    .background(AtlasInk.paper, in: RoundedRectangle(cornerRadius: 8))
                    .padding(.trailing, 19).padding(.top, 37)
            }
            .overlay(alignment: .bottom) { attribution.padding(.bottom, 10) }
    }

    private var attribution: some View {
        Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
            .font(.system(size: 11)).foregroundStyle(AtlasInk.ink)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(AtlasInk.paper, in: RoundedRectangle(cornerRadius: 3))
    }

    private var ambientView: some View {
        ZStack {
            DailyRoad(route: route, daily: model.journal.currentDaily, start: model.journal.dailyStart(on: route),
                      destination: dailyDestinationID, follow: follow, explore: { explore = $0 })
            VStack(spacing: 0) {
                toolbar.padding(.horizontal, 42).padding(.top, 41)
                Spacer(minLength: 6)
                storageNotice
                AmbientTicket(model: model, route: route, routeID: $dailyRouteID,
                              destinationID: $dailyDestinationID, explore: $explore)
                    .padding(17).frame(width: 640).atlasCard()
                    .shadow(color: .black.opacity(0.13), radius: 10, y: 3)
                    .padding(.bottom, 14)
                attribution.padding(.bottom, 8)
            }
        }
    }

    @ViewBuilder private var storageNotice: some View {
        if let message = model.storageMessage {
            HStack {
                Text(message).font(.callout)
                Button("Reload") { model.loadJournal() }
            }.padding(8).background(AtlasInk.paper).foregroundStyle(AtlasInk.ink)
        }
    }

    private func atlas(_ layout: AtlasLayout) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                toolbar.padding(.top, layout.top)
                FocusTimer(model: model, route: route, review: review, layout: layout, pace: pace,
                           editing: $editing, showingMap: showingMap, toggleMap: {
                               preview.toggle()
                               follow = false
                           }, changeRoad: { browse = true }, explore: { explore = $0 }, start: start, chooseApps: { reminders = true })
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                storageNotice
            }
            .padding(.horizontal, layout.inset)
            .padding(.bottom, layout.bottom)
            .frame(width: layout.panel)
            .foregroundStyle(AtlasInk.ink)
            .background(AtlasInk.paper)
            if showingMap {
                map(layout)
            } else {
                AtlasPrint(route: route.info)
            }
        }
        .tint(AtlasInk.cypress)
    }

    var body: some View {
        if model.journal.active != nil || model.journal.showingArrival || (freeDrive && session == nil && !ambient) {
            Dashboard(model: model, returnToTrip: { freeDrive = false })
                .onAppear { freeDrive = true }
        } else {
            focusDashboard
        }
    }

    private var focusDashboard: some View {
        GeometryReader { geometry in
            let layout = AtlasLayout(size: geometry.size)
            ZStack {
                AtlasInk.paper
                if ambient {
                    ambientView
                } else if showingTimer {
                    CockpitView(model: model, route: route,
                                start: start, showMap: { liveMap = true })
                        .transition(.opacity)
                } else {
                    atlas(layout).transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: showingTimer)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: preview)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.light).tint(Ink.blue)
        .sheet(item: $explore) { ExploreStop(place: $0) }
        .sheet(isPresented: $book) { TripBook(model: model) }
        .sheet(isPresented: $reminders) {
            ActivityAppPicker(selected: $model.reminderApps, ambient: false)
        }
        .sheet(isPresented: $browse) {
            RouteBrowser(model: model, current: route) { road, custom in
                // Only new destinations and saved approaches need a map preview.
                if custom != nil || road.info.leadsTo != nil { preview = true }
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
            liveMap = false
            if id == nil { follow = false; preview = false }
        }
        .onChange(of: review?.id) { _, id in
            if id == nil { follow = false; preview = false }
        }
        .onChange(of: model.journal.currentDaily?.id) { old, new in
            if old != nil && new == nil { model.showingAmbient = false }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 0) {
            if ambient {
                Button("Back to timer", systemImage: "chevron.left") {
                    model.showingAmbient = false
                }.buttonStyle(.plain).padding(.horizontal, 14).frame(height: 38).glassPanel(19)
            } else if session != nil {
                Button("Back to timer", systemImage: "chevron.left") { liveMap = false }
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction)
                    .font(.system(size: 14, weight: .medium)).frame(height: 38)
            } else {
                DriveWordmark(color: AtlasInk.ink)
            }
            Spacer(minLength: 4)
            HStack(spacing: 1) {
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
                            Button("Free drive…") { freeDrive = true }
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
                            .frame(width: 36, height: 36).contentShape(Rectangle())
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden)
                        .frame(width: 36, height: 36).tint(AtlasInk.ink)
                        .help("More options").accessibilityLabel("More options")
                }
            }
            .background(ambient ? AtlasInk.paper : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func tool(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .medium))
                .foregroundStyle(AtlasInk.ink).frame(width: 36, height: 36).contentShape(Rectangle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }

    private func start() {
        guard planning, !freeDrive, !editing, !ambience, !browse, !reminders, !book, explore == nil else { return }
        model.ignite(on: route, pace: pace, saved: saved)
        if session != nil {
            preview = false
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
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Logbook").font(.system(size: 23, weight: .semibold))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let history, !history.entries.isEmpty {
                let delta = liveChange(since: history)
                HStack(spacing: 15) {
                    Text(clockText(Int(history.seconds + delta.seconds)) + " recorded")
                    Text(miles(history.meters + delta.meters))
                    Text("\(history.visited.count) " + (history.visited.count == 1 ? "place" : "places"))
                    Text("\(history.laps) " + (history.laps == 1 ? "lap" : "laps"))
                }
                .monospacedDigit().foregroundStyle(AtlasInk.muted)
                .accessibilityElement(children: .combine).padding(.top, 8)
            }
            Picker("Logbook view", selection: $page) {
                ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.large)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 16)
            if page == .map, let history { TravelMap(lines: history.lines).id(history.meters) }
            else if page == .album, let history { PostcardAlbum(cards: history.postcards, selected: $place) }
            else if history?.entries.isEmpty == true {
                Text("Your first entry appears when you park.")
                    .font(.system(size: 15)).foregroundStyle(AtlasInk.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(history?.entries ?? []) { entry in
                            historyRow(entry)
                        }
                    }
                }
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 24).padding(.vertical, 20)
        .frame(width: 590, height: 460)
        .foregroundStyle(AtlasInk.ink).background(AtlasInk.paper).tint(AtlasInk.cypress)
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

    private func heading(_ title: String, mode: String, date: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(mode).fontWeight(.medium).foregroundStyle(AtlasInk.cypress)
                Spacer()
                Text(date).foregroundStyle(AtlasInk.muted)
            }
            Text(title).font(.system(size: 17, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func historyRow(_ item: TravelHistory.Entry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Rectangle().fill(AtlasInk.rule).frame(height: 0.5).padding(.bottom, 8)
            switch item {
            case .daily(let saved):
                let daily = model.journal.currentDaily.flatMap { $0.id == saved.id ? $0 : nil } ?? saved
                if let route = model.journey(daily.routeID) {
                    heading(daily.destination.name, mode: daily.closedAt == nil ? "Ambient · In progress" : "Ambient",
                            date: daily.day.start.formatted(date: .abbreviated, time: .omitted))
                    Text(clockText(Int(daily.workSeconds)) + " recorded · " + route.info.name + " · " + miles(route.totalMeters(at: daily.position) - route.totalMeters(at: daily.startPosition)))
                        .foregroundStyle(AtlasInk.muted)
                    stops(on: route, from: daily.startPosition, through: daily.position)
                }
            case .session(let entry):
                if let route = model.journey(entry.routeID) {
                    heading(entry.task.isEmpty ? route.info.name : entry.task,
                            mode: entry.hyperfocus == true ? "Hyperfocus" : "Focus",
                            date: entry.parked.formatted(date: .abbreviated, time: .shortened))
                    let target = entry.target.map { "\(Int($0 / 60)) min target" } ?? "No time limit"
                    let road = entry.task.isEmpty ? "" : route.info.name + " · "
                    Text(clockText(Int(entry.focusSeconds)) + " focused · " + target)
                    Text(road + miles(entry.drivenMeters(on: route))).foregroundStyle(AtlasInk.muted)
                    stops(on: route, from: entry.startPosition, through: entry.endPosition)
                }
            case .free(let visit):
                heading(visit.destination.name, mode: "Free drive",
                        date: visit.arrived.formatted(date: .abbreviated, time: .shortened))
                Text(clockText(Int(visit.focusSeconds)) + " focused · " + miles(visit.meters))
                    .foregroundStyle(AtlasInk.muted)
                Button("Explore destination", systemImage: "mappin.and.ellipse") { place = visit.destination }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 14).padding(.trailing, 8)
        .buttonStyle(StopButton())
    }

    private struct StopButton: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AtlasInk.cypress)
                .frame(minHeight: 26).contentShape(Rectangle())
                .opacity(configuration.isPressed ? 0.7 : 1)
        }
    }

    @ViewBuilder private func stops(on route: USRoadTrip, from start: Double, through end: Double) -> some View {
        Button("Explore stop", systemImage: "mappin.and.ellipse") { place = route.parkingSpot(at: end) }
        ForEach(route.passed(from: start, through: end)) { stop in
            Button(stop.name, systemImage: "binoculars") { place = stop }
        }
    }
}
