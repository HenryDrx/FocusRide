import Foundation

/// A draft never changes the journal, starts the clock or suspends an Ambient drive.
public struct FocusDeparture: Equatable {
    public enum Step { case duration, mode, cockpit }
    public enum Mode: String, CaseIterable { case focus = "Focus", hyperfocus = "Hyperfocus" }

    public private(set) var step = Step.duration
    public private(set) var minutes: Int?
    public var task = ""
    public var mode: Mode
    public var target: TimeInterval? { minutes.map { Double($0 * 60) } }

    public init(minutes: Int? = 25, mode: Mode = .focus) {
        self.mode = mode
        setDuration(minutes)
    }

    public mutating func setDuration(_ value: Int?) {
        guard step == .duration else { return }
        minutes = value.map { (1...1440).contains($0) ? $0 : 25 }
    }

    public mutating func confirmTime() {
        guard step == .duration else { return }
        step = .mode
    }

    public mutating func getIn(hasReminderApps: Bool) {
        guard step == .mode, mode == .focus || hasReminderApps else { return }
        step = .cockpit
    }

    /// Run the same setup checks without presenting the intermediate screens.
    public func quickStartDraft(hasReminderApps: Bool) -> FocusDeparture? {
        guard step == .duration else { return nil }
        var draft = self
        draft.confirmTime()
        draft.getIn(hasReminderApps: hasReminderApps)
        return draft.step == .cockpit ? draft : nil
    }

    public mutating func back() {
        switch step {
        case .duration: break
        case .mode: step = .duration
        case .cockpit: step = .mode
        }
    }
}

extension Journal {
    public mutating func startFocus(_ draft: FocusDeparture, on route: USRoadTrip, at time: Date,
                                    reminderApps: Set<String>, pace: Double = 1, saved: SavedJourney? = nil) {
        guard draft.step == .cockpit, draft.mode == .focus || !reminderApps.isEmpty else { return }
        beginTrip(task: draft.task, target: draft.target, on: route, at: time, pace: pace,
                  lapGoal: expedition?.lapGoals?[route.info.id], saved: saved,
                  watchedApps: draft.mode == .hyperfocus ? reminderApps : nil)
    }
}
