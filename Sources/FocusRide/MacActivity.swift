import AppKit
import Combine
import RideCore

/// Local presence only. No keyboard events, window contents or app history
/// are captured. An identifier is compared only when exclusions are enabled.
@MainActor final class MacActivity {
    private var awayReasons = Set<Notification.Name>()
    private var observers = Set<AnyCancellable>()
    private var activity: NSObjectProtocol?

    var away: Bool { !awayReasons.isEmpty }
    var idleSeconds: TimeInterval {
        if let anyInput = CGEventType(rawValue: UInt32.max) {
            return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        }
        return [CGEventType.keyDown, .mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel, .leftMouseDragged]
            .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? .infinity
    }

    func observe(onChange: @escaping () -> Void, onQuit: @escaping () -> Void) {
        let center = NSWorkspace.shared.notificationCenter
        let transitions = [
            (NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification),
            (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification),
            (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification)
        ]
        for (leave, back) in transitions {
            for event in [leave, back] {
                center.publisher(for: event).receive(on: RunLoop.main).sink { [weak self] _ in
                    if event == leave { self?.awayReasons.insert(leave) }
                    else { self?.awayReasons.remove(leave) }
                    onChange()
                }.store(in: &observers)
            }
        }
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { _ in onQuit() }.store(in: &observers)
    }

    // Keep the existing one-second timer responsive behind other applications.
    // System sleep is still allowed.
    func setCounting(_ counting: Bool) {
        if counting && activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                               reason: "Timing an Ambient drive")
        } else if !counting, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }
}

extension AmbientStatus {
    var title: String {
        switch self {
        case .off: return "Parked"
        case .awaitingConsent: return "Saved progress"
        case .running: return "Live"
        case .paused: return "Paused"
        case .idle: return "Paused · Idle"
        case .excludedApp: return "Paused · Excluded app"
        case .manualRide: return "Paused · Manual ride"
        case .away: return "Paused · Away"
        }
    }
}
