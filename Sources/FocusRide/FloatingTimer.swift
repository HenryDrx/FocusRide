import AppKit
import SwiftUI
import Combine
import RideCore

// Identify the dashboard without relying on SwiftUI's generated window title or ID.
struct DashboardWindow: NSViewRepresentable {
    let timer: FloatingTimer?
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        timer?.dashboard = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

enum PillLayout {
    static let size = NSSize(width: 276, height: 36)
    static let clockWidth: CGFloat = 68
    static let actionSize = NSSize(width: 27, height: 32)
    static let markWidth: CGFloat = 28
    static let inset: CGFloat = 6
    static let actionsEnd = size.width - markWidth - inset

    // The visible frame already excludes the menu bar and any visible Dock,
    // including a Dock on either side of a secondary display.
    static func origin(in area: NSRect, preferred: NSPoint? = nil) -> NSPoint {
        let point = preferred ?? NSPoint(x: (area.midX - size.width / 2).rounded(), y: area.minY + 12)
        return NSPoint(x: max(area.minX, min(point.x, area.maxX - size.width)),
                       y: max(area.minY, min(point.y, area.maxY - size.height)))
    }

    static func actions(count: Int) -> NSRect {
        let width = CGFloat(count) * actionSize.width
        return NSRect(x: actionsEnd - width, y: (size.height - actionSize.height) / 2,
                      width: width, height: actionSize.height)
    }
}

private final class TimerPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private struct Press {
        let screenPoint: NSPoint
        let origin: NSPoint
        let localPoint: NSPoint
        var dragged = false
    }
    private var press: Press?
    private var timer: FloatingTimer? { delegate as? FloatingTimer }

    func cancelPress() {
        press = nil
        timer?.controls.pressing = false
    }

    // Leave the action buttons to SwiftUI. For the rest of the panel defer
    // clicks until release, even if a drag later returns to its starting point.
    override func sendEvent(_ event: NSEvent) {
        guard let timer else { super.sendEvent(event); return }
        switch event.type {
        case .leftMouseDown:
            let point = event.locationInWindow
            guard !PillLayout.actions(count: timer.actionCount).contains(point) else {
                super.sendEvent(event)
                return
            }
            press = Press(screenPoint: convertPoint(toScreen: point), origin: frame.origin, localPoint: point)
            timer.controls.pressing = true
        case .leftMouseDragged, .leftMouseUp:
            guard var press else { super.sendEvent(event); return }
            // Global coordinates stay stable as the window moves under the pointer.
            let point = convertPoint(toScreen: event.locationInWindow)
            let dx = point.x - press.screenPoint.x, dy = point.y - press.screenPoint.y
            if press.dragged || hypot(dx, dy) > 4 {
                press.dragged = true
                self.press = press
                let display = NSScreen.screens.first { $0.frame.contains(point) } ?? screen
                place(on: display, at: NSPoint(x: press.origin.x + dx, y: press.origin.y + dy))
            }
            if event.type == .leftMouseUp {
                cancelPress()
                if !press.dragged { timer.click(at: press.localPoint) }
            }
        default:
            super.sendEvent(event)
        }
    }

    func place(on screen: NSScreen?, at point: NSPoint? = nil) {
        guard let area = screen?.visibleFrame else { return }
        setFrameOrigin(PillLayout.origin(in: area, preferred: point))
    }
}

private final class TimerHost: NSHostingView<TimerPill> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor final class FloatingTimer: NSObject, NSWindowDelegate {
    final class Controls: NSResponder, ObservableObject {
        @Published private(set) var expanded = false { didSet { updateRotation() } }
        private var dismissal: Task<Void, Never>?
        private var activeMenu: NSMenu?

        @Published private(set) var page = 0
        private var rotation: Task<Void, Never>?
        private var deadline: ContinuousClock.Instant?
        private var remaining: Duration = .seconds(10)
        private var visible = false
        private var inside = false { didSet { updateRotation() } }
        fileprivate var pressing = false { didSet { updateRotation() } }
        fileprivate var running = false { didSet { updateRotation() } }

        // Preserve the unused portion of a caption's ten seconds while a
        // pointer, menu, pause or reminder holds the bar still.
        private func updateRotation() {
            guard visible && running && !inside && !expanded && !pressing else {
                if let deadline { remaining = max(.zero, ContinuousClock.now.duration(to: deadline)) }
                deadline = nil
                rotation?.cancel()
                rotation = nil
                return
            }
            guard rotation == nil else { return }
            let next = ContinuousClock.now.advanced(by: remaining)
            deadline = next
            rotation = Task { @MainActor [weak self] in
                do { try await Task.sleep(until: next, clock: .continuous) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.page += 1
                self.remaining = .seconds(10)
                self.rotation = nil
                self.updateRotation()
            }
        }

        override func mouseEntered(with event: NSEvent) {
            dismissal?.cancel()
            inside = true
            expanded = true
        }

        override func mouseExited(with event: NSEvent) {
            inside = false
            dismissSoon()
        }

        private func dismissSoon() {
            guard activeMenu == nil, expanded else { return }
            dismissal?.cancel()
            dismissal = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                self?.expanded = false
            }
        }

        func toggle() {
            dismissal?.cancel()
            expanded.toggle()
        }

        func present(_ menu: NSMenu, in view: NSView) {
            dismissal?.cancel()
            activeMenu = menu
            expanded = true
            menu.popUp(positioning: nil, at: NSPoint(x: view.bounds.maxX - 52, y: view.bounds.maxY + 3), in: view)
            activeMenu = nil
            // The menu can consume the exit when the pointer moves into it.
            inside = view.window?.frame.contains(NSEvent.mouseLocation) == true
            if !inside { dismissSoon() }
        }

        func reset(visible: Bool) {
            self.visible = false
            dismissal?.cancel()
            activeMenu?.cancelTracking()
            inside = false
            expanded = false
            page = 0
            remaining = .seconds(10)
            self.visible = visible
            updateRotation()
        }
    }
    let controls = Controls()
    private weak var model: RideModel?
    fileprivate weak var dashboard: NSView? {
        didSet { refreshAfterWindowChange() }
    }
    private let panel: TimerPanel
    private var subscriptions = Set<AnyCancellable>()
    private var requestedID: UUID?
    private var visibleID: UUID?

    init(model: RideModel) {
        self.model = model
        panel = TimerPanel(contentRect: NSRect(origin: .zero, size: PillLayout.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
        panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        let content = TimerHost(rootView: TimerPill(model: model, controls: controls))
        content.sizingOptions = []
        panel.contentView = content
        // One persistent tracking area covers the entire bar as the buttons appear and disappear.
        content.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways,
            .inVisibleRect, .enabledDuringMouseDrag], owner: controls, userInfo: nil))
        model.$journal.map { $0.expedition?.session?.runningSince != nil || $0.active?.runningSince != nil }
            .combineLatest(model.$reminderVisible)
            .map { running, reminder in running && !reminder }
            .removeDuplicates()
            .sink { [weak self] in self?.controls.running = $0 }
            .store(in: &subscriptions)
        model.$journal.map { $0.expedition?.session?.id ?? $0.active?.id }.removeDuplicates()
            .combineLatest(model.$menuOnly, model.$hiddenPillSession)
            .sink { [weak self] id, menuOnly, hidden in
                self?.requestedID = menuOnly || hidden == id ? nil : id
                self?.refreshAfterWindowChange()
            }.store(in: &subscriptions)
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                     NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSWindow.willBeginSheetNotification, NSWindow.didEndSheetNotification,
                     NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
                     NSWindow.willCloseNotification] {
            NotificationCenter.default.publisher(for: name)
                .sink { [weak self] _ in self?.refreshAfterWindowChange() }.store(in: &subscriptions)
        }
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.fitScreen() }.store(in: &subscriptions)
    }
    private func refreshAfterWindowChange() {
        // Read the settled key window after AppKit completes a transfer or close.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let window = self.dashboard?.window
            let foreground = NSApp.isActive && window?.isVisible == true && window?.isMiniaturized == false &&
                (window?.isKeyWindow == true || window?.attachedSheet != nil)
            self.show(id: foreground ? nil : self.requestedID)
        }
    }
    private func show(id: UUID?) {
        guard id != visibleID else { return }
        panel.cancelPress()
        controls.reset(visible: id != nil)
        visibleID = id
        guard id != nil else { panel.orderOut(nil); return }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        panel.place(on: screen)
        panel.orderFrontRegardless()
    }
    private func fitScreen() {
        guard visibleID != nil else { return }
        panel.place(on: panel.screen ?? NSScreen.main, at: panel.frame.origin)
    }

    fileprivate var actionCount: Int {
        controls.expanded ? (model?.session == nil ? 2 : 3) : 0
    }

    fileprivate func click(at point: NSPoint) {
        guard point.y >= 1 && point.y < PillLayout.size.height - 1 else { return }
        if point.x < PillLayout.clockWidth { controls.toggle() }
        else if point.x >= PillLayout.clockWidth + 1 && point.x < PillLayout.actions(count: actionCount).minX {
            openDashboard()
        }
    }

    func showMore() {
        guard let model, let view = panel.contentView, visibleID != nil else { return }
        let menu = NSMenu()
        func detail(_ text: String) {
            menu.addItem(withTitle: text, action: nil, keyEquivalent: "").isEnabled = false
        }
        func command(_ name: String, _ action: Selector) {
            menu.addItem(withTitle: name, action: action, keyEquivalent: "").target = self
        }
        if let route = model.tripRoute, let session = model.session {
            if !session.task.isEmpty { detail(session.task) }
            let p = session.position(on: route, at: model.now)
            detail(route.info.name + " · " + miles(session.drivenMeters(on: route, at: model.now)) + " driven")
            detail(route.progress(at: p).next.map { "Toward " + $0.place.name } ?? "Parked at " + route.road.destination.name)
        } else if let drive = model.journal.active {
            detail(drive.road.origin.name + " → " + drive.road.destination.name)
            detail(miles(drive.road.meters * (1 - drive.fraction(at: model.now))) + " remaining")
        }
        menu.addItem(.separator())
        command("Open FocusRide", #selector(openDashboard))
        command("Hide", #selector(hideTimer))
        command("Menu bar only", #selector(useMenuBar))
        controls.present(menu, in: view)
    }
    @objc private func openDashboard() { model?.openDashboard?() }
    @objc private func hideTimer() { model?.hiddenPillSession = visibleID }
    @objc private func useMenuBar() { model?.menuOnly = true }
}

extension RideModel {
    func floatingPair(page: Int, reminder: Bool) -> (value: String, label: String) {
        if let session {
            let clock = tripClock(session, at: now)
            if reminder { return (clock, session.task.isEmpty ? "Back to focus?" : "Return to " + session.task) }
            guard let route = tripRoute else { return (clock, session.task.isEmpty ? "FocusRide" : session.task) }
            let leg = JourneyReading(session, on: route, at: now)
            let road = route.info.name.isEmpty ? "FocusRide" : route.info.name
            switch page % (leg.eta == nil ? 2 : 3) {
            case 1:
                let name = leg.lap.map { "Lap \($0) · " + road } ?? road
                return (miles(session.drivenMeters(on: route, at: now)), name)
            case 2:
                if let eta = leg.eta, let next = leg.next { return (eta, "To " + next) }
            default: break
            }
            return (clock, session.task.isEmpty ? road : session.task)
        }
        guard let drive = journal.active else { return ("", "FocusRide") }
        let destination = drive.road.destination.name
        let value = page.isMultiple(of: 2) ? clockText(drive.countdownReading(at: now))
            : miles(drive.road.meters * drive.fraction(at: now))
        return (value, destination.isEmpty ? "Free drive" : "To " + destination)
    }
}

private struct TimerPill: View {
    @ObservedObject var model: RideModel
    @ObservedObject var controls: FloatingTimer.Controls
    private var drive: Drive? { model.journal.active }
    private var session: TripSession? { model.session }
    private var paused: Bool { session.map { $0.runningSince == nil } ?? (drive?.runningSince == nil) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var fill: Double? {
        if let session { return session.target.map { min(1, session.elapsed(at: model.now) / $0) } }
        return drive?.fraction(at: model.now)
    }
    var body: some View {
        let pair = model.floatingPair(page: controls.page, reminder: model.reminderVisible)
        HStack(spacing: 0) {
            Button(action: controls.toggle) {
                Text(pair.value)
                    .font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 6)
                    .frame(width: PillLayout.clockWidth, height: 34).contentShape(Rectangle())
            }
            .accessibilityLabel(controls.expanded ? "Hide timer controls" : "Show timer controls")
            .accessibilityValue(paused ? "Paused, " + pair.value : pair.value)
            Rectangle().fill(.secondary.opacity(0.35)).frame(width: 1, height: 15)
            Button { model.openDashboard?() } label: {
                ZStack(alignment: .leading) {
                    Text(pair.label)
                        .lineLimit(1).truncationMode(.tail)
                        .foregroundStyle(model.reminderVisible ? Color.orange : Color.primary)
                        .id(controls.page)
                        .transition(.opacity)
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: controls.page)
                .padding(.leading, 9).padding(.trailing, 4)
                .frame(maxWidth: .infinity, alignment: .leading).frame(height: 34).contentShape(Rectangle())
            }
            .accessibilityHint("Open FocusRide")
            if controls.expanded {
                control(paused ? "Resume" : "Pause", paused ? "play.fill" : "pause.fill") {
                    if model.session != nil { model.pauseTrip() } else { model.pauseResume() }
                }
                if session != nil {
                    control("Finish focus", "stop.fill") { model.parkTrip() }
                }
                control("More", "ellipsis") { model.floatingTimer?.showMore() }
            }
            Group {
                if paused && !controls.expanded { Image(systemName: "pause.fill") }
                else { BendMark.image }
            }
            .frame(width: PillLayout.markWidth, height: 32)
            .accessibilityHidden(true)
        }
        .padding(.trailing, PillLayout.inset)
        .font(.callout).buttonStyle(.plain)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack(alignment: .leading) {
                Rectangle().fill(.ultraThinMaterial)
                if let fill { GeometryReader { geo in (model.reminderVisible ? Color.orange : Color.accentColor).opacity(0.16).frame(width: geo.size.width * fill) } }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.secondary.opacity(0.28)))
    }

    private func control(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .frame(width: PillLayout.actionSize.width, height: PillLayout.actionSize.height).contentShape(Rectangle())
        }
        .accessibilityLabel(label).help(label)
    }
}
