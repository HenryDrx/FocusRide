import Foundation

public struct CityGuide: Identifiable {
    public let id: String
    public let name: String
    public let aliases: [String]
    public let departure: Place
    public let landmarks: [Place]

    private typealias Landmark = (String, String, String, Double, Double)
    private init(_ id: String, _ name: String, _ aliases: [String], _ center: Landmark, _ picks: [Landmark]) {
        self.id = id; self.name = name; self.aliases = aliases
        func place(_ p: Landmark) -> Place {
            Place(id: p.0, name: p.1, detail: name + " · " + p.2, symbol: "mappin.circle",
                  point: .init(lat: p.3, lon: p.4))
        }
        departure = place(center); landmarks = picks.map(place)
    }

    public static let all = [
        CityGuide("chicago", "Chicago & North Shore", ["chicago", "evanston", "chicago il", "north shore"],
                  ("evanston", "Downtown Evanston", "Benson Avenue", 42.047796, -87.683419), [
            ("conservatory", "Lincoln Park Conservatory", "A glasshouse near the lake", 41.924594, -87.635167),
            ("temple", "Bahá’í House of Worship", "Wilmette’s lakeside temple", 42.074557, -87.683097),
            ("garden", "Chicago Botanic Garden", "Gardens and walking paths", 42.152478, -87.784403)]),
        CityGuide("dc", "Washington, DC", ["dc", "washington dc", "district of columbia", "washington district of columbia"],
                  ("dc-union", "Washington Union Station", "Columbus Circle", 38.8973, -77.0063), [
            ("dc-capitol", "U.S. Capitol", "Capitol Hill · architecture", 38.8899, -77.0091),
            ("dc-monument", "Washington Monument", "National Mall · monument", 38.8895, -77.0353),
            ("dc-whitehouse", "White House", "Pennsylvania Avenue · history", 38.8977, -77.0365)]),
        CityGuide("nyc", "New York City", ["nyc", "new york", "new york city", "manhattan"],
                  ("ny-penn", "Penn Station", "Midtown Manhattan", 40.7506, -73.9935), [
            ("ny-grandcentral", "Grand Central Terminal", "Midtown · architecture", 40.7527, -73.9772),
            ("ny-met", "The Metropolitan Museum of Art", "Fifth Avenue · art", 40.7794, -73.9632),
            ("ny-battery", "The Battery", "Lower Manhattan · harbor views", 40.7033, -74.0170)]),
        CityGuide("sf", "San Francisco", ["sf", "san francisco", "san francisco ca"],
                  ("sf-union", "Union Square", "Downtown", 37.7881, -122.4075), [
            ("sf-ferry", "Ferry Building", "Embarcadero · waterfront", 37.7955, -122.3937),
            ("sf-palace", "Palace of Fine Arts", "Marina District · architecture", 37.8029, -122.4481),
            ("sf-fort", "Fort Point", "Golden Gate · bridge views", 37.8106, -122.4770)]),
        CityGuide("london", "London", ["london", "london uk", "london england"],
                  ("lon-waterloo", "Waterloo Station", "South Bank", 51.5032, -0.1137), [
            ("lon-tower", "Tower Bridge", "River Thames · bridge", 51.5055, -0.0754),
            ("lon-museum", "British Museum", "Bloomsbury · history", 51.5194, -0.1270),
            ("lon-palace", "Buckingham Palace", "Westminster · royal residence", 51.5014, -0.1419)])
    ]

    private static func normalized(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
    public static func named(_ text: String) -> Self? {
        let key = normalized(text)
        guard !key.isEmpty else { return nil }
        return all.first { ([$0.name] + $0.aliases).contains { normalized($0) == key } }
    }
    public static func near(_ point: GeoPoint) -> Self? {
        all.filter { $0.departure.point.distance(to: point) < 46_000 }
            .min { $0.departure.point.distance(to: point) < $1.departure.point.distance(to: point) }
    }
}
