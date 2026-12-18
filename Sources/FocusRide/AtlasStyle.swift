import SwiftUI
import RideCore

/// Inks shared by the paper controls and their night-time counterparts.
enum AtlasInk {
    static let paper = Color(red: 245/255, green: 242/255, blue: 233/255)
    static let ink = Color(red: 32/255, green: 46/255, blue: 51/255)
    static let cypress = Color(red: 48/255, green: 77/255, blue: 67/255)
    static let ocean = Color(red: 85/255, green: 125/255, blue: 137/255)
    static let vermilion = Color(red: 184/255, green: 68/255, blue: 48/255)
    static let muted = Color(red: 79/255, green: 99/255, blue: 101/255)
    static let petrol = Color(red: 17/255, green: 47/255, blue: 56/255)
    static let mist = Color(red: 193/255, green: 210/255, blue: 207/255)
}

struct AtlasLayout {
    let size: CGSize
    var panel: CGFloat { (size.width * 0.42).rounded() }
    var compact: Bool { size.height < 635 }
    var narrow: Bool { panel < 376 }
    var inset: CGFloat { max((panel - 432) / 2, (panel * (narrow ? 0.083 : 0.104)).rounded()) }
    var column: CGFloat { panel - 2 * inset }
    var top: CGFloat { compact ? 34 : min(58, (size.height * 0.062).rounded()) }
    var bottom: CGFloat { compact ? 22 : min(68, (size.height * 0.07).rounded()) }
    var mapInsets: NSEdgeInsets { NSEdgeInsets(top: 86, left: 48, bottom: 80, right: 56) }
}

/// Only the visible prints are decoded. There is no tint on the illustration.
struct AtlasPrint: View {
    let route: RouteInfo

    private static let images: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 3
        return cache
    }()

    private var artwork: NSImage? {
        let stem = route.id.components(separatedBy: "-v").first
        for key in [route.resource, stem, "pch"].compactMap({ $0 }) {
            if let image = Self.images.object(forKey: key as NSString) { return image }
            if let url = JourneyCatalog.asset("Atlas-" + key, extension: "png"),
               let image = NSImage(contentsOf: url) {
                Self.images.setObject(image, forKey: key as NSString)
                return image
            }
        }
        return nil
    }

    var body: some View {
        GeometryReader { geometry in
            if let art = artwork {
                let size = geometry.size
                let scale = max(size.width / art.size.width, size.height / art.size.height)
                let width = art.size.width * scale, height = art.size.height * scale
                Image(nsImage: art).resizable().interpolation(.high)
                    .frame(width: width, height: height)
                    .offset(x: (size.width - width) * 0.64, y: (size.height - height) * 0.63)
            }
        }.clipped().background(AtlasInk.ocean)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct AtlasButton: ButtonStyle {
    var inverse = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .lineLimit(1).minimumScaleFactor(0.88)
            .frame(maxWidth: .infinity, minHeight: 46)
            .foregroundStyle(inverse ? AtlasInk.petrol : AtlasInk.paper)
            .background(inverse ? AtlasInk.paper : AtlasInk.cypress, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
            .opacity(enabled ? (configuration.isPressed ? 0.76 : 1) : 0.48)
    }
}
