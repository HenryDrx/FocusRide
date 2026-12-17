import Foundation

public enum PlaceLink {
    case place(Place), search(String), unsupported

    public static func resolve(_ input: String) -> PlaceLink {
        let term = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let place = coordinates(term) { return .place(place) }
        guard let url = URLComponents(string: term), let host = url.host?.lowercased() else { return .search(term) }
        let q = url.queryItems ?? []
        func value(_ key: String) -> String? { q.first(where: { $0.name == key })?.value }
        if host == "maps.apple.com" {
            let name = value("name") ?? value("q")
            for key in ["coordinate", "ll", "daddr", "q"] {
                if let pair = value(key), let place = coordinates(pair, name: name) { return .place(place) }
            }
            if let text = value("address") ?? value("daddr") ?? name, !text.isEmpty { return .search(text) }
        }
        if host == "google.com" || host.hasSuffix(".google.com") {
            let parts = url.path.components(separatedBy: "/")
            let label = parts.firstIndex(of: "place").flatMap { $0 + 1 < parts.count ? parts[$0 + 1].replacingOccurrences(of: "+", with: " ") : nil }
            let data = url.path.components(separatedBy: "!3d")
            if data.count > 1 {
                let pair = data.last!.components(separatedBy: "!4d")
                if pair.count == 2, let longitude = pair[1].components(separatedBy: "!").first,
                   let place = coordinates("\(pair[0]),\(longitude)", name: label) { return .place(place) }
            }
            if let text = value("destination") ?? value("query") ?? value("q") ?? label, !text.isEmpty {
                return coordinates(text).map { .place($0) } ?? .search(text)
            }
        }
        return .unsupported
    }

    private static func coordinates(_ pair: String, name: String? = nil) -> Place? {
        let values = pair.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard values.count == 2, let lat = Double(values[0]), let lon = Double(values[1]) else { return nil }
        return makePlace(lat: lat, lon: lon, label: name, detail: "Map pin")
    }

    fileprivate static func makePlace(lat: Double, lon: Double, label: String?, detail: String) -> Place? {
        guard (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        let pin = String(format: "%.5f,%.5f", locale: Locale(identifier: "en_US_POSIX"), lat, lon)
        let trimmed = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        return Place(id: pin, name: trimmed.flatMap { $0.isEmpty ? nil : $0 } ?? pin,
                     detail: detail, symbol: "mappin", point: .init(lat: lat, lon: lon))
    }
}

public enum PlaceImport {
    /// Accept Point features, including the Location properties in Saved Places.json.
    public static func geoJSON(_ data: Data) throws -> [Place] {
        guard let file = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              file["type"] as? String == "FeatureCollection", let features = file["features"] as? [[String: Any]]
        else { throw CocoaError(.fileReadCorruptFile) }
        return features.compactMap { feature in
            guard let g = feature["geometry"] as? [String: Any], g["type"] as? String == "Point",
                  let xy = g["coordinates"] as? [Double], xy.count >= 2 else { return nil }
            let props = feature["properties"] as? [String: Any] ?? [:]
            let location = props["Location"] as? [String: Any] ?? [:]
            let name = location["BusinessName"] as? String ?? props["name"] as? String ?? props["Title"] as? String
            let address = location["Address"] as? String
            return PlaceLink.makePlace(lat: xy[1], lon: xy[0], label: name ?? address, detail: address ?? "Imported place")
        }
    }
}
