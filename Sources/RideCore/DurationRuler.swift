/// Minute positions are fractional during a gesture. Only whole minutes go into the draft.
public struct DurationRuler {
    public private(set) var minutes: Int?
    public private(set) var position: Double
    public let limits: ClosedRange<Int>

    public init(minutes: Int?) {
        let value = minutes ?? 25
        self.minutes = minutes
        position = Double(value)
        // Exact entries outside the usual scale stay centered and adjustable.
        limits = (value < 5 ? 1 : 5)...(value > 120 ? 1440 : 120)
    }

    public var ticks: ClosedRange<Int> {
        let center = Int(position.rounded())
        return max(limits.lowerBound, center - 8)...min(limits.upperBound, center + 8)
    }

    public func x(for tick: Int, width: Double) -> Double {
        width / 2 + (Double(tick) - position) * (width / 15)
    }

    public mutating func slide(points: Double, width: Double) {
        guard width > 0 else { return }
        move(minutes: -points / (width / 15))
    }

    public mutating func move(minutes delta: Double) {
        guard delta.isFinite, delta != 0 else { return }
        position = min(Double(limits.upperBound), max(Double(limits.lowerBound), position + delta))
        let nearest = Int(position.rounded())
        if minutes != nil || nearest != 25 { minutes = nearest }
    }

    public mutating func snap() { self = DurationRuler(minutes: minutes) }
}
