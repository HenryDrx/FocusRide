// From the repository root on macOS
// swiftc Sources/FocusRide/AtlasEmblem.swift scripts/MakeIcon.swift -o .build/MakeIcon
// .build/MakeIcon
import Foundation
import CoreGraphics
import ImageIO

@main
enum MakeIcon {
    static func main() throws {
        let files = FileManager.default
        let scratch = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let set = scratch.appendingPathComponent("FocusRide.iconset")
        try files.createDirectory(at: set, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: scratch) }
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let pixels = points * scale
                let suffix = scale == 2 ? "@2x" : ""
                let path = set.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
                let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                draw(context, pixels: pixels)
                let writer = CGImageDestinationCreateWithURL(path as CFURL, "public.png" as CFString, 1, nil)!
                CGImageDestinationAddImage(writer, context.makeImage()!, nil)
                if !CGImageDestinationFinalize(writer) { throw CocoaError(.fileWriteUnknown) }
            }
        }
        let convert = Process()
        convert.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        convert.arguments = ["-c", "icns", set.path, "-o", "scripts/FocusRide.icns"]
        try convert.run()
        convert.waitUntilExit()
        if convert.terminationStatus != 0 { throw CocoaError(.fileWriteUnknown) }
    }

    static func draw(_ context: CGContext, pixels: Int) {
        let edge = CGFloat(pixels)
        // Give the 16 pt tile a whole-pixel inset and a little more ink.
        let inset = pixels <= 32 ? edge / 16 : (edge * 100 / 1024).rounded()
        let side = edge - 2 * inset
        context.translateBy(x: inset, y: edge - inset)
        context.scaleBy(x: 1, y: -1)
        let tile = CGPath(roundedRect: CGRect(x: 0, y: 0, width: side, height: side),
                          cornerWidth: side * 0.225, cornerHeight: side * 0.225, transform: nil)
        context.addPath(tile)
        context.clip()
        context.setFillColor(CGColor(srgbRed: 0.065, green: 0.235, blue: 0.29, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        AtlasEmblem.draw(in: context, side: side,
                         ink: CGColor(srgbRed: 0.99, green: 0.942, blue: 0.817, alpha: 1),
                         landmark: CGColor(srgbRed: 0.945, green: 0.305, blue: 0.18, alpha: 1))
    }
}
