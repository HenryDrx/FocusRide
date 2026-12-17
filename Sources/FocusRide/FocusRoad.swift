import SwiftUI
import RideCore

/// The visible line only changes when planning or editing a timer. Don't
/// re-slice thousands of route points as the car moves along that line.
private final class StretchCache {
    private var key: (String, Double, Double?, Double, UUID?)?
    private var segment: Road?

    func road(for route: USRoadTrip, start: Double, target: Double?, pace: Double, review: TripEntry?) -> Road? {
        let next = (route.info.id, start, target, pace, review?.id)
        if let key, key == next { return segment }
        key = next
        if let review { segment = route.drivenStretch(for: review) }
        else { segment = route.focusStretch(from: start, target: target, pace: pace) }
        return segment
    }
}

struct FocusRoad: View {
    let route: USRoadTrip
    let start: Double
    let position: Double
    let target: Double?
    let pace: Double
    let review: TripEntry?
    let follow: Bool
    let explore: (Place) -> Void
    @State private var cache = StretchCache()

    var body: some View {
        let segment = cache.road(for: route, start: start, target: target, pace: pace, review: review)
        let fraction = route.progress(at: position).fraction
        if let review {
            map(segment, progress: 1, from: review.startPosition, to: review.endPosition)
        } else if let segment, position <= start + segment.drivingSeconds {
            let origin = route.progress(at: start).fraction
            let end = route.progress(at: start + segment.drivingSeconds).fraction
            let relative = (fraction - origin) / max(0.0000001, end - origin)
            map(segment, progress: relative, from: start, to: start + segment.drivingSeconds)
        } else {
            map(route.road, progress: fraction, from: 0, to: route.road.drivingSeconds)
        }
    }

    private func map(_ road: Road?, progress: Double, from: Double, to: Double) -> some View {
        RoadMap(origin: road?.origin ?? route.parkingSpot(at: to), road: road, progress: progress, follow: follow,
                fitInsets: .init(top: 97, left: 92, bottom: 228, right: 92),
                guide: review == nil ? route.stops.filter { $0.seconds > from && $0.seconds < to }.map(\.place) :
                    route.passed(from: from, through: to).filter { $0.id != road?.destination.id },
                selectPlace: explore, focus: true, reviewID: review?.id)
    }
}
