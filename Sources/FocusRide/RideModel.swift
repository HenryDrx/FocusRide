import SwiftUI
import Combine
import RideCore
import MapKit

@MainActor final class RideModel: ObservableObject {
    var openDashboard: (() -> Void)?
    private(set) var floatingTimer: FloatingTimer?
    @Published private(set) var journal = Journal()
    @Published private(set) var origin: Place
    @Published private(set) var destination: Place?
    @Published private(set) var road: Road?
    @Published var searchMinutes = 30 { didSet { if searchMinutes != oldValue { invalidateDiscovery() } } }
    @Published private(set) var routing = false
    @Published private(set) var discovering = false
    @Published private(set) var routeMessage: String?
    @Published private(set) var discoveryMessage: String?
    @Published private(set) var extraRoads: [Road] = []
    @Published private(set) var storageMessage: String?
    @Published private(set) var now = Date()
    @Published var timing = TimingMode.fixed
    @Published private(set) var conditions = ""
    @Published private(set) var trafficStatus = ""
    private var conditionJob: Task<Void, Never>?
    private var nextUpdate = Date.distantPast
    private var conditionSession: UUID?
    @Published var logbook = false
    let atmosphere = DriveAtmosphere()
    @Published private(set) var localWeather = ""
    @Published private(set) var localZone: TimeZone?
    private var forecastSession: UUID?
    private var forecastDue = Date.distantPast
    private var forecastJob: Task<Void, Never>?
    let catalog: [USRoadTrip]
    private var userRoutes: [String: USRoadTrip] = [:]
    @Published var menuOnly = UserDefaults.standard.bool(forKey: "FocusRideMenuOnly") {
        didSet { UserDefaults.standard.set(menuOnly, forKey: "FocusRideMenuOnly") }
    }
    @Published var hiddenPillSession = UserDefaults.standard.string(forKey: "hiddenPillSession").flatMap(UUID.init(uuidString:)) {
        didSet { UserDefaults.standard.set(hiddenPillSession?.uuidString, forKey: "hiddenPillSession") }
    }
    @Published var showingAmbient = false
    @Published var departure: FocusDeparture
    @Published var reminderApps = UserDefaults.standard.dictionary(forKey: "FocusRideReminderApps") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(reminderApps, forKey: "FocusRideReminderApps") }
    }
    @Published private(set) var reminderVisible = false
    private var distractionCheck = DistractionCheck()
    @Published var ambientExclusions = UserDefaults.standard.dictionary(forKey: "FocusRideAmbientExclusions") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(ambientExclusions, forKey: "FocusRideAmbientExclusions") }
    }
    @Published private(set) var ambientStatus = AmbientStatus.off
    private let macActivity = MacActivity()
    private var ambientClock = AmbientClock()
    private var ambientDirty = false
    private var nextCheckpoint = Date.distantPast
    var session: TripSession? { journal.expedition?.session }
    func journey(_ id: String) -> USRoadTrip? { userRoutes[id] ?? catalog.first { $0.info.id == id } }
    var tripRoute: USRoadTrip? { journal.focusRoute(in: catalog, saved: userRoutes) }
    var lastSpot: Place {
        let latest = journal.expedition?.entries.last
        if let visit = journal.visits.last, visit.arrived > (latest?.parked ?? .distantPast) { return visit.destination }
        if let latest, let route = journey(latest.routeID) { return route.parkingSpot(at: latest.endPosition) }
        return journal.parkedAt ?? origin
    }
    func pendingApproach(to route: USRoadTrip) -> USRoadTrip? {
        let destination = route.parkingSpot(at: journal.departure(on: route))
        for entry in (journal.expedition?.entries ?? []).reversed() {
            if entry.routeID == route.info.id { return nil }
            if let saved = userRoutes[entry.routeID], saved.info.leadsTo == route.info.id {
                return entry.endPosition < saved.road.drivingSeconds && saved.road.destination.point.distance(to: destination.point) < 5 ? saved : nil
            }
        }
        return nil
    }
    let atlas: RoadAtlas?
    private let file: JournalFile
    private var routeJob: Task<Void, Never>?
    private var discoveryJob: Task<Void, Never>?
    private var readFailed = false
    private var clock: AnyCancellable?
    var suggestions: [Road] {
        let local = atlas?.suggestions(from: origin, minutes: searchMinutes) ?? []
        var used = Set<String>()
        return (local + extraRoads).sorted {
            abs($0.drivingSeconds - Double(searchMinutes * 60)) < abs($1.drivingSeconds - Double(searchMinutes * 60))
        }.filter { used.insert($0.destination.id).inserted }
    }

    init(file: JournalFile) {
        self.file = file
        let defaults = UserDefaults.standard
        let timed = defaults.object(forKey: "FocusRideTimed") as? Bool ?? true
        let minutes = Int(defaults.string(forKey: "FocusRideTripMinutes") ?? "") ?? 25
        let hyperfocus = defaults.bool(forKey: "FocusRideRemindersEnabled") &&
                         defaults.dictionary(forKey: "FocusRideReminderApps")?.isEmpty == false
        departure = FocusDeparture(minutes: timed ? minutes : nil, mode: hyperfocus ? .hyperfocus : .focus)
        do { catalog = try JourneyCatalog.load() }
        catch { catalog = (try? USRoadTrip()).map { [$0] } ?? [] }
        atlas = try? RoadAtlas()
        origin = Place(id: "evanston", name: "Downtown Evanston", detail: "Evanston, Illinois", point: .init(lat: 42.047796, lon: -87.683419))
        macActivity.observe(onChange: { [weak self] in self?.updateAmbient(at: Date()) },
                            onQuit: { [weak self] in self?.saveAmbient() })
        loadJournal()
        floatingTimer = FloatingTimer(model: self)
        clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect().sink { [weak self] now in
            self?.tick(now)
        }
    }

    func loadJournal() {
        if ambientDirty {
            saveAmbient()
            guard !ambientDirty else { return }
        }
        do {
            ambientClock = AmbientClock()
            journal = try file.read()
            userRoutes = try (journal.expedition?.savedRoads ?? [:]).mapValues { try USRoadTrip(info: $0.info, legs: [$0.road]) }
            showingAmbient = session == nil && journal.currentDaily != nil && journal.expedition?.reviewing != true
            readFailed = false; storageMessage = nil
            tick()
            planFromParking()
        } catch {
            readFailed = true
            storageMessage = "Your logbook could not be opened. Check access to its file and retry."
        }
    }

    private func commit(_ change: (inout Journal) -> Void) {
        guard !readFailed else { return }
        var next = journal
        change(&next)
        guard next != journal else { return }
        do {
            try file.write(next)
            let reset = journal.manualRideActive != next.manualRideActive ||
                        journal.currentDaily?.id != next.currentDaily?.id ||
                        journal.currentDaily?.livePaused != next.currentDaily?.livePaused
            journal = next; storageMessage = nil
            ambientDirty = false
            if reset {
                ambientClock = AmbientClock()
                nextCheckpoint = Date().addingTimeInterval(15)
                updateAmbient(at: Date())
            }
            updateReminder(at: Date())
            atmosphere.setRunning(session?.runningSince != nil || journal.active?.runningSince != nil)
        } catch { storageMessage = "FocusRide couldn’t save this change. Check available disk space and try again." }
    }
    func beginDaily(route: USRoadTrip, stop: USRoadTrip.Stop, categories: Set<String> = [],
                    blocks: [WorkBlock] = []) {
        commit { $0.startLiveDaily(on: route, stop: stop, categories: categories, blocks: blocks, at: Date()) }
    }

    func setAmbientPaused(_ paused: Bool, id: UUID) {
        commit { $0.setLivePaused(paused, id: id) }
    }

    func finishDaily() {
        updateAmbient(at: Date())
        commit { $0.endDaily(at: Date()) }
    }

    private func updateAmbient(at date: Date) {
        guard !readFailed else { return }
        let observe = journal.currentDaily?.livePaused == false && !journal.manualRideActive && !macActivity.away
        let frontmost = observe && !ambientExclusions.isEmpty ? NSWorkspace.shared.frontmostApplication?.bundleIdentifier : nil
        var next = journal
        let status = ambientClock.sample(&next, at: date, idleSeconds: observe ? macActivity.idleSeconds : 0,
                                         excluded: frontmost.map { ambientExclusions[$0] != nil } ?? false,
                                         away: macActivity.away)
        let changed = status != ambientStatus
        if changed {
            ambientStatus = status
            macActivity.setCounting(status == .running)
        }
        if next.currentDaily != journal.currentDaily {
            journal = next
            ambientDirty = true
        }
        if changed || date >= nextCheckpoint {
            nextCheckpoint = date.addingTimeInterval(15)
            saveAmbient()
        }
    }

    // The map and clock use every live sample. Batch disk writes while moving,
    // then flush on pause, sleep, parking, manual rides and normal termination.
    private func saveAmbient() {
        guard ambientDirty, !readFailed else { return }
        do {
            try file.write(journal)
            ambientDirty = false
            storageMessage = nil
        } catch {
            storageMessage = "Your latest Ambient progress hasn’t been saved. Check disk space and retry."
        }
    }

    private func updateReminder(at date: Date) {
        let apps = session?.runningSince == nil ? [] : session?.watchedApps ?? []
        let frontmost = apps.isEmpty ? nil : NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let show = distractionCheck.shouldRemind(frontmost: frontmost, watched: apps, at: date)
        if reminderVisible != show { reminderVisible = show }
    }

    func tick(_ now: Date = Date()) {
        if journal.currentDaily != nil || ambientDirty { updateAmbient(at: now) }
        updateReminder(at: now)
        atmosphere.setRunning(session?.runningSince != nil || journal.active?.runningSince != nil)
        if let session {
            self.now = now
            updateTripEnvironment(session, at: now)
            return
        }
        guard let drive = journal.active else { return }
        if drive.mode == .live && drive.runningSince != nil && now < (drive.deadline ?? now) {
            updateConditions(drive, at: now)
        }
        self.now = now
        guard let deadline = drive.deadline, now >= deadline else { return }
        commit { $0.reconcile(at: now) }
    }
    private func updateTripEnvironment(_ session: TripSession, at date: Date) {
        if !atmosphere.weatherEnabled || forecastSession != session.id {
            forecastJob?.cancel(); forecastJob = nil; forecastDue = .distantPast
            if !localWeather.isEmpty || localZone != nil { localWeather = ""; localZone = nil }
            forecastSession = session.id
        }
        guard atmosphere.weatherEnabled, session.runningSince != nil, date >= forecastDue, let route = tripRoute else { return }
        forecastDue = date.addingTimeInterval(600)
        let point = route.parkingSpot(at: session.position(on: route, at: date)).point
        forecastJob = Task {
            let result = try? await RoadConditions.environment(at: point)
            guard !Task.isCancelled, atmosphere.weatherEnabled, self.session?.id == session.id else { return }
            localWeather = result?.weather ?? "Weather unavailable"; localZone = result?.zone
        }
    }

    func ignite(on route: USRoadTrip, pace: Double, saved: SavedJourney?) {
        guard !journal.manualRideActive, !showingAmbient, !journal.showingArrival,
              journal.expedition?.reviewing != true else { return }
        let apps = Set(reminderApps.keys)
        let draft: FocusDeparture
        switch departure.step {
        case .duration:
            guard let ready = departure.quickStartDraft(hasReminderApps: !apps.isEmpty) else {
                departure.confirmTime() // Hyperfocus still needs an app selection.
                return
            }
            draft = ready
        case .mode: return
        case .cockpit: draft = departure
        }
        now = Date()
        commit { $0.startFocus(draft, on: route, at: now, reminderApps: apps, pace: pace, saved: saved) }
        guard session != nil else { return }
        if let saved { userRoutes[saved.info.id] = route }
        let defaults = UserDefaults.standard
        defaults.set(draft.minutes != nil, forKey: "FocusRideTimed")
        if let minutes = draft.minutes { defaults.set(String(minutes), forKey: "FocusRideTripMinutes") }
        defaults.set(draft.mode == .hyperfocus, forKey: "FocusRideRemindersEnabled")
        departure = FocusDeparture(minutes: draft.minutes, mode: draft.mode)
    }
    func setTripTarget(_ seconds: Double?) { now = Date(); commit { $0.changeTripTarget(seconds, on: tripRoute, at: now) } }
    func pauseTrip() {
        now = Date()
        commit { $0.pauseOrResumeTrip(at: now) }
    }
    func parkTrip() {
        guard let tripRoute else { return }
        now = Date()
        commit { $0.parkTrip(on: tripRoute, at: now) }
    }
    func closeTripReview() { commit { $0.leaveTripReview() } }

    func start() {
        guard let road, !routing, road.origin.id == origin.id, road.destination.id == destination?.id else { return }
        now = Date(); logbook = false; conditions = ""; trafficStatus = ""
        commit { $0.start(road, mode: timing, at: now) }
    }
    func pauseResume() {
        conditionJob?.cancel(); conditionJob = nil; nextUpdate = .distantPast
        commit { $0.togglePause(at: Date()) }
    }
    private func updateConditions(_ drive: Drive, at date: Date) {
        if conditionSession != drive.id {
            conditionJob?.cancel(); conditionSession = drive.id
            nextUpdate = .distantPast; conditions = ""; trafficStatus = ""
        }
        guard date >= nextUpdate else { return }
        nextUpdate = date.addingTimeInterval(300)
        let point = RoadTrack(drive.road).position(at: drive.fraction(at: date)).point
        trafficStatus = "Checking traffic"
        conditionJob = Task {
            async let forecast = try? RoadConditions.weather(at: point)
            let eta = try? await RoadConditions.eta(from: point, to: drive.road.destination)
            guard !Task.isCancelled, journal.active?.id == drive.id, journal.active?.runningSince != nil else { return }
            if let eta {
                let received = Date()
                commit { $0.adjustETA(remaining: eta - received.timeIntervalSince(date), at: received) }
                trafficStatus = "Traffic updated " + received.formatted(date: .omitted, time: .shortened)
            } else { trafficStatus = "Traffic unavailable" }
            let weather = await forecast
            guard !Task.isCancelled, journal.active?.id == drive.id else { return }
            conditions = weather ?? ""
        }
    }
    func endEarly() {
        commit { $0.endEarly(at: Date()) }
        if journal.active == nil && !journal.showingArrival { planFromParking() }
    }
    func nextDrive() {
        commit { $0.leaveArrival() }
        if !journal.showingArrival { planFromParking(); logbook = false }
    }
    func planFromParking() {
        let place = journal.parkedAt ?? atlas?.places.first(where: { $0.id == "evanston" }) ?? origin
        chooseOrigin(place)
        if let next = journal.nextStop, journal.active == nil, !journal.showingArrival { chooseDestination(next) }
    }
    func chooseOrigin(_ place: Place) {
        routeJob?.cancel(); invalidateDiscovery()
        origin = place; road = nil; destination = nil; routing = false; routeMessage = nil
        let locals = atlas?.suggestions(from: place, minutes: searchMinutes) ?? []
        if let first = locals.first(where: { $0.destination.id == "conservatory" }) ?? locals.first { choose(first) }
    }
    func choose(_ selected: Road) {
        guard selected.origin.id == origin.id else { return }
        routeJob?.cancel(); routing = false; routeMessage = nil
        road = selected; destination = selected.destination
    }
    func chooseDestination(_ place: Place) {
        routeJob?.cancel()
        destination = place; road = nil; routeMessage = nil; routing = false
        if origin.point.distance(to: place.point) < 20 {
            routeMessage = "Choose a destination farther from your departure."; return
        }
        if let existing = suggestions.first(where: { $0.destination.id == place.id }) { choose(existing); return }
        let from = origin
        routing = true
        routeJob = Task {
            do {
                let loaded = try await MapsService.directions(from: from, to: place)
                try Task.checkCancellation()
                road = loaded
            } catch {
                guard !Task.isCancelled else { return }
                routeMessage = "Apple Maps couldn’t find a driving route. Retry or choose another stop."
            }
            routing = false
        }
    }
    var searchOrigin: Place { journal.active?.road.destination ?? (journal.showingArrival ? journal.parkedAt : nil) ?? origin }
    func selectStop(_ place: Place) {
        if journal.active != nil { commit { $0.queue(place) }; return }
        if journal.showingArrival { nextDrive() }
        chooseDestination(place)
    }
    func toggleSaved(_ place: Place) {
        if journal.savedPlaces.contains(where: { $0.id == place.id }) { commit { $0.unsave(place) } }
        else { commit { $0.save([place]) } }
    }
    func importPlaces(_ places: [Place]) -> Int {
        let previous = journal.savedPlaces.count
        commit { $0.save(places) }
        return journal.savedPlaces.count - previous
    }
    private func invalidateDiscovery() {
        discoveryJob?.cancel(); extraRoads = []; discovering = false; discoveryMessage = nil
    }
    func discover() {
        invalidateDiscovery()
        discovering = true
        let from = origin, duration = searchMinutes
        discoveryJob = Task {
            do {
                let roads = try await MapsService.discover(from: from, minutes: duration)
                try Task.checkCancellation()
                extraRoads = roads
                if roads.isEmpty { discoveryMessage = "No nearby driving routes found. Try searching for a place." }
            } catch {
                guard !Task.isCancelled else { return }
                discoveryMessage = "Nearby search is unavailable. Try again when Apple Maps is connected."
            }
            discovering = false
        }
    }
}
