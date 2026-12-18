import CoreGraphics

/// One silhouette for the printed mark, menu template and Mac icon.
/// Coordinates run from the top edge of the tile to the foot of the road.
enum AtlasEmblem {
    static func draw(in context: CGContext, side: CGFloat, ink: CGColor, landmark: CGColor) {
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: side / 1000, y: side / 1000)
        context.setFillColor(landmark)
        context.fillEllipse(in: CGRect(x: 136, y: 288, width: 284, height: 284))
        context.setFillColor(ink)
        context.move(to: CGPoint(x: 45, y: 1000))
        context.addCurve(to: CGPoint(x: 593, y: 594),
                         control1: CGPoint(x: 134, y: 760), control2: CGPoint(x: 399, y: 711))
        context.addCurve(to: CGPoint(x: 557, y: 288),
                         control1: CGPoint(x: 791, y: 478), control2: CGPoint(x: 626, y: 389))
        context.addCurve(to: CGPoint(x: 655, y: 0),
                         control1: CGPoint(x: 465, y: 151), control2: CGPoint(x: 552, y: 62))
        context.addLine(to: CGPoint(x: 724, y: 0))
        context.addCurve(to: CGPoint(x: 708, y: 266),
                         control1: CGPoint(x: 597, y: 102), control2: CGPoint(x: 584, y: 166))
        context.addCurve(to: CGPoint(x: 745, y: 713),
                         control1: CGPoint(x: 900, y: 423), control2: CGPoint(x: 940, y: 550))
        context.addCurve(to: CGPoint(x: 524, y: 1000),
                         control1: CGPoint(x: 623, y: 815), control2: CGPoint(x: 543, y: 889))
        context.closePath()
        context.fillPath()
    }
}
