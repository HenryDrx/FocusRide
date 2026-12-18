import Foundation

/// Only the live readout uses these steps. Progress and history use exact elapsed time.
private let step: TimeInterval = 5

private func countdown(_ remaining: TimeInterval) -> Int {
    Int(ceil(remaining / step) * step)
}

extension TripSession {
    public func clockReading(at date: Date) -> (seconds: Int, overtime: Bool) {
        let elapsed = elapsed(at: date)
        if let target, elapsed < target {
            return (countdown(target - elapsed), false)
        }
        let countingUp = elapsed - (target ?? 0)
        return (Int(floor(countingUp / step) * step), target != nil)
    }
}

extension Drive {
    public func countdownReading(at date: Date) -> Int {
        // Free drive can start between steps. Never exceed the advertised travel time.
        min(Int(ceil(duration)), countdown(duration - elapsed(at: date)))
    }
}
