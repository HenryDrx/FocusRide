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

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Roads").font(.title2.weight(.semibold))
                Spacer()
                Button("Custom destination…") { custom = true }
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(20)
            Divider()
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(model.catalog, id: \.info.id) { road in
                        row(road)
                    }
                }.padding(12)
            }
        }.frame(width: 510, height: 452)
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
            Button {
                choose(route, nil)
            } label: {
                HStack(spacing: 12) {
                    if let resource = route.info.resource, let url = JourneyCatalog.asset(resource, extension: "jpg"),
                       let image = NSImage(contentsOf: url) {
                        Image(nsImage: image).resizable().scaledToFill().frame(width: 68, height: 46)
                            .clipShape(RoundedRectangle(cornerRadius: 9)).accessibilityHidden(true)
                    } else {
                        Image(systemName: "road.lanes").font(.title2).frame(width: 68, height: 46)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(route.info.name).font(.headline)
                        Text(route.info.region + (parked > 0 ? " · In progress" : ""))
                            .font(.callout).foregroundStyle(Ink.muted)
                    }.lineLimit(1)
                    Spacer()
                    if selected { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Ink.blue) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            Menu {
                if let approach = model.pendingApproach(to: route) {
                    Button("Resume approach") { choose(approach, nil) }
                }
                Button("Drive there…") { connection = route.info }
                if let url = route.info.photoSource.flatMap(URL.init(string:)) {
                    Link(route.info.credit ?? "Photo credit", destination: url)
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(width: 30, height: 32)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("More about " + route.info.name)
        }.padding(9).background(selected ? Ink.pale : .clear, in: RoundedRectangle(cornerRadius: 14))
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
