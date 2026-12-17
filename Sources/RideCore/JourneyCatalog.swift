import Foundation

public enum RideKind: String, Codable, CaseIterable {
    case expedition = "Expedition", scenic = "Scenic Drive", endurance = "Endurance"
}

public struct RouteInfo: Codable, Identifiable, Equatable {
    public var id: String
    public var name, region, description: String
    public var mode: RideKind
    public var resource: String?
    public var credit, photoSource, photoLicense: String?
    public var leadsTo: String?
    public static let american = RouteInfo(id: "us-loop-v1", name: "The American circuit", region: "United States",
                                          description: "A cross-country loop from Chicago to the Pacific and back.", mode: .expedition, resource: "USLoopV1")
    public init(id: String, name: String, region: String, description: String, mode: RideKind, resource: String? = nil, leadsTo: String? = nil) {
        self.id = id; self.name = name; self.region = region; self.description = description; self.mode = mode
        self.resource = resource; self.leadsTo = leadsTo
    }
}

public struct SavedJourney: Codable, Equatable {
    public let info: RouteInfo
    public let road: Road
    public init(road: Road, leadsTo: String? = nil) {
        self.road = road
        info = RouteInfo(id: UUID().uuidString, name: road.destination.name,
                         region: road.origin.name + " → " + road.destination.name,
                         description: leadsTo == nil ? "Custom scenic drive" : "Approach drive",
                         mode: leadsTo == nil ? .scenic : .expedition, leadsTo: leadsTo)
    }
}

public enum JourneyCatalog {
    public static func asset(_ name: String, extension suffix: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: suffix) { return url }
        guard Bundle.main.bundleURL.pathExtension != "app" else { return nil }
        return Bundle.module.url(forResource: name, withExtension: suffix)
    }
    public static func load() throws -> [USRoadTrip] {
        guard let url = asset("Journeys", extension: "json") else { throw CocoaError(.fileNoSuchFile) }
        let infos = try JSONDecoder().decode([RouteInfo].self, from: Data(contentsOf: url))
        return try (infos + [.american]).map { info in
            guard let resource = info.resource else { throw CocoaError(.fileReadCorruptFile) }
            return try USRoadTrip(info: info, legs: RoadAtlas(resource: resource).roads)
        }
    }
}
