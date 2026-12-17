import SwiftUI
import MapKit
import UniformTypeIdentifiers
import RideCore

enum SearchEndpoint { case from, to }

struct DestinationSearch: View {
    @ObservedObject var model: RideModel
    @Binding var expanded: Bool
    @Binding var endpoint: SearchEndpoint
    @Binding var query: String
    let width: CGFloat
    @FocusState private var typing: Bool
    @State private var online: [Place] = []
    @State private var message: String?
    @State private var loading = false
    @State private var importing = false
    @State private var importMessage: String?
    @State private var savedOnly = false
    @State private var byTime = false
    @State private var guideRoads: [String: Road] = [:]
    @State private var resultsHeight: CGFloat = 130
    @State private var foundCity: String?
    private var guide: CityGuide? {
        term.isEmpty ? CityGuide.near(anchor.point) : CityGuide.named(term)
    }
    @State private var refresh = 0
    private var anchor: Place { model.searchOrigin }
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var recent: [Place] {
        var seen = Set<String>()
        return model.journal.visits.reversed().flatMap { [$0.destination, $0.origin] }.filter { seen.insert($0.id).inserted }
    }
    private var starter: [Place] {
        if endpoint == .from { return model.atlas?.places ?? [] }
        if model.journal.active == nil && !model.journal.showingArrival { return model.suggestions.map(\.destination) }
        return model.atlas?.suggestions(from: anchor, minutes: model.searchMinutes).map(\.destination) ?? []
    }
    private func matching(_ items: [Place]) -> [Place] {
        items.filter { (endpoint == .from || $0.point.distance(to: anchor.point) > 20)
            && (term.isEmpty || ($0.name + " " + $0.detail).localizedCaseInsensitiveContains(term)) }
    }
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(DriveInk.sun)
                TextField(endpoint == .from ? "Search departure…" : "Where do you want to go?", text: $query)
                    .textFieldStyle(.plain).font(.system(size: 15, weight: .medium))
                    .focused($typing).onSubmit { expanded = true; refresh += 1 }
                    .onTapGesture { expanded = true }
                if expanded {
                    Button { close() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel("Close search")
                } else {
                    Text("⌘F").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 15).frame(height: 45).driveGlass(radius: 15)
                .contentShape(Rectangle()).onTapGesture { expanded = true; typing = true }
            if expanded {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 6) {
                        Menu {
                            ForEach(CityGuide.all) { city in
                                Button(city.name) { query = city.name; savedOnly = false; byTime = false }
                            }
                        } label: { Label("City guides", systemImage: "map") }.fixedSize()
                        Spacer()
                        Button("By drive time") { byTime = true; savedOnly = false; query = "" }
                            .buttonStyle(ChipStyle(selected: byTime)).disabled(endpoint == .from || model.journal.active != nil || model.journal.showingArrival)
                        Button("Your places") { savedOnly = true; byTime = false; query = "" }
                            .buttonStyle(ChipStyle(selected: savedOnly))
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            if savedOnly {
                                let saved = matching(model.journal.savedPlaces)
                                let visited = matching(recent).filter { p in !saved.contains(where: { $0.id == p.id }) }
                                group("Saved", places: saved)
                                group("Previously visited", places: Array(visited.prefix(6)))
                                if saved.isEmpty && visited.isEmpty { note("Star a stop or import places from a map to find them here.") }
                            } else if byTime && term.isEmpty {
                                Stepper("Target drive time · \(model.searchMinutes) min", value: $model.searchMinutes, in: 1...240)
                                    .font(.caption)
                                    .task(id: model.searchMinutes) {
                                        do { try await Task.sleep(nanoseconds: 300_000_000) } catch { return }
                                        model.discover()
                                    }
                                group("Closest to a \(model.searchMinutes)-minute drive", places: Array(starter.prefix(3)))
                                if model.discovering { ProgressView("Checking drive times…").controlSize(.small) }
                                if let text = model.discoveryMessage { note(text) }
                            } else if let guide {
                                if endpoint == .from { group("Start in \(guide.name)", places: [guide.departure]) }
                                group("\(guide.name) · Three stops to explore", places: guide.landmarks)
                            } else {
                                let local = matching(model.journal.savedPlaces + recent + starter)
                                searchResults(local)
                                if loading { ProgressView("Searching…").controlSize(.small).padding(6) }
                                if let message { note(message) }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { resultsHeight = $0 }
                    }.frame(height: min(235, max(32, resultsHeight)))
                    if savedOnly {
                        Divider()
                        Button("Import saved places…", systemImage: "square.and.arrow.down") { importing = true }
                            .buttonStyle(.borderless).font(.caption)
                    } else if let guide, endpoint == .to, anchor.point.distance(to: guide.departure.point) > 55_000,
                              model.journal.active == nil, !model.journal.showingArrival {
                        Divider()
                        Button("Start this drive in \(guide.name)", systemImage: "location") { model.chooseOrigin(guide.departure) }
                            .buttonStyle(.borderless).font(.caption)
                    }
                    if let importMessage { note(importMessage) }
                }.padding(12).driveGlass(radius: 15)
            }
        }.frame(width: width)
            .onAppear { typing = expanded }
            .onChange(of: typing) { _, focused in if focused { expanded = true } }
            .onChange(of: expanded) { _, open in
                if open { typing = true } else { typing = false; savedOnly = false; byTime = false; importMessage = nil; online = []; message = nil }
            }
            .onChange(of: query) { _, _ in if !term.isEmpty { byTime = false } }
            .onExitCommand { close() }
            .task(id: "\(expanded)-\(savedOnly)-\(byTime)-\(term)-\(anchor.id)-\(refresh)") { await lookup() }
            .task(id: "\(expanded)-\(endpoint)-\(guide?.id ?? "")-\(anchor.id)-\(savedOnly)-\(byTime)") {
                guideRoads = [:]
                guard expanded, endpoint == .to, !savedOnly, !byTime, let guide,
                      CityGuide.near(anchor.point)?.id == guide.id else { return }
                for stop in guide.landmarks where stop.point.distance(to: anchor.point) > 20 {
                    if model.suggestions.contains(where: { $0.origin.id == anchor.id && $0.destination.id == stop.id }) { continue }
                    if Task.isCancelled { return }
                    let road = try? await MapsService.directions(from: anchor, to: stop)
                    if Task.isCancelled { return }
                    guideRoads[stop.id] = road
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json, UTType(filenameExtension: "geojson") ?? .json]) { result in
                do {
                    let url = try result.get(), access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let places = try PlaceImport.geoJSON(Data(contentsOf: url))
                    let count = model.importPlaces(places)
                    importMessage = places.isEmpty ? "No point features found in this file." : "\(count) new saved places imported."
                    query = ""; savedOnly = true
                } catch where (error as NSError).code == NSUserCancelledError { }
                catch { importMessage = "Choose a GeoJSON FeatureCollection containing places with point coordinates." }
            }
    }
    private func searchResults(_ local: [Place]) -> some View {
        var ids = Set<String>()
        let candidates = term.isEmpty ? online : local + online
        let places = candidates.filter { ids.insert($0.id).inserted }
        return group(foundCity.map { $0 + " · Nearby landmarks" } ?? (term.isEmpty ? "Nearby landmarks" : "Matching places"),
                     places: Array(places.prefix(term.isEmpty || foundCity != nil ? 3 : 5)))
    }
    private func close() { typing = false; expanded = false; endpoint = .to; query = "" }
    private func note(_ text: String) -> some View { Text(text).font(.caption).foregroundStyle(.secondary).padding(.vertical, 5) }
    @ViewBuilder private func group(_ label: String, places: [Place]) -> some View {
        if !places.isEmpty {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
            ForEach(places) { place in
                HStack(spacing: 6) {
                    Button {
                        if endpoint == .from { model.chooseOrigin(place) }
                        else if model.journal.active == nil && !model.journal.showingArrival,
                                let ready = guideRoads[place.id], ready.origin.id == model.origin.id { model.choose(ready) }
                        else { model.selectStop(place) }
                        close()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: place.symbol).frame(width: 32, height: 32)
                                .background(Ink.pale, in: RoundedRectangle(cornerRadius: 8)).foregroundStyle(Ink.forest)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                Text(place.detail.replacingOccurrences(of: (guide?.name ?? "") + " · ", with: "")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if let road = guideRoads[place.id] ?? model.suggestions.first(where: { $0.origin.id == anchor.id && $0.destination.id == place.id }) {
                                Text(driveTime(road)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical, 6).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(endpoint == .to && place.point.distance(to: anchor.point) < 20)
                    let saved = model.journal.savedPlaces.contains { $0.id == place.id }
                    Button { model.toggleSaved(place) } label: { Image(systemName: saved ? "star.fill" : "star").foregroundStyle(saved ? .orange : .secondary) }
                        .buttonStyle(.borderless).accessibilityLabel(saved ? "Unsave \(place.name)" : "Save \(place.name)")
                }
            }
        }
    }
    @MainActor private func lookup() async {
        online = []; message = nil; loading = false; foundCity = nil
        guard expanded, !savedOnly, !byTime, guide == nil else { return }
        let search: String
        switch PlaceLink.resolve(term) {
        case .place(let place): online = [place]; return
        case .unsupported: message = "Paste a full Apple or Google Maps place link, coordinates, or a place name."; return
        case .search(let text): search = text.isEmpty ? "Tourist attractions" : text
        }
        loading = true
        do {
            try await Task.sleep(nanoseconds: 330_000_000)
            var results = try await MapsService.search(search, near: anchor, radius: term.isEmpty ? 28_000 : 70_000)
            if let city = results.first, city.symbol == "building.2", endpoint == .to, !term.isEmpty {
                let picks = try await MapsService.search("Tourist attractions", near: city, radius: 25_000)
                try Task.checkCancellation()
                let nearby = picks.filter { city.point.distance(to: $0.point) < 30_000 }
                if !nearby.isEmpty { results = nearby; foundCity = city.name }
            }
            try Task.checkCancellation()
            online = results.filter { endpoint == .from || $0.point.distance(to: anchor.point) > 20 }
            if online.isEmpty { message = "No online matches. Try a landmark with its city." }
        } catch {
            guard !Task.isCancelled else { return }
            message = "Apple Maps search is unavailable. Try a saved or suggested stop."
        }
        loading = false
    }
}
