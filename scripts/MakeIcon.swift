// From the repository root on macOS run `swift scripts/MakeIcon.swift`.
// The drawing is in a top-left 1024-unit grid. Render each optical size
// directly, so the small lamps, window and wheel gaps stay distinguishable.
import Foundation
import CoreGraphics
import ImageIO

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
           cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func polygon(_ vertices: [(CGFloat, CGFloat)]) -> CGPath {
    let path = CGMutablePath()
    path.addLines(between: vertices.map { CGPoint(x: $0.0, y: $0.1) })
    path.closeSubpath()
    return path
}

func draw(_ c: CGContext, pixels: Int) {
    let unit = CGFloat(pixels) / 1024
    c.translateBy(x: 0, y: CGFloat(pixels))
    c.scaleBy(x: unit, y: -unit)
    let small = pixels <= 32
    let detailed = pixels >= 128
    func fill(_ path: CGPath, _ ink: CGColor) {
        c.addPath(path)
        c.setFillColor(ink)
        c.fillPath()
    }
    func shade(_ path: CGPath, _ top: CGFloat, _ bottom: CGFloat, _ inks: CGColor...) {
        c.saveGState()
        c.addPath(path)
        c.clip()
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                  colors: inks as CFArray, locations: nil)!
        c.drawLinearGradient(gradient, start: CGPoint(x: 512, y: top), end: CGPoint(x: 512, y: bottom),
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
    }
    func glow(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, ink: CGColor) {
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.scaleBy(x: width, y: height)
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                  colors: [ink, ink.copy(alpha: 0)!] as CFArray, locations: nil)!
        c.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
        c.restoreGState()
    }
    func bothSides(_ drawLeft: () -> Void) {
        drawLeft()
        c.saveGState()
        c.translateBy(x: 1024, y: 0)
        c.scaleBy(x: -1, y: 1)
        drawLeft()
        c.restoreGState()
    }

    let tile = small ? box(64, 64, 896, 896, 205) : box(100, 100, 824, 824, 186)
    if !small {
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -10 * unit), blur: 20 * unit, color: color(0x010A20, 0.32))
        fill(tile, color(0x0B1933))
        c.restoreGState()
    }
    c.addPath(tile)
    c.clip()
    shade(tile, 100, 924, color(0x081632), color(0x183860), color(0x426592), color(0x122948), color(0x08152C))

    // A vanishing point behind the rear axle and a quiet strip of reflected light.
    if !small {
        glow(x: 512, y: 510, width: 575, height: 180, ink: color(0xFFBA78, 0.62))
        shade(box(86, 525, 852, 410, 0), 525, 924, color(0x20375B), color(0x081730))
        shade(polygon([(410, 525), (614, 525), (1010, 926), (14, 926)]), 525, 924,
              color(0x101C38), color(0x284366), color(0x1A304F))
        bothSides {
            glow(x: 315, y: 703, width: 139, height: 220, ink: color(0xF9914C, 0.28))
            shade(polygon([(398, 525), (407, 525), (127, 924), (64, 924)]), 540, 924,
                  color(0x7395BB, 0.18), color(0x89B5E5, 0.56))
        }
        shade(polygon([(502, 760), (522, 760), (541, 866), (483, 866)]), 760, 866,
              color(0xFFF0C9, 0.3), color(0xFFE1A4, 0.93))
        let shadow = CGPath(ellipseIn: CGRect(x: 222, y: 675, width: 580, height: 54), transform: nil)
        c.saveGState()
        c.setShadow(offset: .zero, blur: 28 * unit, color: color(0x010616, 0.94))
        fill(shadow, color(0x030D22, 0.8))
        c.restoreGState()
        if detailed {
            c.addPath(tile)
            c.setStrokeColor(color(0xB4DCFF, 0.28))
            c.setLineWidth(7)
            c.strokePath()
        }
    }

    // Increase the optical size for the Dock at its smallest settings.
    if small {
        c.translateBy(x: 512, y: 512)
        c.scaleBy(x: 1.18, y: 1.18)
        c.translateBy(x: -512, y: -488)
    }
    bothSides {
        if detailed {
            fill(box(213, 436, 78, 24, 12), color(0x172238))
            shade(box(187, 407, 87, 44, 22), 407, 451, color(0xFFF7DB), color(0xC6AF8C))
        }
        shade(box(245, 588, 102, 132, 26), 590, 720, color(0x030B1A), color(0x0C1220))
    }

    // The roof, shoulders and deep rear valance form one continuous body.
    let shell = CGMutablePath()
    shell.move(to: CGPoint(x: 512, y: 263))
    shell.addCurve(to: CGPoint(x: 332, y: 302), control1: CGPoint(x: 386, y: 263), control2: CGPoint(x: 356, y: 272))
    shell.addCurve(to: CGPoint(x: 265, y: 432), control1: CGPoint(x: 301, y: 344), control2: CGPoint(x: 286, y: 396))
    shell.addCurve(to: CGPoint(x: 216, y: 534), control1: CGPoint(x: 232, y: 466), control2: CGPoint(x: 216, y: 476))
    shell.addLine(to: CGPoint(x: 216, y: 593))
    shell.addCurve(to: CGPoint(x: 303, y: 673), control1: CGPoint(x: 216, y: 649), control2: CGPoint(x: 245, y: 673))
    shell.addLine(to: CGPoint(x: 721, y: 673))
    shell.addCurve(to: CGPoint(x: 808, y: 593), control1: CGPoint(x: 779, y: 673), control2: CGPoint(x: 808, y: 649))
    shell.addLine(to: CGPoint(x: 808, y: 534))
    shell.addCurve(to: CGPoint(x: 759, y: 432), control1: CGPoint(x: 808, y: 476), control2: CGPoint(x: 792, y: 466))
    shell.addCurve(to: CGPoint(x: 692, y: 302), control1: CGPoint(x: 738, y: 396), control2: CGPoint(x: 723, y: 344))
    shell.addCurve(to: CGPoint(x: 512, y: 263), control1: CGPoint(x: 668, y: 272), control2: CGPoint(x: 638, y: 263))
    shell.closeSubpath()
    shade(shell, 263, 674, color(0xFFFDF2), color(0xF8E9CB), color(0xFFF8E6), color(0xE3CEAB))

    if detailed {
        c.saveGState()
        c.addPath(shell)
        c.clip()
        bothSides {
            glow(x: 204, y: 557, width: 70, height: 165, ink: color(0xBB865C, 0.56))
        }
        shade(box(210, 440, 604, 28, 14), 440, 468, color(0xC89963, 0), color(0xB88F59, 0.19))
        shade(box(210, 468, 604, 66, 3), 468, 534, color(0xFFFDF3), color(0xFFF5E2, 0))
        shade(box(210, 596, 604, 80, 4), 596, 676, color(0xFFFAEC), color(0xB69673))
        c.addPath(shell)
        c.setStrokeColor(color(0xFFFFFB, 0.62))
        c.setLineWidth(8)
        c.strokePath()
        c.restoreGState()
    }

    let glass = CGMutablePath()
    glass.move(to: CGPoint(x: 512, y: 308))
    glass.addCurve(to: CGPoint(x: 365, y: 335), control1: CGPoint(x: 418, y: 308), control2: CGPoint(x: 380, y: 314))
    glass.addLine(to: CGPoint(x: 326, y: 408))
    glass.addQuadCurve(to: CGPoint(x: 342, y: 429), control: CGPoint(x: 316, y: 429))
    glass.addLine(to: CGPoint(x: 682, y: 429))
    glass.addQuadCurve(to: CGPoint(x: 698, y: 408), control: CGPoint(x: 708, y: 429))
    glass.addLine(to: CGPoint(x: 659, y: 335))
    glass.addCurve(to: CGPoint(x: 512, y: 308), control1: CGPoint(x: 644, y: 314), control2: CGPoint(x: 606, y: 308))
    glass.closeSubpath()
    shade(glass, 300, 429, color(0x3D6086), color(0x183257), color(0x08162D))
    if detailed {
        c.saveGState()
        c.addPath(glass)
        c.clip()
        shade(polygon([(288, 310), (509, 310), (398, 430), (282, 430)]), 310, 430,
              color(0xCBE7FF, 0.29), color(0x9BCBFD, 0.05))
        c.addPath(glass)
        c.setStrokeColor(color(0x07162D, 0.78))
        c.setLineWidth(12)
        c.strokePath()
        c.restoreGState()
        fill(box(453, 319, 118, 9, 4.5), color(0xFEA037))
        fill(box(464, 320, 96, 4, 2), color(0xFFEBA9))
    }
    if !small {
        shade(box(328, 638, 368, 42, 21), 638, 680, color(0x172738), color(0x080F1D))
        shade(box(451, 531, 122, 44, 10), 531, 575, color(0xBB976A), color(0xFFFAEA))
        fill(box(457, 538, 110, 31, 7), color(0x293445))
        if detailed {
            for x in stride(from: 473, through: 539, by: 22) {
                fill(box(CGFloat(x), 550, 12, 6, 3), color(0xFFF0C5, 0.9))
            }
        }
    }

    // Rounded dark sockets keep the lamps distinct against the cream paint.
    bothSides {
        if small {
            fill(box(234, 473, 169, 113, 48), color(0x6D2A0D))
            fill(box(249, 489, 139, 81, 35), color(0xFF8E05))
        } else {
            glow(x: 310, y: 528, width: 108, height: 67, ink: color(0xED5D00, 0.63))
            shade(box(245, 485, 153, 84, 42), 485, 569, color(0x261C1C), color(0x532B12))
            shade(box(257, 497, 129, 60, 30), 497, 557, color(0xFFB31D), color(0xFF6800))
            if detailed {
                shade(box(269, 508, 105, 35, 18), 508, 543, color(0xFFF4B4), color(0xFFBE26))
            }
        }
    }
}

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
        precondition(CGImageDestinationFinalize(writer))
    }
}
let convert = Process()
convert.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
convert.arguments = ["-c", "icns", set.path, "-o", "scripts/FocusRide.icns"]
try convert.run()
convert.waitUntilExit()
if convert.terminationStatus != 0 { throw CocoaError(.fileWriteUnknown) }
