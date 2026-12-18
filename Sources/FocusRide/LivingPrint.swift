import SwiftUI
import AppKit
import ImageIO
import RideCore

/// An independent visual clock. No mutation or sampling of the session engine
/// is needed between the dashboard's ordinary one-second updates.
struct PrintClock: Equatable {
    var sessionID: UUID?
    var since: Date?
    var banked: TimeInterval = 0

    func elapsed(_ now: Date) -> TimeInterval {
        banked + (since.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }
}

/// Belongs to the dashboard window so that opening a map cannot reset the
/// motion choice or the position at which the driver stopped the print.
final class PrintPlayback: ObservableObject {
    @Published var still = false
    fileprivate var sessionID: UUID?
    fileprivate var held: TimeInterval?
    fileprivate var offset: TimeInterval = 0
}

struct LivingPrint: NSViewRepresentable {
    let key: String
    let clock: PrintClock
    @ObservedObject var playback: PrintPlayback
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeNSView(context: Context) -> RoadWindow {
        let view = RoadWindow()
        view.playback = playback
        return view
    }

    func updateNSView(_ view: RoadWindow, context: Context) {
        view.configure(key: key, clock: clock, still: playback.still || reduced)
    }

    static func dismantleNSView(_ view: RoadWindow, coordinator: ()) { view.stop() }
}

/// Only the two small regions that move are invalidated. This view has no
/// published state, so drawing a frame cannot refresh the clock or any menu.
final class RoadWindow: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private var key = ""
    private var plate: PrintPlate?
    private var clock = PrintClock()
    private var still = false
    fileprivate var playback = PrintPlayback()
    private var timer: Timer?
    private(set) var seconds: TimeInterval = 0
    var animating: Bool { timer != nil }

    func configure(key: String, clock: PrintClock, still: Bool) {
        guard key != self.key || clock != self.clock || still != self.still else { return }
        let now = Date()
        let elapsed = clock.elapsed(now)
        if key != self.key {
            plate = PrintPlate.load(key)
            self.key = key
        }
        if playback.sessionID != clock.sessionID {
            playback.sessionID = clock.sessionID
            playback.offset = 0
            playback.held = nil
        }
        if still && playback.held == nil {
            playback.held = self.clock.sessionID == clock.sessionID ? seconds : 0
        } else if !still, let held = playback.held {
            playback.offset = max(0, elapsed - held)
            playback.held = nil
        }
        self.clock = clock
        self.still = still
        seconds = playback.held ?? max(0, elapsed - playback.offset)
        needsDisplay = true
        visibilityChanged()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        stop()
        NotificationCenter.default.removeObserver(self)
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            for event in [NSWindow.didChangeOcclusionStateNotification,
                          NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(visibilityChanged),
                                                       name: event, object: window)
            }
        }
        visibilityChanged()
    }

    override func viewDidHide() { super.viewDidHide(); stop() }
    override func viewDidUnhide() { super.viewDidUnhide(); visibilityChanged() }

    private var canMove: Bool {
        guard let window, !isHiddenOrHasHiddenAncestor, window.isVisible, !window.isMiniaturized,
              window.occlusionState.contains(.visible) else { return false }
        return !still && plate != nil && clock.since != nil
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    @objc private func visibilityChanged() {
        guard canMove else { stop(); return }
        guard timer == nil else { return }
        advance()
        let next = Timer(timeInterval: 1.0 / 10, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.advance()
            }
        }
        next.tolerance = 0.018
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }

    private func advance() {
        guard canMove, let plate else { stop(); return }
        let before = seconds
        seconds = max(0, clock.elapsed(Date()) - playback.offset)
        let placement = plate.placement(in: bounds.size)
        let old = plate.carFrame.applying(plate.scene.pose(at: before))
        let new = plate.carFrame.applying(plate.scene.pose(at: seconds))
        for rect in [old.union(new), plate.scene.region] {
            setNeedsDisplay(rect.applying(placement).insetBy(dx: -2, dy: -2).integral)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, let plate else { return }
        plate.draw(in: context, size: bounds.size, seconds: seconds)
    }
}

/// The scan stays intact on disk. Produce a small transparent car and a clean
/// stretch of paper behind it once per print, never during an animation tick.
final class PrintPlate {
    let scene: RoadScene
    let carFrame: CGRect
    private let paper, car: CGImage
    private let canvas: CGRect
    private static let cache: NSCache<NSString, PrintPlate> = {
        let cache = NSCache<NSString, PrintPlate>()
        cache.countLimit = 2
        return cache
    }()

    static func load(_ requested: String) -> PrintPlate? {
        let key = RoadScene.routes[requested] == nil ? "custom" : requested
        if let plate = cache.object(forKey: key as NSString) { return plate }
        guard let scene = RoadScene.routes[key],
              let url = JourneyCatalog.asset("Atlas-" + key, extension: "png"),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let art = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let result = PrintPlate(scene, art: art) else {
            return key == "custom" ? nil : load("custom")
        }
        cache.setObject(result, forKey: key as NSString)
        return result
    }

    private static func bitmap(_ width: Int, _ height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private init?(_ scene: RoadScene, art: CGImage) {
        self.scene = scene
        let cut = CGMutablePath()
        cut.addLines(between: scene.outline)
        cut.closeSubpath()
        let frame = cut.boundingBoxOfPath.insetBy(dx: -9, dy: -9).integral
        let full = CGRect(x: 0, y: 0, width: art.width, height: art.height)
        guard full.contains(frame), let crop = art.cropping(to: frame),
              let sprite = Self.bitmap(crop.width, crop.height),
              let backing = Self.bitmap(art.width, art.height) else { return nil }

        // Convert top-left print points once, retaining the original ink and
        // directional cast shadow up to the hand-traced contour.
        sprite.translateBy(x: -frame.minX, y: frame.maxY)
        sprite.scaleBy(x: 1, y: -1)
        sprite.addPath(cut)
        sprite.clip()
        Self.drawImage(crop, in: frame, on: sprite)
        guard let vehicle = sprite.makeImage() else { return nil }
        backing.draw(art, in: full)
        if let source = scene.pavingOffset {
            // Continue the texture of nearby paving on broad, unbroken roads.
            backing.saveGState()
            backing.translateBy(x: 0, y: full.height)
            backing.scaleBy(x: 1, y: -1)
            let rim = cut.copy(strokingWithWidth: 10, lineCap: .round, lineJoin: .round, miterLimit: 1)
            for path in [cut, rim] {
                backing.saveGState()
                backing.addPath(path)
                backing.clip()
                Self.drawImage(art, in: full.offsetBy(dx: -source.x, dy: -source.y), on: backing)
                backing.restoreGState()
            }
            backing.restoreGState()
        } else {
            Self.continueRoad(on: backing, along: scene.roadSlope, under: cut, in: frame)
        }
        guard let clean = backing.makeImage() else { return nil }
        canvas = full
        paper = clean
        car = vehicle
        carFrame = frame
    }

    // Scan parallel to the local verge. Continue the paper, fence or asphalt
    // from either side of each individual span, retaining fine print grain.
    private static func continueRoad(on ctx: CGContext, along slope: CGFloat, under cut: CGPath, in box: CGRect) {
        let w = Int(box.width), h = Int(box.height)
        guard let stencil = bitmap(w, h), let mask = stencil.data?.assumingMemoryBound(to: UInt8.self),
              let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return }
        stencil.translateBy(x: -box.minX, y: box.maxY)
        stencil.scaleBy(x: 1, y: -1)
        stencil.setLineWidth(10)
        stencil.setLineJoin(.round)
        stencil.addPath(cut)
        stencil.drawPath(using: .fillStroke)
        let left = Int(box.minX), top = Int(box.minY)
        let stride = ctx.bytesPerRow
        let offsets = (0..<w).map { Int((CGFloat($0) * slope).rounded()) }
        let margin = abs(offsets.last ?? 0)
        for row in -margin..<(h + margin) {
            var first = w, last = -1
            for x in 0..<w {
                let y = row + offsets[x]
                if y >= 0, y < h, mask[(y * w + x) * 4 + 3] > 0 {
                    first = min(first, x)
                    last = x
                }
            }
            guard first <= last, first > 0, last < w - 1 else { continue }
            let a = (top + row + offsets[first-1]) * stride + (left + first-1) * 4
            let b = (top + row + offsets[last+1]) * stride + (left + last+1) * 4
            guard a >= 16, b+18 < ctx.height*stride else { continue }
            let leftRGB = (0..<3).map { channel in
                (0...4).reduce(0) { $0 + Int(pixels[a+channel-$1*4]) } / 5
            }
            let rightRGB = (0..<3).map { channel in
                (0...4).reduce(0) { $0 + Int(pixels[b+channel+$1*4]) } / 5
            }
            for x in first...last {
                let y = row + offsets[x]
                guard y >= 0, y < h else { continue }
                let coverage = Int(mask[(y*w+x)*4+3])
                if coverage == 0 { continue }
                let dst = (top+y) * stride + (left+x)*4
                let grain = ((x*137 + y*233 + x*y*51) % 15) - 7
                for c in 0..<3 {
                    let luma = leftRGB[c] * (last+1-x) + rightRGB[c] * (x-first+1)
                    let value = luma / (last-first+2) + grain
                    let mix = value * coverage + Int(pixels[dst+c]) * (255-coverage)
                    pixels[dst+c] = UInt8(clamping: mix / 255)
                }
            }
        }
    }

    func placement(in size: CGSize) -> CGAffineTransform {
        let s = max(size.width / canvas.width, size.height / canvas.height)
        // Use the departure crop wherever possible. In a tall window fit the
        // entire bend once, so that following the car never pans the print.
        let far = carFrame.offsetBy(dx: scene.end.x - scene.start.x, dy: scene.end.y - scene.start.y)
        let span = carFrame.union(far).insetBy(dx: -10, dy: -10)
        func inset(_ room: CGFloat, _ length: CGFloat, _ low: CGFloat, _ high: CGFloat, _ bias: CGFloat) -> CGFloat {
            let overflow = max(0, length * s - room)
            let minimum = max(0, high * s - room)
            let maximum = min(overflow, low * s)
            if minimum > maximum { return max(0, min(overflow, (minimum + maximum) / 2)) }
            return min(maximum, max(minimum, overflow * bias))
        }
        let x = inset(size.width, canvas.width, span.minX, span.maxX, 0.64)
        let y = inset(size.height, canvas.height, span.minY, span.maxY, 0.63)
        return CGAffineTransform(translationX: -x, y: -y).scaledBy(x: s, y: s)
    }

    private static func drawImage(_ image: CGImage, in frame: CGRect, on ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: frame.minX, y: frame.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: frame.size))
        ctx.restoreGState()
    }

    func draw(in ctx: CGContext, size: CGSize, seconds: TimeInterval) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: CGRect(origin: .zero, size: size))
        ctx.concatenate(placement(in: size))
        ctx.interpolationQuality = .high
        Self.drawImage(paper, in: canvas, on: ctx)
        if ctx.boundingBoxOfClipPath.intersects(scene.region) {
            scene.drawAir(on: ctx, time: seconds)
        }
        ctx.concatenate(scene.pose(at: seconds))
        Self.drawImage(car, in: carFrame, on: ctx)
    }
}
