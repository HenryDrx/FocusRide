import Foundation
import MapKit
import RideCore

enum RoadConditions {
    @MainActor static func eta(from point: GeoPoint, to destination: Place) async throws -> Double {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: point.coordinate))
        request.destination = MapsService.item(destination)
        request.transportType = .automobile
        request.departureDate = Date()
        let operation = MKDirections(request: request)
        return try await withTaskCancellationHandler {
            try await operation.calculateETA().expectedTravelTime
        } onCancel: { Task { @MainActor in operation.cancel() } }
    }

    static func weather(at point: GeoPoint) async throws -> String { try await environment(at: point).weather }

    static func environment(at point: GeoPoint) async throws -> (weather: String, zone: TimeZone?) {
        var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        url.queryItems = [.init(name: "latitude", value: String(point.lat)), .init(name: "longitude", value: String(point.lon)),
                          .init(name: "current", value: "temperature_2m,weather_code"), .init(name: "timezone", value: "auto")]
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url.url!, timeoutInterval: 12))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        struct Forecast: Decodable {
            struct Current: Decodable { let temperature_2m: Double; let weather_code: Int }
            let timezone: String?
            let current: Current
        }
        let forecast = try JSONDecoder().decode(Forecast.self, from: data)
        let current = forecast.current
        let label: String
        switch current.weather_code {
        case 0: label = "Clear"
        case 1...3: label = "Clouds"
        case 45,48: label = "Fog"
        case 51...57: label = "Drizzle"
        case 61...67,80...82: label = "Rain"
        case 71...77,85,86: label = "Snow"
        case 95...99: label = "Thunderstorms"
        default: label = "Weather"
        }
        let temp = Measurement(value: current.temperature_2m, unit: UnitTemperature.celsius)
        let summary = label + " · " + temp.formatted(.measurement(width: .abbreviated, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))))
        return (summary, forecast.timezone.flatMap(TimeZone.init(identifier:)))
    }
}
