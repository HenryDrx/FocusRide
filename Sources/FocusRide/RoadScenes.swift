import Foundation
import CoreGraphics

/// Art direction in each original 1145 × 1374 print, with y increasing down.
/// The cut line includes the contact shadow. Its local origin keeps the outline
/// readable. The path uses the point between the tires in print coordinates.
struct RoadScene {
    enum Detail { case sea, lake, mist, blossom, spray, light, grain, night, harbor, surf, autumn, hay }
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
        var marks: [CGFloat] = [0]
        var last = start
        for index in 1...64 {
            let next = Self.point(start, turnIn, turnOut, end, CGFloat(index) / 64)
            marks.append(marks[index - 1] + hypot(next.x - last.x, next.y - last.y))
            last = next
        }
        lengths = marks
    }

    // Measure this particular bend once. Equal steps in the Bézier parameter
    // aren't equal distances, especially at the ends of a tight hairpin.
    private let lengths: [CGFloat]
    var length: CGFloat { lengths.last! }
    var loopLength: CGFloat { length + 2.25 }
    static let pointsPerSecond: CGFloat = 0.85

    private static func point(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, _ t: CGFloat) -> CGPoint {
        let r = 1 - t
        let w0 = r * r * r, w1 = 3 * t * r * r, w2 = 3 * t * t * r, w3 = t * t * t
        return CGPoint(x: w0*a.x + w1*b.x + w2*c.x + w3*d.x,
                       y: w0*a.y + w1*b.y + w2*c.y + w3*d.y)
    }

    struct Car {
        let transform: CGAffineTransform
        let opacity: CGFloat
    }

    /// The odometer is in print coordinates. Only the first departure starts
    /// fully visible. Subsequent passes leave a little empty road between
    /// dissolves, so the near and far silhouettes never overlap.
    func car(at distance: CGFloat) -> Car {
        let d = max(0, distance).truncatingRemainder(dividingBy: loopLength)
        var low = 0, high = lengths.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if lengths[mid] > d { high = mid } else { low = mid }
        }
        let fraction = min(1, (d - lengths[low]) / (lengths[high] - lengths[low]))
        let u = (CGFloat(low) + fraction) / CGFloat(lengths.count - 1)
        let p = Self.point(start, turnIn, turnOut, end, u)
        let scale = 1 + (farScale - 1) * u
        let transform = CGAffineTransform(translationX: p.x, y: p.y)
            .rotated(by: bank * u * u)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -start.x, y: -start.y)

        let exit = (length - d) / 6.5
        let entry = distance < loopLength ? 1 : d / 5.5
        let t = max(0, min(1, entry, exit))
        return Car(transform: transform, opacity: t * t * (3 - 2 * t))
    }

    static let routes: [String: RoadScene] = [
        "pch": RoadScene(760, 830, 0.215,
            [44,44, 47,41, 58,41, 62,35, 66,34, 66,29, 90,29, 110,35, 111,40, 115,44, 118,54,
             121,57, 121,70, 144,81, 95,84, 77,79, 73,78, 70,74, 57,67, 50,66, 49,58, 45,56],
            path: [841,900, 770,865, 685,861, 612,836], scale: 0.57, roll: -2,
            .sea, CGRect(x: 42, y: 460, width: 453, height: 220)),
        "USLoopV1": RoadScene(680, 820, -0.34,
            [31,70, 33,54, 39,50, 45,34, 54,30, 55,20, 80,13, 111,16, 112,25, 116,30, 122,45,
             129,47, 130,65, 126,68, 126,75, 136,76, 99,92, 90,93, 22,90, 38,84, 37,79, 30,78],
            path: [761,902, 809,891, 850,868, 877,834], scale: 0.69, roll: -8,
            .lake, CGRect(x: 25, y: 750, width: 653, height: 188)),
        "custom": RoadScene(520, 620, 0.56,
            [26,50, 28,39, 34,35, 44,35, 45,43, 55,35, 59,34, 59,30, 79,24, 112,46, 118,56,
             121,66, 125,70, 125,84, 142,97, 108,113, 92,106, 77,96, 73,90, 43,69, 35,66, 31,54],
            path: [598,704, 545,658, 485,628, 444,584], scale: 0.71, roll: 5,
            .hay, CGRect(x: 837, y: 803, width: 300, height: 208), paving: CGPoint(x: -111, y: -87)),
        "g318": RoadScene(590, 810, 0.31,
            [32,43, 36,40, 45,40, 50,33, 56,34, 57,28, 80,28, 98,36, 102,43, 106,53, 110,56,
             111,70, 132,81, 82,84, 66,79, 60,77, 57,72, 43,66, 38,65, 35,56, 32,54],
            path: [660,879, 591,841, 493,812, 423,775], scale: 0.60, roll: -2,
            .mist, CGRect(x: 362, y: 231, width: 575, height: 187)),
        "hakone": RoadScene(480, 910, 0.057,
            [23,47, 26,44, 37,43, 44,30, 49,29, 49,23, 78,20, 95,26, 95,31, 101,35, 109,48,
             113,51, 114,69, 109,70, 108,74, 130,80, 80,84, 60,80, 30,71, 26,62, 23,60],
            path: [546,981, 504,974, 456,971, 412,963], scale: 0.52, roll: -3,
            .blossom, CGRect(x: 238, y: 140, width: 460, height: 395)),
        "lemans": RoadScene(570, 730, 0.105,
            [41,54, 45,47, 53,43, 68,44, 70,42, 73,48, 87,36, 101,30, 122,31, 135,35, 150,50,
             164,51, 174,55, 185,71, 181,84, 178,87, 178,92, 294,109, 366,130, 285,121, 191,116,
             117,104, 88,99, 83,94, 50,87, 45,81, 43,67],
            path: [684,818, 612,801, 522,785, 432,763], scale: 0.48, roll: -2,
            .night, CGRect(x: 453, y: 363, width: 592, height: 290)),
        "monaco": RoadScene(780, 880, -0.12,
            [29,79, 31,68, 49,51, 60,47, 65,32, 82,27, 99,28, 104,25, 115,25, 121,28, 142,31,
             152,30, 158,34, 160,50, 156,53, 156,58, 159,59, 152,67, 143,70, 111,92, 106,98,
             96,100, 80,108, 20,97, 36,88, 28,82],
            path: [875,967, 907,946, 945,913, 967,863], scale: 0.86, roll: -12,
            .harbor, CGRect(x: 564, y: 5, width: 443, height: 174), paving: CGPoint(x: 36, y: -115)),
        "nord": RoadScene(630, 710, 0.20,
            [27,49, 30,45, 49,41, 59,30, 83,24, 101,23, 114,28, 127,44, 148,55, 150,59, 152,69,
             148,73, 166,83, 96,103, 75,100, 69,96, 67,91, 40,82, 34,77, 32,65, 28,62],
            path: [718,789, 667,755, 604,722, 526,718], scale: 0.76, roll: -8,
            .light, CGRect(x: 408, y: 202, width: 401, height: 245), paving: CGPoint(x: -118, y: -59)),
        "ocean": RoadScene(290, 860, 0.37,
            [33,39, 36,35, 49,33, 54,26, 60,25, 60,20, 97,22, 111,27, 112,30, 118,34, 124,48,
             130,51, 131,70, 124,71, 124,74, 144,84, 89,87, 67,80, 32,61, 37,59, 36,53, 33,50],
            path: [369,928, 305,889, 226,867, 158,817], scale: 0.56, roll: 3,
            .surf, CGRect(x: 358, y: 695, width: 417, height: 128)),
        "ring": RoadScene(610, 820, 0.192,
            [28,55, 31,51, 40,51, 46,41, 51,40, 52,36, 77,35, 93,40, 94,45, 98,49, 102,59,
             107,63, 107,75, 102,77, 100,81, 112,87, 81,89, 59,83, 55,80, 33,75, 31,67, 29,65],
            path: [677,894, 606,873, 548,861, 468,854], scale: 0.54, roll: -4,
            .spray, CGRect(x: 826, y: 271, width: 207, height: 446)),
        "route66": RoadScene(440, 770, -0.54,
            [31,70, 34,56, 40,51, 45,40, 50,35, 50,31, 69,21, 98,21, 100,26, 107,27, 111,34,
             125,35, 127,39, 128,51, 123,54, 121,62, 117,65, 111,66, 95,75, 90,82, 84,82, 68,88,
             17,84, 35,74, 31,73],
            path: [520,840, 601,789, 707,715, 808,653], scale: 0.52, roll: -1,
            .grain, CGRect(x: 708, y: 875, width: 382, height: 305)),
        "spa": RoadScene(580, 820, 0.29,
            [34,50, 37,46, 55,46, 62,37, 72,34, 101,35, 114,39, 123,46, 126,57, 139,65, 141,71,
             141,81, 135,84, 133,89, 149,97, 87,99, 69,94, 36,77, 37,71, 34,62],
            path: [669,902, 588,865, 496,842, 424,802], scale: 0.74, roll: 3,
            .autumn, CGRect(x: 528, y: 260, width: 451, height: 237), paving: CGPoint(x: -155, y: -40)),
        "stelvio": RoadScene(540, 620, -0.29,
            [33,78, 36,66, 49,56, 60,42, 67,34, 78,34, 89,29, 111,31, 124,39, 127,44, 139,47,
             141,51, 141,62, 135,65, 134,69, 142,72, 127,80, 117,82, 94,95, 72,103, 34,91, 44,86,
             41,81],
            path: [628,698, 672,686, 724,661, 766,627], scale: 0.78, roll: -9,
            .mist, CGRect(x: 482, y: 107, width: 493, height: 179)),
        "trans": RoadScene(780, 890, 0.20,
            [39,57, 40,45, 45,42, 56,42, 61,33, 66,32, 67,28, 99,28, 103,33, 115,36, 116,41,
             123,49, 125,57, 130,62, 131,78, 150,89, 99,94, 75,87, 71,83, 49,73, 45,71, 43,63],
            path: [865,965, 794,940, 728,921, 655,910], scale: 0.56, roll: -5,
            .mist, CGRect(x: 226, y: 231, width: 521, height: 190))
    ]
}

extension RoadScene {
    /// All of these marks use the coordinates of the original print. Their
    /// clocks are independent of the short road loop and never rewind with it.
    func drawAir(on ctx: CGContext, time: TimeInterval) {
        let t = CGFloat(time)
        guard t > 0 else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: region)
        ctx.setAlpha(min(1, t / 2.5))
        let paint = PrintWeather(ctx: ctx, t: t)

        switch detail {
        case .lake:
            paint.reflections()
            paint.waves(x: 280, y: 836, width: 176, count: 5)
            paint.waves(x: 377, y: 883, width: 139, count: 3)
        case .sea:
            paint.waves(x: 179, y: 527, width: 221, count: 6)
            paint.waves(x: 309, y: 609, width: 189, count: 5)
            paint.breaker(x: 157, y: 638, width: 145, slope: -0.07)
        case .surf:
            paint.waves(x: 594, y: 734, width: 254, count: 5)
            paint.breaker(x: 515, y: 779, width: 240, slope: 0.17)
            paint.breaker(x: 658, y: 797, width: 137, slope: 0.12)
        case .harbor:
            paint.waves(x: 766, y: 49, width: 325, count: 5)
            paint.waves(x: 899, y: 136, width: 141, count: 3)
            paint.breaker(x: 694, y: 161, width: 144, slope: 0.01)
        case .blossom:
            paint.leaves(in: region, pink: true)
            paint.haze(in: region, warm: true)
        case .light, .autumn:
            paint.haze(in: region, warm: true)
            paint.leaves(in: region, pink: false)
        case .mist:
            paint.haze(in: region, warm: false)
        case .spray:
            paint.waterfall()
        case .night:
            paint.lamps()
        case .grain, .hay:
            paint.field(in: region, close: detail == .grain)
        }
    }
}

/// Small layers of ink, with the same restrained colors as the paper beneath.
private struct PrintWeather {
    let ctx: CGContext
    let t: CGFloat

    // Tapered marks for the broken ends of reflections, foam and grass heads.
    private func stroke(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ depth: CGFloat, _ rise: CGFloat = 0) {
        ctx.move(to: CGPoint(x: x - width * 0.5, y: y - rise * 0.5))
        ctx.addLine(to: CGPoint(x: x - width * 0.21, y: y - depth * 0.56 - rise * 0.21))
        ctx.addLine(to: CGPoint(x: x + width * 0.5, y: y + rise * 0.5))
        ctx.addLine(to: CGPoint(x: x + width * 0.13, y: y + depth * 0.65 + rise * 0.13))
        ctx.fillPath()
    }

    func reflections() {
        // Three shafts of light below Chicago. The broken tips travel along
        // the crests, and the darker troughs move at a different frequency.
        for column in 0...2 {
            let center: CGFloat = [433, 528, 615][column]
            for i in 0..<(10 - 2 * column) {
                let phase = CGFloat(column) * 1.87 + CGFloat(i) * 0.72
                let wave = 0.095 * t + phase
                let x = center + 13 * sin(wave)
                let y = 773 + CGFloat(i) * 12.6 + CGFloat(column) * 5 + 2.4 * cos(wave)
                let w = (column == 0 ? 49.0 : 32.0) + 11 * cos(wave * 1.45)
                ctx.setFillColor(red: 0.13, green: 0.33, blue: 0.39, alpha: 0.37)
                stroke(x + 7 * cos(wave), y + 3.1, w, 4)
                ctx.setFillColor(red: 1, green: 0.91, blue: 0.73, alpha: 0.74)
                stroke(x, y, w, 3.2)
                stroke(x - w * 0.64, y + 0.8, 8.2, 1.4)
            }
        }
    }

    func waves(x: CGFloat, y: CGFloat, width: CGFloat, count: Int) {
        for i in 0..<count {
            let k = CGFloat(i)
            let phase = (t * (0.074 + 0.01 * CGFloat(i % 3))) + k * 1.61
            let px = x + width * 0.36 * sin(2.52 * k) + 16 * sin(phase)
            let py = y + 7.5 * (k - CGFloat(count - 1) / 2) + 3.8 * cos(phase)
            let length = 33 + 10 * cos(k + 0.11 * t)
            ctx.setFillColor(red: 0.12, green: 0.31, blue: 0.4, alpha: 0.37)
            stroke(px - 1, py + 2.5, length * 1.32, 3.5, 1)
            ctx.setFillColor(red: 0.99, green: 0.95, blue: 0.81, alpha: 0.63)
            stroke(px, py, length, 2.6)
            stroke(px + length * 0.73, py, 9, 1.5)
        }
    }

    func breaker(x: CGFloat, y: CGFloat, width: CGFloat, slope: CGFloat) {
        for n in 0..<2 {
            let u = (t / 15 + CGFloat(n) * 0.5).truncatingRemainder(dividingBy: 1)
            let opacity = 0.71 * pow(sin(.pi * u), 2)
            ctx.setFillColor(red: 1, green: 0.96, blue: 0.82, alpha: opacity)
            for i in 0..<8 {
                let a = CGFloat(i)
                let dx = (a - 3.5) * width / 8
                let dy = (u - 0.5) * 19 + 1.8 * cos(a * 1.8 + 0.23 * t)
                stroke(x + dx + 8 * u, y + dy + slope * dx, width * 0.21, 3 + cos(a * 1.9), slope * width * 0.2)
            }
        }
    }

    // Soft edges stay inside their own small invalidation region. Two banks
    // at different depths pass one another without a synchronized pulse.
    private func wash(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
                      _ angle: CGFloat, _ ink: CGColor) {
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                        colors: [ink, ink.copy(alpha: 0)!] as CFArray,
                                        locations: [0, 1]) else { return }
        ctx.saveGState()
        ctx.translateBy(x: x, y: y)
        ctx.rotate(by: angle)
        ctx.scaleBy(x: w, y: h)
        ctx.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0,
                               endCenter: .zero, endRadius: 1, options: [])
        ctx.restoreGState()
    }

    func haze(in r: CGRect, warm: Bool) {
        for band in 0..<2 {
            let k = CGFloat(band)
            let sign: CGFloat = band == 0 ? 1 : -1
            let wind = t * (0.067 + 0.026 * k) + 0.4
            let x = r.midX + r.width * sign * (0.125 + 0.115 * sin(wind))
            let y = r.midY + r.height * (0.12 * sign + 0.05 * cos(wind * 1.7))
            let ink = warm ? CGColor(srgbRed: 1, green: 0.86, blue: 0.52, alpha: 0.27)
                           : CGColor(srgbRed: 1, green: 0.97, blue: 0.87, alpha: 0.42)
            wash(x, y, r.width * 0.25, r.height * 0.28, warm ? -0.48 : -0.12, ink)
            if !warm {
                // Long curls are carried by the wind above the ridgeline.
                for i in 0..<7 {
                    let dx = CGFloat(i - 3) * r.width * 0.044
                    let dy = 7 * cos(1.1 * CGFloat(i) + wind)
                    let length = r.width * (0.13 + 0.04 * sin(wind + CGFloat(i)))
                    ctx.setFillColor(red: 1, green: 0.98, blue: 0.91, alpha: 0.19)
                    stroke(x + dx, y + dy - dx * 0.12, length, 8, -length * 0.13)
                }
            }
        }
    }

    func leaves(in r: CGRect, pink: Bool) {
        for i in 0..<(pink ? 8 : 5) {
            let k = CGFloat(i)
            let u = (t / (27 + 2 * k) + k * 0.382).truncatingRemainder(dividingBy: 1)
            let x = r.minX + r.width * (0.39 + 0.25 * cos(k * 2.4) + 0.16 * u)
            let alpha = sin(.pi * u)
            ctx.saveGState()
            ctx.translateBy(x: x + 23 * sin(u * 10 + k), y: r.minY + r.height * u)
            ctx.rotate(by: 0.34 * t + k)
            ctx.setFillColor(red: 0.67, green: 0.31, blue: 0.18, alpha: 0.61 * alpha)
            stroke(0, 1, 15, 7, 1)
            ctx.setFillColor(red: 1, green: pink ? 0.72 : 0.79, blue: pink ? 0.64 : 0.35, alpha: 0.93 * alpha)
            stroke(0, 0, 15, 6, 1)
            ctx.restoreGState()
        }
    }

    func field(in r: CGRect, close: Bool) {
        // A wide, slow shadow rolls over the crop behind independently
        // bending stems. Their roots stay still as the heads catch the sun.
        let shade = CGColor(srgbRed: 0.31, green: 0.27, blue: 0.14, alpha: 0.29)
        wash(r.midX + r.width * 0.14 * sin(t * 0.075), r.midY,
             r.width * 0.29, r.height * 0.29, -0.62, shade)
        for i in 0..<17 {
            let k = CGFloat(i)
            let x = r.minX + r.width * (0.10 + k * 0.041)
            let y = r.midY + r.height * (0.1 + 0.18 * sin(k * 2.39))
            let wind = sin(0.33 * t - k * 0.28) + 0.34 * cos(0.48 * t + k)
            let dx = (close ? 27.0 : 16.0) + wind * (close ? 7 : 4)
            let dy = close ? -50 + 3 * wind : -19 + 2 * wind
            ctx.setStrokeColor(red: 0.99, green: 0.86, blue: 0.56, alpha: 0.76)
            ctx.setLineWidth(close ? 1.8 : 1)
            ctx.move(to: CGPoint(x: x, y: y))
            ctx.addQuadCurve(to: CGPoint(x: x + dx, y: y + dy),
                             control: CGPoint(x: x + dx * 0.23, y: y + dy * 0.67))
            ctx.strokePath()
            ctx.setFillColor(red: 1, green: 0.94, blue: 0.73, alpha: 0.85)
            stroke(x + dx, y + dy, dx * 0.63, close ? 5.5 : 3, dy * 0.27)
        }
    }

    func waterfall() {
        for i in 0..<10 {
            let k = CGFloat(i)
            let u = (t / (11 + k * 0.36) + k * 0.418).truncatingRemainder(dividingBy: 1)
            let x = 939 - 18 * u + 5 * sin(k * 1.56)
            ctx.setFillColor(red: 0.35, green: 0.53, blue: 0.59, alpha: 0.44 * sin(.pi * u))
            stroke(x, 315 + 318 * u, 3, 16, -62)
        }
        for i in 0..<3 {
            let phase = t * 0.29 + CGFloat(i) * 2.09
            let spray = CGColor(srgbRed: 0.98, green: 0.98, blue: 0.91, alpha: 0.43)
            wash(923 + 21 * sin(phase), 655 + 9 * cos(phase), 48, 34, 0, spray)
        }
    }

    func lamps() {
        for (x, y, phase) in [(950.0, 461.0, 0.0), (543.0, 578.0, 2.8)] {
            let wind = 0.13 * t + phase
            let amber = CGColor(srgbRed: 1, green: 0.84, blue: 0.55, alpha: 0.24 + 0.07 * sin(wind))
            wash(x, y, 60, 48, 0, amber)
            let mist = CGColor(srgbRed: 0.91, green: 0.91, blue: 0.84, alpha: 0.19)
            wash(x + 17 * cos(wind), y + 32, 71, 28, -0.25, mist)
        }
    }
}
