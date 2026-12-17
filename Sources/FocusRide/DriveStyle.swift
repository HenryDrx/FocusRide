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

struct DriveWordmark: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "steeringwheel").font(.system(size: 22, weight: .medium))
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
