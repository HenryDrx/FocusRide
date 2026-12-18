import Foundation
import CoreGraphics

/// Art direction in each original 1145 × 1374 print, with y increasing down.
/// The cut line includes the contact shadow. Its local origin keeps the outline
/// readable. The path uses the point between the tires in print coordinates.
struct RoadScene {
    enum Detail { case sea, lake, mist, blossom, spray, light, grain, night }
    let outline: [CGPoint]
    let roadSlope: CGFloat
    let pavingOffset: CGPoint?
    let start, turnIn, turnOut, end: CGPoint
    let farScale, bank: CGFloat
    let detail: Detail
    let region: CGRect

    init(_ x: CGFloat, _ y: CGFloat, _ slope: CGFloat, _ outline: [CGFloat],
         path: [CGFloat], scale: CGFloat, roll: CGFloat, _ kind: Detail, _ area: CGRect,
         paving: CGPoint? = nil) {
        pavingOffset = paving
        roadSlope = slope
        self.outline = stride(from: 0, to: outline.count, by: 2).map {
            CGPoint(x: outline[$0] + x, y: outline[$0 + 1] + y)
        }
        start = CGPoint(x: path[0], y: path[1])
        turnIn = CGPoint(x: path[2], y: path[3])
        turnOut = CGPoint(x: path[4], y: path[5])
        end = CGPoint(x: path[6], y: path[7])
        farScale = scale
        bank = roll * .pi / 180
        detail = kind
        region = area
    }

    func pose(at seconds: TimeInterval) -> CGAffineTransform {
        // Fastest in the foreground, then increasingly small steps into the
        // distance. No loop, deadline discontinuity or reset after a time edit.
        let t = CGFloat(max(0, seconds))
        let u = 0.29 * t / (t + 23) + 0.71 * t / (t + 440)
        let v = 1 - u
        func along(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            a * v * v * v + 3 * b * v * v * u + 3 * c * v * u * u + d * u * u * u
        }
        let x = along(start.x, turnIn.x, turnOut.x, end.x)
        let y = along(start.y, turnIn.y, turnOut.y, end.y)
        let scale = 1 + (farScale - 1) * u
        return CGAffineTransform(translationX: x, y: y)
            .rotated(by: bank * u * u)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -start.x, y: -start.y)
    }

    static let routes: [String: RoadScene] = [
        "pch": RoadScene(760, 830, 0.215,
            [44,44, 47,41, 58,41, 62,35, 66,34, 66,29, 90,29, 110,35, 111,40, 115,44, 118,54,
             121,57, 121,70, 144,81, 95,84, 77,79, 73,78, 70,74, 57,67, 50,66, 49,58, 45,56],
            path: [841,900, 770,865, 685,861, 612,836], scale: 0.57, roll: -2,
            .sea, CGRect(x: 170, y: 490, width: 300, height: 179)),
        "USLoopV1": RoadScene(680, 820, -0.34,
            [31,70, 33,54, 39,50, 45,34, 54,30, 55,20, 80,13, 111,16, 112,25, 116,30, 122,45,
             129,47, 130,65, 126,68, 126,75, 136,76, 99,92, 90,93, 22,90, 38,84, 37,79, 30,78],
            path: [761,902, 809,891, 850,868, 877,834], scale: 0.69, roll: -8,
            .lake, CGRect(x: 52, y: 798, width: 502, height: 108)),
        "custom": RoadScene(520, 620, 0.56,
            [26,50, 28,39, 34,35, 44,35, 45,43, 55,35, 59,34, 59,30, 79,24, 112,46, 118,56,
             121,66, 125,70, 125,84, 142,97, 108,113, 92,106, 77,96, 73,90, 43,69, 35,66, 31,54],
            path: [598,704, 545,658, 485,628, 444,584], scale: 0.71, roll: 5,
            .grain, CGRect(x: 760, y: 798, width: 310, height: 200), paving: CGPoint(x: -111, y: -87)),
        "g318": RoadScene(590, 810, 0.31,
            [32,43, 36,40, 45,40, 50,33, 56,34, 57,28, 80,28, 98,36, 102,43, 106,53, 110,56,
             111,70, 132,81, 82,84, 66,79, 60,77, 57,72, 43,66, 38,65, 35,56, 32,54],
            path: [660,879, 591,841, 493,812, 423,775], scale: 0.60, roll: -2,
            .mist, CGRect(x: 412, y: 292, width: 525, height: 148)),
        "hakone": RoadScene(480, 910, 0.057,
            [23,47, 26,44, 37,43, 44,30, 49,29, 49,23, 78,20, 95,26, 95,31, 101,35, 109,48,
             113,51, 114,69, 109,70, 108,74, 130,80, 80,84, 60,80, 30,71, 26,62, 23,60],
            path: [546,981, 504,974, 456,971, 412,963], scale: 0.52, roll: -3,
            .blossom, CGRect(x: 255, y: 114, width: 422, height: 323)),
        "lemans": RoadScene(570, 730, 0.105,
            [41,54, 45,47, 53,43, 68,44, 70,42, 73,48, 87,36, 101,30, 122,31, 135,35, 150,50,
             164,51, 174,55, 185,71, 181,84, 178,87, 178,92, 294,109, 366,130, 285,121, 191,116,
             117,104, 88,99, 83,94, 50,87, 45,81, 43,67],
            path: [684,818, 612,801, 522,785, 432,763], scale: 0.48, roll: -2,
            .night, CGRect(x: 827, y: 731, width: 307, height: 92)),
        "monaco": RoadScene(780, 880, -0.12,
            [29,79, 31,68, 49,51, 60,47, 65,32, 82,27, 99,28, 104,25, 115,25, 121,28, 142,31,
             152,30, 158,34, 160,50, 156,53, 156,58, 159,59, 152,67, 143,70, 111,92, 106,98,
             96,100, 80,108, 20,97, 36,88, 28,82],
            path: [875,967, 907,946, 945,913, 967,863], scale: 0.86, roll: -12,
            .sea, CGRect(x: 480, y: 74, width: 267, height: 88), paving: CGPoint(x: 36, y: -115)),
        "nord": RoadScene(630, 710, 0.20,
            [27,49, 30,45, 49,41, 59,30, 83,24, 101,23, 114,28, 127,44, 148,55, 150,59, 152,69,
             148,73, 166,83, 96,103, 75,100, 69,96, 67,91, 40,82, 34,77, 32,65, 28,62],
            path: [718,789, 667,755, 604,722, 526,718], scale: 0.76, roll: -8,
            .light, CGRect(x: 472, y: 248, width: 379, height: 253), paving: CGPoint(x: -118, y: -59)),
        "ocean": RoadScene(290, 860, 0.37,
            [33,39, 36,35, 49,33, 54,26, 60,25, 60,20, 97,22, 111,27, 112,30, 118,34, 124,48,
             130,51, 131,70, 124,71, 124,74, 144,84, 89,87, 67,80, 32,61, 37,59, 36,53, 33,50],
            path: [369,928, 305,889, 226,867, 158,817], scale: 0.56, roll: 3,
            .sea, CGRect(x: 410, y: 620, width: 311, height: 180)),
        "ring": RoadScene(610, 820, 0.192,
            [28,55, 31,51, 40,51, 46,41, 51,40, 52,36, 77,35, 93,40, 94,45, 98,49, 102,59,
             107,63, 107,75, 102,77, 100,81, 112,87, 81,89, 59,83, 55,80, 33,75, 31,67, 29,65],
            path: [677,894, 606,873, 548,861, 468,854], scale: 0.54, roll: -4,
            .spray, CGRect(x: 824, y: 557, width: 174, height: 155)),
        "route66": RoadScene(440, 770, -0.54,
            [31,70, 34,56, 40,51, 45,40, 50,35, 50,31, 69,21, 98,21, 100,26, 107,27, 111,34,
             125,35, 127,39, 128,51, 123,54, 121,62, 117,65, 111,66, 95,75, 90,82, 84,82, 68,88,
             17,84, 35,74, 31,73],
            path: [520,840, 601,789, 707,715, 808,653], scale: 0.52, roll: -1,
            .grain, CGRect(x: 719, y: 903, width: 365, height: 265)),
        "spa": RoadScene(580, 820, 0.29,
            [34,50, 37,46, 55,46, 62,37, 72,34, 101,35, 114,39, 123,46, 126,57, 139,65, 141,71,
             141,81, 135,84, 133,89, 149,97, 87,99, 69,94, 36,77, 37,71, 34,62],
            path: [669,902, 588,865, 496,842, 424,802], scale: 0.74, roll: 3,
            .light, CGRect(x: 548, y: 190, width: 426, height: 238), paving: CGPoint(x: -155, y: -40)),
        "stelvio": RoadScene(540, 620, -0.29,
            [33,78, 36,66, 49,56, 60,42, 67,34, 78,34, 89,29, 111,31, 124,39, 127,44, 139,47,
             141,51, 141,62, 135,65, 134,69, 142,72, 127,80, 117,82, 94,95, 72,103, 34,91, 44,86,
             41,81],
            path: [628,698, 672,686, 724,661, 766,627], scale: 0.78, roll: -9,
            .mist, CGRect(x: 531, y: 85, width: 493, height: 179)),
        "trans": RoadScene(780, 890, 0.20,
            [39,57, 40,45, 45,42, 56,42, 61,33, 66,32, 67,28, 99,28, 103,33, 115,36, 116,41,
             123,49, 125,57, 130,62, 131,78, 150,89, 99,94, 75,87, 71,83, 49,73, 45,71, 43,63],
            path: [865,965, 794,940, 728,921, 655,910], scale: 0.56, roll: -5,
            .mist, CGRect(x: 417, y: 293, width: 552, height: 187))
    ]
}

extension RoadScene {
    // Short strokes ride the water. The fog, reflected light and petals have
    // their own speeds, independent of both the vehicle and the timer digits.
    func drawAir(on ctx: CGContext, time: TimeInterval) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: region)
        ctx.translateBy(x: region.minX, y: region.minY)
        let w = region.width, h = region.height
        let t = CGFloat(time)
        let fade = min(1, t / 2)
        switch detail {
        case .sea, .lake:
            let count = detail == .lake ? 19 : 15
            for i in 0..<count {
                let phase = CGFloat(i) * 2.39996
                let drift = t * (0.43 + CGFloat(i % 5) * 0.042) + phase
                let strength = 0.5 + 0.5 * sin(drift)
                let x = w * (0.50 + 0.31 * cos(phase)) + 12 * sin(drift * 0.57)
                let y = h * (0.50 + 0.36 * sin(phase * 0.63)) + 2 * cos(drift)
                let length = (11 + CGFloat(i % 6) * 4) * (0.35 + strength)
                ctx.setFillColor(red: 1, green: 0.96, blue: 0.83, alpha: 0.54 * strength * fade)
                ctx.move(to: CGPoint(x: x - length / 2, y: y))
                ctx.addLine(to: CGPoint(x: x - length * 0.12, y: y - 1.8))
                ctx.addLine(to: CGPoint(x: x + length / 2, y: y - 0.6))
                ctx.addLine(to: CGPoint(x: x + length * 0.09, y: y + 1.15))
                ctx.fillPath()
            }
        case .blossom:
            for i in 0..<7 {
                let a = CGFloat(i)
                let f = (t / (17 + a) + a * 0.382).truncatingRemainder(dividingBy: 1)
                let x = w * (0.38 + 0.26 * cos(a * 2.4)) + 65 * f + 19 * sin(f * 11 + a)
                ctx.saveGState()
                ctx.translateBy(x: x, y: h * f)
                ctx.rotate(by: 0.55 * t + a)
                ctx.setFillColor(red: 0.94, green: 0.54, blue: 0.45, alpha: 0.78 * sin(.pi * f) * fade)
                ctx.fillEllipse(in: CGRect(x: -5, y: -2, width: 10, height: 4))
                ctx.restoreGState()
            }
        case .mist, .light, .spray, .grain, .night:
            let fog = detail == .mist || detail == .spray
            let rate: CGFloat = detail == .spray ? 0.34 : 0.12
            let tint = fog ? [0.99, 0.98, 0.91] : [1.0, 0.82, 0.39]
            let color = CGColor(srgbRed: tint[0], green: tint[1], blue: tint[2], alpha: 1)
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                            colors: [color, color.copy(alpha: 0)!] as CFArray,
                                            locations: [0, 1]) else { return }
            for i in 0..<5 {
                let a = CGFloat(i)
                let phase = (t * rate / (2 * .pi) + a * 0.417).truncatingRemainder(dividingBy: 1)
                let opacity = pow(sin(.pi * phase), 2)
                let x = (0.10 + phase * 0.80) * w
                let y = (0.49 + sin(a * 2.17 + phase * 4) * 0.13) * h
                ctx.saveGState()
                ctx.translateBy(x: x, y: y)
                ctx.rotate(by: detail == .grain ? -0.48 : -0.065)
                let radius = min(0.26, 0.88 * min(phase, 1 - phase))
                ctx.scaleBy(x: max(0.1, w * radius), y: h * (fog ? 0.24 : 0.31))
                ctx.setAlpha(opacity * (fog ? 0.26 : 0.18) * fade)
                ctx.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0,
                                       endCenter: .zero, endRadius: 1, options: [])
                ctx.restoreGState()
            }
        }
    }
}
