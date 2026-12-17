import SwiftUI
import RideCore

struct AtlasTicket<Content: View>: View {
    let heading: String
    let reference: String
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(heading.uppercased(), systemImage: "road.lanes")
                Spacer()
                Text(reference)
            }.font(.system(size: 10, weight: .bold, design: .monospaced)).tracking(1.3).foregroundStyle(Ink.forest)
            Path { path in path.move(to: .zero); path.addLine(to: CGPoint(x: 1500, y: 0)) }
                .stroke(Ink.muted.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3,4])).frame(height: 1).clipped()
            content()
        }.padding(.horizontal, 20).padding(.vertical, 12)
            .background(Color(red: 0.99, green: 0.975, blue: 0.93), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Ink.forest.opacity(0.22)))
            .shadow(color: .black.opacity(0.14), radius: 9, y: 3)
    }
}

struct AtlasReading: View {
    let title: String, value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Kicker(title)
            Text(value).font(.system(size: 22, weight: .medium, design: .rounded)).monospacedDigit()
        }.accessibilityElement(children: .combine)
    }
}

struct ArrivalStamp: View {
    let visit: Arrival
    var body: some View {
        VStack(spacing: 3) {
            Text("ARRIVED").font(.system(size: 9, weight: .black, design: .monospaced)).tracking(1)
            Image(systemName: visit.destination.symbol).font(.system(size: 18))
            Text(visit.arrived.formatted(.dateTime.month(.abbreviated).day())).font(.caption2.monospaced()).textCase(.uppercase)
        }.frame(width: 68,height: 68).foregroundStyle(Ink.clay)
            .overlay(Circle().strokeBorder(Ink.clay, style: StrokeStyle(lineWidth: 2, dash: [4,2])))
            .overlay(Circle().inset(by: 4).strokeBorder(Ink.clay.opacity(0.6)))
            .rotationEffect(.degrees(-8)).accessibilityHidden(true)
    }
}


/// A small printed route outline for the completed ticket; unwrap longitudes at the date line.
struct RoutePrint: View {
    let points: [GeoPoint]
    var body: some View {
        Canvas { context, size in
            guard let first = points.first, points.count > 1 else { return }
            let aspect = cos(first.lat * .pi / 180)
            let projected = points.map { point -> CGPoint in
                let delta = (point.lon - first.lon + 540).truncatingRemainder(dividingBy: 360) - 180
                return CGPoint(x: delta * aspect, y: first.lat - point.lat)
            }
            let xs = projected.map(\.x), ys = projected.map(\.y)
            let minX = xs.min()!, minY = ys.min()!
            let width = xs.max()! - minX, height = ys.max()! - minY
            let scale = min((size.width - 8) / max(width, 0.000001), (size.height - 8) / max(height, 0.000001))
            let pathPoints = projected.map { CGPoint(x: ($0.x - minX) * scale + (size.width - width * scale) / 2,
                                                     y: ($0.y - minY) * scale + (size.height - height * scale) / 2) }
            var line = Path()
            line.addLines(pathPoints)
            context.stroke(line, with: .color(Ink.forest), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
            for point in [pathPoints[0], pathPoints[pathPoints.count - 1]] {
                context.fill(Path(ellipseIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)), with: .color(Ink.clay))
            }
        }.accessibilityHidden(true)
    }
}
