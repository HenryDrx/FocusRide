import SwiftUI
import MapKit
import RideCore

/// Cache the linework. The clock only changes the car's position.
private final class StretchCache {
    struct Drawing {
        let path: SessionPath
        let fullSize: MKMapSize
        let sessionSize: MKMapSize

        func needsDetail(in size: CGSize, insets: NSEdgeInsets) -> Bool {
            guard path.closeUp != nil else { return false }
            let width = size.width - insets.left - insets.right
            let height = size.height - insets.top - insets.bottom - 32
            let scale = min(width / max(1, fullSize.width), height / max(1, fullSize.height))
            // Keep the car and flag from hiding the whole highlighted path.
            return max(sessionSize.width, sessionSize.height) * scale < 90
        }
    }
    private var key: (String, Double, Double?, UUID?)?
    private var drawing: Drawing?

    func drawing(for route: USRoadTrip, start: Double, end: Double?, review: TripEntry?) -> Drawing {
        let next = (route.info.id, start, end, review?.id)
        if let key, key == next, let drawing { return drawing }
        let path = route.sessionPath(from: start, through: end)
        let result = Drawing(path: path, fullSize: bounds(route.road.points),
                             sessionSize: bounds(path.highlight))
        key = next
        drawing = result
        return result
    }

    private func bounds(_ points: [GeoPoint]) -> MKMapSize {
        points.reduce(MKMapRect.null) { rect, point in
            let p = MKMapPoint(point.coordinate)
            return rect.union(MKMapRect(x: p.x, y: p.y, width: 0, height: 0))
        }.size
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
    let insets: NSEdgeInsets
    let explore: (Place) -> Void
    @State private var cache = StretchCache()

    var body: some View {
        let end = review?.endPosition ?? route.plannedEnd(from: start, target: target, pace: pace)
        let drawing = cache.drawing(for: route, start: start, end: end, review: review)
        let fraction = route.progress(at: position).fraction
        GeometryReader { geo in
            let height = min(195, geo.size.height * 0.26)
            let zoom = !follow && drawing.needsDetail(in: geo.size, insets: insets)
            let fit = zoom ? NSEdgeInsets(top: 76, left: insets.left, bottom: height + 67, right: insets.right) : insets
            RoadMap(origin: route.road.origin, road: route.road, progress: fraction, follow: follow,
                    fitInsets: fit, guide: route.stops.dropFirst().dropLast().map(\.place), selectPlace: explore,
                    focus: true, reviewID: review?.id, sessionPath: drawing.path, hasDetail: zoom)
                .overlay(alignment: .bottomTrailing) {
                    if zoom, let detail = drawing.path.closeUp, let end {
                        closeUp(detail, fraction: fraction, end: end)
                            .frame(width: geo.size.width - insets.left - 85, height: height)
                            .padding(.trailing, 88).padding(.bottom, 40)
                    }
                }
        }
    }

    private func closeUp(_ road: Road, fraction: Double, end: Double) -> some View {
        let from = route.progress(at: start).fraction
        let through = route.progress(at: end).fraction
        let progress = position > end ? nil : max(0, (fraction - from) / max(through - from, 1e-12))
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("This session").font(.system(size: 13, weight: .medium)).foregroundStyle(DriveInk.secondary)
                Text(miles(road.meters)).font(.system(size: 21, weight: .semibold)).foregroundStyle(DriveInk.light)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Rectangle().fill(DriveInk.sun).frame(width: 26, height: 3).padding(.top, 3)
            }.frame(width: 105)
            RoadMap(origin: road.origin, road: road, progress: progress,
                    fitInsets: NSEdgeInsets(top: 30, left: 32, bottom: 31, right: 32),
                    focus: true, reviewID: review?.id, isDetail: true)
                .allowsHitTesting(false)
        }
        .background(DriveInk.night)
        .clipShape(RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.white.opacity(0.22)))
        .shadow(color: .black.opacity(0.22), radius: 14, y: 5)
    }
}
