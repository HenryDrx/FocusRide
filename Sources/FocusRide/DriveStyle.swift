import SwiftUI
import RideCore

/// Shared by the overlook, the ignition and the night map.
enum DriveInk {
    static let night = Color(red: 0.038, green: 0.085, blue: 0.145)
    static let light = Color(red: 0.985, green: 0.985, blue: 0.97)
    static let sun = Color(red: 1, green: 0.745, blue: 0.54)
    static let route = NSColor(srgbRed: 0.99, green: 0.69, blue: 0.45, alpha: 1)
    static let secondary = Color.white.opacity(0.82)
}

/// Position the controls and the fitted map from the same measurements.
struct DriveLayout {
    let size: CGSize
    var inset: CGFloat { min(110, max(38, size.width * 0.063)) }
    var column: CGFloat { min(364, max(276, size.width * 0.33)) }
    var compact: Bool { size.height < 625 || size.width < 860 }
    var mapInsets: NSEdgeInsets {
        NSEdgeInsets(top: 143, left: inset + column + 42, bottom: 104, right: max(85, size.width * 0.09))
    }
    var shadeWidth: CGFloat { min(size.width, inset + column + 65) }
}

struct Overlook: View {
    private static let artwork = JourneyCatalog.asset("Overlook", extension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            // Keep the axle and horizon in frame when the window is resized.
            let w = max(size.width, min(size.height * 1.5, size.width * 1.05))
            let h = w / 1.5
            let y = (size.height - h) * (h > size.height ? 0.60 : 0.40)
            ZStack {
                DriveInk.night
                if let artwork = Self.artwork {
                    Image(nsImage: artwork).resizable()
                        .frame(width: w, height: h)
                        .mask {
                            if h < size.height {
                                LinearGradient(stops: [.init(color: .clear, location: 0),
                                                       .init(color: .black, location: 0.14),
                                                       .init(color: .black, location: 0.87),
                                                       .init(color: .clear, location: 1)],
                                               startPoint: .top, endPoint: .bottom)
                            } else { Color.black }
                        }
                        .position(x: size.width - w / 2 + (w - size.width) * 0.15, y: y + h / 2)
                }
                LinearGradient(stops: [.init(color: DriveInk.night.opacity(0.78), location: 0),
                                       .init(color: DriveInk.night.opacity(0.54), location: 0.29),
                                       .init(color: .clear, location: 0.56)],
                               startPoint: .leading, endPoint: .trailing)
                LinearGradient(stops: [.init(color: DriveInk.night.opacity(0.18), location: 0),
                                       .init(color: .clear, location: 0.23),
                                       .init(color: .clear, location: 0.73),
                                       .init(color: DriveInk.night.opacity(0.65), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }.frame(width: size.width, height: size.height).clipped()
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

// A template at menu-bar scale. The glass and twin lamps are cutouts so
// the same silhouette works against both light and dark materials.
enum CarMark {
    static let template = draw(side: 18)
    static let image = Image(nsImage: template).renderingMode(.template)
    static let wordmark = Image(nsImage: draw(side: 25)).renderingMode(.template)

    private static func draw(side: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            let car = NSBezierPath()
            car.move(to: .init(x: 1, y: 9))
            car.curve(to: .init(x: 2.5, y: 7), controlPoint1: .init(x: 1, y: 8), controlPoint2: .init(x: 1.5, y: 7.5))
            car.line(to: .init(x: 4, y: 4))
            car.curve(to: .init(x: 14, y: 4), controlPoint1: .init(x: 5, y: 2), controlPoint2: .init(x: 13, y: 2))
            car.line(to: .init(x: 15.5, y: 7))
            car.curve(to: .init(x: 17, y: 9), controlPoint1: .init(x: 16.5, y: 7.5), controlPoint2: .init(x: 17, y: 8))
            car.line(to: .init(x: 17, y: 14))
            car.curve(to: .init(x: 15.5, y: 15.5), controlPoint1: .init(x: 17, y: 15), controlPoint2: .init(x: 16.5, y: 15.5))
            car.line(to: .init(x: 14, y: 15.5))
            car.line(to: .init(x: 13, y: 14))
            car.line(to: .init(x: 5, y: 14))
            car.line(to: .init(x: 4, y: 15.5))
            car.line(to: .init(x: 2.5, y: 15.5))
            car.curve(to: .init(x: 1, y: 14), controlPoint1: .init(x: 1.5, y: 15.5), controlPoint2: .init(x: 1, y: 15))
            car.close()
            car.move(to: .init(x: 4.5, y: 7))
            car.line(to: .init(x: 5.5, y: 5))
            car.curve(to: .init(x: 12.5, y: 5), controlPoint1: .init(x: 6, y: 4), controlPoint2: .init(x: 12, y: 4))
            car.line(to: .init(x: 13.5, y: 7))
            car.close()
            for x in [2.5, 11.5] {
                car.appendRoundedRect(NSRect(x: x, y: 9, width: 4, height: 2), xRadius: 1, yRadius: 1)
            }
            car.transform(using: AffineTransform(scale: side / 18))
            car.windingRule = .evenOdd
            NSColor.black.setFill()
            car.fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}

struct DriveWordmark: View {
    var body: some View {
        HStack(spacing: 12) {
            CarMark.wordmark
            Text("FocusRide")
                .font(.system(size: 24, weight: .bold))
                .tracking(0.15)
        }
        .foregroundStyle(DriveInk.light)
        .accessibilityElement(children: .ignore).accessibilityLabel("FocusRide")
    }
}

extension View {
    func driveMapStyle(_ layout: DriveLayout) -> some View {
        self
            .environment(\.colorScheme, .dark)
            .overlay(alignment: .leading) {
                LinearGradient(stops: [.init(color: DriveInk.night, location: 0),
                                       .init(color: DriveInk.night.opacity(0.91), location: 0.51),
                                       .init(color: DriveInk.night.opacity(0.66), location: 0.68),
                                       .init(color: .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: layout.shadeWidth)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.90),
                                                 .init(color: .clear, location: 0.97)],
                                         startPoint: .top, endPoint: .bottom))
                    .allowsHitTesting(false)
            }
    }

    func driveGlass(radius: CGFloat = 24) -> some View {
        background(DriveInk.night.opacity(0.77), in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(.white.opacity(0.17), lineWidth: 0.8))
    }
}

struct FocusButton: ButtonStyle {
    var secondary = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .lineLimit(1).padding(.horizontal, 28).frame(height: 51)
            .foregroundStyle(secondary ? DriveInk.light : DriveInk.night)
            .background(secondary ? .white.opacity(0.09) : DriveInk.light, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(secondary ? 0.3 : 0)))
            .contentShape(Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.68 : 1) : 0.4)
    }
}
