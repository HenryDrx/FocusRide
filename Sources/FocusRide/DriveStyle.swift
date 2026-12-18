import SwiftUI
import RideCore

/// Shared by Free drive and the night map.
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

enum BendMark {
    static let template = draw(side: 18)
    static let image = Image(nsImage: template).renderingMode(.template)
    static let wordmark = Image(nsImage: draw(side: 22)).renderingMode(.template)

    private static func draw(side: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            AtlasEmblem.draw(in: context, side: side, ink: NSColor.black.cgColor, landmark: NSColor.black.cgColor)
            return true
        }
        image.isTemplate = true
        return image
    }
}

struct DriveWordmark: View {
    var color = AtlasInk.paper

    var body: some View {
        HStack(spacing: 8) {
            BendMark.wordmark
            Text("FocusRide").font(.system(size: 17, weight: .semibold)).tracking(-0.4)
        }
        .foregroundStyle(color)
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
