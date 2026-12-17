import SwiftUI
import MapKit
import RideCore

struct ExploreStop: View {
    let place: Place
    @State private var showMap = false
    @State private var scene: MKLookAroundScene?
    @State private var loading = true
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) { Kicker("Explore your stop"); Text(place.name).font(serif(27)) }
                Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let photo = DiscoveryPhoto.find(place.id), let image = photo.image, !showMap {
                GeometryReader { geo in
                    Image(nsImage: image).resizable().scaledToFit().frame(width: geo.size.width, height: geo.size.height)
                }
                HStack {
                    Text(place.detail).font(.caption)
                    Spacer()
                    Link(photo.credit, destination: photo.source).font(.caption).lineLimit(1)
                    Button("Explore map") { showMap = true }
                }
            } else if let scene {
                LookAroundPreview(initialScene: scene).clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                RoadMap(origin: place, road: nil).clipShape(RoundedRectangle(cornerRadius: 12))
            }
            HStack {
                if loading { ProgressView().controlSize(.small) }
                Text(loading ? "Checking street imagery…" : (scene == nil ? "Street imagery is unavailable for this stop." : "Apple Look Around"))
                    .font(.caption).foregroundStyle(Ink.muted)
                Spacer()
                if showMap && DiscoveryPhoto.find(place.id) != nil { Button("Photograph") { showMap = false } }
                Button("Open in Maps", systemImage: "arrow.up.right.square") { MapsService.item(place).openInMaps() }
            }
        }.padding(20).frame(width: 650, height: 445).background(Ink.paper)
            .task(id: place.id) {
                let request = MKLookAroundSceneRequest(coordinate: place.point.coordinate)
                let result = try? await request.scene
                guard !Task.isCancelled else { return }
                scene = result; loading = false
            }
    }
}

struct Logbook: View {
    @State private var revisit: Place?
    @ObservedObject var model: RideModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Drive logbook").font(serif(38)).tracking(-1)
                HStack(spacing: 12) {
                    stat("Completed drives", "\(model.journal.visits.count)", "flag.checkered")
                    stat("Focus time", clockText(Int(ceil(model.journal.visits.reduce(0) { $0 + $1.focusSeconds }))), "hourglass")
                    stat("Distance traveled", miles(model.journal.visits.reduce(0) { $0 + $1.meters }), "road.lanes")
                }
                if model.journal.visits.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "book.closed").font(.system(size: 32)).foregroundStyle(Ink.forest)
                        Text("Your first stop is ahead").font(serif(25))
                        Text("Finish a focus drive to record your route, distance and focus time.").foregroundStyle(Ink.muted)
                        Button(model.journal.active == nil ? "Plan a drive" : "Return to drive") { model.logbook = false }.buttonStyle(ActionButton())
                    }.frame(maxWidth: .infinity).padding(38).atlasCard()
                } else {
                    Kicker("Arrivals").padding(.top, 8)
                    ForEach(model.journal.visits.reversed()) { visit in
                        AtlasTicket(heading: "Road pass", reference: visit.departed.formatted(date: .abbreviated, time: .omitted)) {
                            HStack(spacing: 15) {
                                ArrivalStamp(visit: visit)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("From " + visit.origin.name).font(.caption).foregroundStyle(Ink.muted)
                                    Text(visit.destination.name).font(serif(23))
                                    Text(visit.departed.formatted(date: .omitted, time: .shortened) + " → " + visit.arrived.formatted(date: .omitted, time: .shortened))
                                        .font(.caption.monospacedDigit())
                                }
                                Spacer()
                                if let trail = visit.trail { RoutePrint(points: trail).frame(width: 64, height: 40) }
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text(miles(visit.meters)).font(.headline)
                                    Text(clockText(Int(ceil(visit.focusSeconds))) + " focused").font(.caption)
                                    Button("Revisit stop", systemImage: "binoculars") { revisit = visit.destination }
                                        .buttonStyle(.borderless).font(.caption)
                                }
                            }
                        }
                    }
                }
            }.padding(27).frame(maxWidth: .infinity, alignment: .leading)
        }.sheet(item: $revisit) { place in ExploreStop(place: place) }
    }
    private func stat(_ name: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(name, systemImage: icon).font(.caption).foregroundStyle(Ink.muted); Text(value).font(serif(29))
        }.frame(maxWidth: .infinity, alignment: .leading).padding(17).atlasCard()
    }
}
