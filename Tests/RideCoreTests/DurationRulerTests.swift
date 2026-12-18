import Testing
@testable import RideCore

@Test func relativeRulerDragSlidesTicksUnderTheMidpoint() {
    for width in [290.0, 363.8, 378.0] {
        var scale = DurationRuler(minutes: 25)
        #expect(scale.ticks.filter { $0.isMultiple(of: 5) } == [20, 25, 30])
        let original = scale.x(for: 30, width: width)
        scale.slide(points: -width / 3, width: width)
        scale.snap()
        #expect(scale.minutes == 30)
        #expect(scale.x(for: 30, width: width) == width / 2)
        #expect(abs(original - width / 2 - width / 3) < 0.001)
        #expect(scale.ticks.filter { $0.isMultiple(of: 5) } == [25, 30, 35])
        scale.slide(points: width / 3, width: width)
        scale.snap()
        #expect(scale.minutes == 25)
    }
}

@Test func fractionalRulerTravelAccumulatesUntilRelease() {
    var scale = DurationRuler(minutes: 25)
    for _ in 0..<6 { scale.slide(points: -6, width: 300) }
    #expect(scale.minutes == 27)
    #expect(abs(scale.position - 26.8) < 0.001)
    scale.snap()
    #expect(scale.position == 27)
    #expect(scale.x(for: 25, width: 300) == 110)
    #expect(scale.x(for: 30, width: 300) == 210)
}

@Test func rulerLeavesSpaceAtTheEndsAndPreservesExactEntries() {
    var scale = DurationRuler(minutes: 25)
    scale.move(minutes: -100)
    #expect(scale.minutes == 5 && scale.ticks.lowerBound == 5)
    scale.move(minutes: 500)
    #expect(scale.minutes == 120 && scale.ticks.upperBound == 120)
    for exact in [1, 2, 121, 1440] {
        var custom = DurationRuler(minutes: exact)
        custom.snap()
        #expect(custom.minutes == exact && custom.x(for: exact, width: 300) == 150)
        custom.move(minutes: exact < 5 ? -5 : 1440)
        #expect(custom.minutes == (exact < 5 ? 1 : 1440))
    }
    var untimed = DurationRuler(minutes: nil)
    untimed.slide(points: 0, width: 300)
    untimed.snap()
    #expect(untimed.minutes == nil)
    untimed.move(minutes: 5)
    #expect(untimed.minutes == 30)
}
