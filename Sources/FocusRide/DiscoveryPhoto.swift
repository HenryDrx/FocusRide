import RideCore
import SwiftUI

struct DiscoveryPhoto: Decodable {
    let file, credit: String
    let source: URL
    private static let library: [String: DiscoveryPhoto] = {
        guard let url = JourneyCatalog.asset("Postcards", extension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: DiscoveryPhoto].self, from: data)) ?? [:]
    }()
    static func find(_ placeID: String) -> DiscoveryPhoto? {
        library[placeID == "route66-Willis Tower" ? "willis" : placeID]
    }
    var image: NSImage? {
        JourneyCatalog.asset(file, extension: "jpg").flatMap(NSImage.init(contentsOf:))
    }
}
