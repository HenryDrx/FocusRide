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
        GeometryReader { geo in
            ZStack {
                RoadMap(origin: browsingGuide?.departure ?? mapOrigin, road: browsingGuide == nil ? road : nil, progress: active?.fraction(at: model.now),
                        follow: active != nil && follow, satellite: satellite,
                        guide: mapPicks,
                        selectPlace: { model.selectStop($0); closeSearch() })
                    .ignoresSafeArea()
                    .simultaneousGesture(TapGesture().onEnded { if searchOpen { closeSearch() } })
                if let drive = active, model.minimal {
                    Rectangle().fill(.thickMaterial).ignoresSafeArea()
                    VStack(spacing: 9) {
                        Text(drive.runningSince == nil ? "Drive paused" : "Focus time remaining").font(.headline).foregroundStyle(.secondary)
                        Text(clockText(drive.remaining(at: model.now))).font(.system(size: 90, weight: .thin, design: .rounded)).monospacedDigit()
                    }
                }

                VStack {
                    Spacer()
                    if let text = model.storageMessage {
                        HStack { Text(text); Button("Reload logbook") { model.loadJournal() } }.padding(10).glassPanel(12)
                    }
                    if let drive = active { driveTicket(drive) }
                    else if let visit = arrived { arrivalTicket(visit) }
                    else { planTicket }
                }.frame(maxWidth: min(720, geo.size.width - 115)).padding(.bottom, 37)
                if road?.source == .starter && !(active != nil && model.minimal) {
                    VStack { Spacer(); HStack {
                        Link("© OpenStreetMap", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                            .font(.system(size: 9)).padding(.horizontal, 5).padding(.vertical, 2)
                            .background(.regularMaterial, in: Capsule())
                        Spacer()
                    } }.padding(.leading, 8).padding(.bottom, 29)
                }
                VStack {
                    HStack(alignment: .top) {
                        HStack(spacing: 6) {
                            Image(systemName: "steeringwheel").foregroundStyle(Ink.blue)
                            Text("FocusRide").font(.system(size: 15, weight: .bold, design: .rounded))
                        }.padding(.horizontal, 12).frame(height: 40).glassPanel(13)
                        Spacer()
                        HStack(spacing: 2) {
                            if active == nil, arrived == nil, let returnToTrip {
                                iconButton("road.lanes", "Back to focus timer") { returnToTrip() }
                            }
                            iconButton(satellite ? "globe.americas.fill" : "square.2.layers.3d", "Switch map style") { satellite.toggle() }
                            iconButton("book.closed", "Open logbook") { closeSearch(); model.logbook = true }
                        }.padding(.horizontal, 3).glassPanel(13)
                    }.padding(.horizontal, 16).padding(.leading, 59)
                    Spacer()
                }.padding(.top, 13)
                VStack {
                    DestinationSearch(model: model, expanded: $searchOpen, endpoint: $endpoint, query: $query,
                                      width: max(330, min(450, geo.size.width - 420)))
                    Spacer()
                }.padding(.top, 10)
            }
        }.preferredColorScheme(.light).tint(Ink.blue).foregroundStyle(Ink.text)
            .background(Button("Find a destination") { openSearch(.to) }.keyboardShortcut("f", modifiers: .command).hidden())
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

    private var planTicket: some View {
        AtlasTicket(heading: "Road pass", reference: "DEPARTURE") {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Button { openSearch(.from) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "circle.inset.filled"); Text("From \(model.origin.name)").lineLimit(1); Image(systemName: "chevron.down").font(.system(size: 9))
                        }.font(.caption.weight(.semibold)).foregroundStyle(Ink.muted)
                    }.buttonStyle(.plain).accessibilityLabel("Change departure, \(model.origin.name)")
                    Button { openSearch(.to) } label: {
                        Text(model.destination?.name ?? "Choose a destination").font(.system(size: 23, weight: .semibold, design: .rounded))
                            .lineLimit(2).multilineTextAlignment(.leading)
                    }.buttonStyle(.plain)
                    if let road {
                        Label("\(miles(road.meters))  ·  \(driveTime(road)) estimated drive", systemImage: "road.lanes")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if model.routing { ProgressView("Finding route…").controlSize(.small) }
                }
                Spacer(minLength: 2)
                Picker("Ride timing", selection: $model.timing) {
                    Text("Fixed").tag(TimingMode.fixed); Text("Live conditions").tag(TimingMode.live)
                }.labelsHidden().fixedSize()
                Button { follow = false; model.start() } label: { Label("Start drive", systemImage: "play.fill") }
                    .buttonStyle(DriveButton()).disabled(model.road == nil || model.routing || model.storageMessage != nil)
            }
            if model.timing == .live {
                Text("Traffic can shift arrival by up to 10% (3 min max). Weather uses your virtual route location.")
                    .font(.caption).foregroundStyle(Ink.muted)
            }
            if let message = model.routeMessage {
                HStack { Text(message).font(.caption); Button("Retry") { if let p = model.destination { model.chooseDestination(p) } } }
            }
        }
    }

    private func driveTicket(_ drive: Drive) -> some View {
        AtlasTicket(heading: "Road pass", reference: drive.runningSince == nil ? "PAUSED" : "EN ROUTE") {
            HStack(spacing: 13) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(drive.runningSince == nil ? "Paused" : "Driving to", systemImage: "car.side").font(.caption).foregroundStyle(.secondary)
                    Text(drive.road.destination.name).font(serif(25)).lineLimit(2)
                }
                Spacer()
                iconButton(drive.runningSince == nil ? "play.fill" : "pause.fill", drive.runningSince == nil ? "Resume drive" : "Pause drive") { model.pauseResume() }
                Menu {
                    Button(model.minimal ? "Show journey map" : "Minimal timer") { model.minimal.toggle() }
                    Button(follow ? "Show whole route" : "Follow car") { model.minimal = false; follow.toggle() }
                    Divider(); Button("End drive early…") { endPrompt = true }
                } label: { Image(systemName: "ellipsis.circle").font(.title3) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Drive options")
            }
            HStack {
                AtlasReading(title: "Remaining", value: clockText(drive.remaining(at: model.now)))
                Spacer()
                AtlasReading(title: "Distance left", value: miles(drive.road.meters * (1 - drive.fraction(at: model.now))))
                Spacer()
                AtlasReading(title: "Arrival · local time", value: drive.deadline?.formatted(date: .omitted, time: .shortened) ?? "Paused")
            }
            ProgressView(value: drive.fraction(at: model.now)).tint(Ink.blue)
            if drive.mode == .live {
                HStack {
                    Text(model.trafficStatus.isEmpty ? "Checking traffic" : model.trafficStatus)
                    Spacer()
                    if !model.conditions.isEmpty {
                        Link(model.conditions + " · Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                    }
                }.font(.caption).foregroundStyle(Ink.muted)
            }
            if let next = model.journal.nextStop { Text("Next stop · \(next.name)").font(.caption).foregroundStyle(.secondary) }
        }
    }
    private func arrivalTicket(_ visit: Arrival) -> some View {
        AtlasTicket(heading: "Road pass", reference: "COMPLETED") {
            HStack(spacing: 13) {
                ArrivalStamp(visit: visit)
                VStack(alignment: .leading, spacing: 4) {
                    Text(visit.destination.name).font(serif(23))
                    Text(clockText(Int(ceil(visit.focusSeconds))) + " focused · " + miles(visit.meters)).font(.caption)
                }
                Spacer()
                Button("Explore", systemImage: "binoculars") { exploring = true }.buttonStyle(ActionButton(filled: false))
                Button("Next drive") { model.nextDrive() }.buttonStyle(DriveButton())
            }
        }
    }
    private func iconButton(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 35, height: 38).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
    private func openSearch(_ target: SearchEndpoint) { endpoint = target; query = ""; searchOpen = true }
    private func closeSearch() { searchOpen = false; endpoint = .to; query = "" }
}

private struct DriveButton: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .semibold)).padding(.horizontal, 18).frame(height: 40)
            .foregroundStyle(.white).background(Ink.blue, in: Capsule()).opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
    }
}
