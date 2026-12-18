import SwiftUI
import CoreLocation
import RideCore

struct RouteBrowser: View {
    @ObservedObject var model: RideModel
    let current: USRoadTrip
    let choose: (USRoadTrip, SavedJourney?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var connection: RouteInfo?
    @State private var custom = false

    @FocusState private var focusedRoad: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                Text("Change road").font(.system(size: 23, weight: .semibold))
                Spacer()
                Button("Custom destination…") { custom = true }
                    .buttonStyle(.plain).foregroundStyle(AtlasInk.cypress)
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 24).frame(height: 68)
            Rectangle().fill(AtlasInk.rule).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(model.catalog, id: \.info.id) { road in
                            row(road).id(road.info.id)
                        }
                    }.padding(12)
                }
                .onAppear { proxy.scrollTo(current.info.id, anchor: .center) }
                .onMoveCommand { direction in
                    guard direction == .up || direction == .down, !model.catalog.isEmpty else { return }
                    let id = focusedRoad ?? current.info.id
                    let index = model.catalog.firstIndex { $0.info.id == id } ?? 0
                    let step = direction == .up ? -1 : 1
                    let next = model.catalog[min(model.catalog.count - 1, max(0, index + step))].info.id
                    focusedRoad = next
                    proxy.scrollTo(next)
                }
            }
        }
        .frame(width: 548, height: 464)
        .background(AtlasInk.paper).foregroundStyle(AtlasInk.ink).tint(AtlasInk.cypress)
        .sheet(item: $connection) { info in
            if let route = model.journey(info.id) {
                ConnectionSheet(model: model, route: route, custom: false, choose: selectCustom)
            }
        }
        .sheet(isPresented: $custom) {
            ConnectionSheet(model: model, route: current, custom: true, choose: selectCustom)
        }
    }

    private func row(_ route: USRoadTrip) -> some View {
        let selected = route.info.id == current.info.id
        let parked = model.journal.departure(on: route)
        return HStack(spacing: 12) {
            Button { choose(route, nil) } label: {
                HStack(spacing: 15) {
                    AtlasPrint(route: route.info, thumbnail: true)
                        .frame(width: 88, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(route.info.name).font(.system(size: 16, weight: .medium))
                        Text(route.info.region + (parked > 0 ? " · In progress" : ""))
                            .font(.system(size: 13)).foregroundStyle(AtlasInk.muted)
                    }.lineLimit(1).minimumScaleFactor(0.9)
                    Spacer(minLength: 4)
                    if selected {
                        Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AtlasInk.cypress).accessibilityHidden(true)
                    }
                }
                .padding(.vertical, 12).padding(.leading, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($focusedRoad, equals: route.info.id)
            .accessibilityAddTraits(selected ? .isSelected : [])
            Menu {
                if let approach = model.pendingApproach(to: route) {
                    Button("Resume approach") { choose(approach, nil) }
                }
                Button("Drive there…") { connection = route.info }
                if let url = route.info.photoSource.flatMap(URL.init(string:)) {
                    Link(route.info.credit ?? "Photo credit", destination: url)
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold))
                    .frame(width: 34, height: 34).contentShape(Rectangle())
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("More about " + route.info.name)
        }
        .padding(.trailing, 10)
        .background(selected ? AtlasInk.wash : .clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .bottom) {
            if !selected {
                Rectangle().fill(AtlasInk.rule).frame(height: 0.5).padding(.leading, 115)
                    .allowsHitTesting(false)
            }
        }
    }

    private func selectCustom(_ saved: SavedJourney) {
        if let route = try? USRoadTrip(info: saved.info, legs: [saved.road]) {
            connection = nil
            custom = false
            choose(route, saved)
        }
    }
}

private final class OneShotLocation: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published var place: Place?
    @Published var message: String?
    private var requested = false
    override init() { super.init(); manager.delegate = self }
    func locate() { requested = true; message = "Finding your location…"; check() }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { if requested { check() } }
    private func check() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default: requested = false; message = "Location is unavailable. Search for a departure below."
        }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let point = locations.last else { return }
        requested = false; message = nil
        place = Place(id: UUID().uuidString, name: "Current location", detail: "", point: GeoPoint(point.coordinate))
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        requested = false; message = "Location is unavailable. Search for a departure below."
    }
}

private struct ConnectionSheet: View {
    @ObservedObject var model: RideModel
    let route: USRoadTrip
    let custom: Bool
    let choose: (SavedJourney) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var location = OneShotLocation()
    @State private var origin: Place?
    @State private var destination: Place?
    @State private var searchingOrigin = false
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var road: Road?
    @State private var message = ""
    @State private var request = UUID()
    @State private var searchRequest = UUID()
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text(custom ? "Custom scenic drive" : "Drive there").font(serif(26)); Spacer(); Button("Back") { dismiss() } }
            Text("From " + (origin?.name ?? "your departure"))
            HStack {
                Button("Change departure") { beginSearch(origin: true) }
                Button("Use my current location") { location.locate() }
            }
            if let text = location.message { Text(text).font(.caption) }
            Text("To " + (destination?.name ?? "your destination"))
            if custom { Button("Choose destination") { beginSearch(origin: false) } }
            HStack {
                TextField(searchingOrigin ? "Search departure" : "Search destination", text: $query).onSubmit { search() }
                Button("Search") { search() }.disabled(query.isEmpty)
            }
            ForEach(results.prefix(4)) { place in
                Button(place.name + " · " + place.detail) {
                    if searchingOrigin { origin = place; if custom && destination == nil { searchingOrigin = false } } else { destination = place }
                    results = []; query = ""; calculate()
                }
            }
            Text(message).font(.callout).foregroundStyle(.secondary)
            HStack {
                if road == nil && destination != nil { Button("Retry directions") { calculate() } }
                Spacer()
                Button("Use this road") {
                    if let road { choose(SavedJourney(road: road, leadsTo: custom ? nil : route.info.id)) }
                }.disabled(road == nil).buttonStyle(ActionButton())
            }
        }.padding(22).frame(width: 470)
            .onAppear {
                if model.journal.expedition?.entries.last != nil || model.journal.parkedAt != nil { origin = model.lastSpot }
                searchingOrigin = !custom || origin == nil
                if !custom { destination = route.parkingSpot(at: model.journal.departure(on: route)); calculate() }
            }
            .onChange(of: location.place) { _,p in if let p { origin = p; calculate() } }
    }
    private func beginSearch(origin: Bool) { searchingOrigin = origin; query = ""; results = []; searchRequest = UUID() }
    private func search() {
        let token = UUID(); searchRequest = token; let text = query; message = "Searching…"
        Task {
            let found = (try? await MapsService.search(text, near: origin ?? model.lastSpot)) ?? []
            guard token == searchRequest else { return }
            results = found; message = found.isEmpty ? "No places found. Try a city and country." : ""
        }
    }
    private func calculate() {
        let token = UUID(); request = token; road = nil
        guard let destination else { return }
        guard let from = origin else { message = "Choose your current location or search for a departure."; return }
        guard from.point.distance(to: destination.point) > 30 else { message = "Already at the start. Go back and select this road."; return }
        message = "Finding a driving connection…"
        Task {
            let result = try? await MapsService.directions(from: from, to: destination)
            guard request == token else { return }
            road = result
            message = result.map { miles($0.meters) + " · estimated drive " + driveTime($0) } ?? "No driving connection available. Choose another departure or select the road directly."
        }
    }
}
