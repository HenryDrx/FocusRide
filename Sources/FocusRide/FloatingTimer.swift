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

private final class TimerPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class TimerHost: NSHostingView<TimerPill> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor final class FloatingTimer: NSObject, NSWindowDelegate {
    final class Controls: NSResponder, ObservableObject {
        @Published private(set) var expanded = false
        private var dismissal: Task<Void, Never>?
        private var activeMenu: NSMenu?

        override func mouseEntered(with event: NSEvent) {
            dismissal?.cancel()
            expanded = true
        }

        override func mouseExited(with event: NSEvent) { dismissSoon() }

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
            if view.window?.frame.contains(NSEvent.mouseLocation) != true { dismissSoon() }
        }

        func reset() {
            dismissal?.cancel()
            activeMenu?.cancelTracking()
            expanded = false
        }
    }
    let controls = Controls()
    private weak var model: RideModel?
    fileprivate weak var dashboard: NSView? {
        didSet { refreshAfterWindowChange() }
    }
    private let panel: NSPanel
    private var subscriptions = Set<AnyCancellable>()
    private var requestedID: UUID?
    private var visibleID: UUID?

    init(model: RideModel) {
        self.model = model
        let size = NSSize(width: 276, height: 36)
        panel = TimerPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
        panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = true; panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        let screen = NSScreen.main?.visibleFrame ?? .init(x: 0, y: 0, width: 1200, height: 800)
        let stored = UserDefaults.standard.string(forKey: "FocusRidePillOrigin").map(NSPointFromString)
        panel.setFrameOrigin(stored ?? NSPoint(x: screen.maxX - size.width - 22, y: screen.maxY - 62))
        panel.delegate = self
        let content = TimerHost(rootView: TimerPill(model: model, controls: controls))
        content.sizingOptions = []
        panel.contentView = content
        // One persistent tracking area covers the clock, buttons and native drag view.
        content.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways,
            .inVisibleRect, .enabledDuringMouseDrag], owner: controls, userInfo: nil))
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
        controls.reset()
        guard let id else { panel.orderOut(nil); visibleID = nil; return }
        visibleID = id; fitScreen(); panel.orderFrontRegardless()
    }
    private func fitScreen() {
        guard let screen = NSScreen.screens.max(by: { intersection($0) < intersection($1) }) else { return }
        let area = screen.visibleFrame, frame = panel.frame
        panel.setFrameOrigin(.init(x: max(area.minX, min(frame.minX, area.maxX - frame.width)),
                                   y: max(area.minY, min(frame.minY, area.maxY - frame.height))))
    }
    private func intersection(_ screen: NSScreen) -> CGFloat {
        let r = panel.frame.intersection(screen.visibleFrame)
        return r.isNull ? 0 : r.width * r.height
    }
    func windowDidMove(_ notification: Notification) {
        UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: "FocusRidePillOrigin")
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
            detail(route.info.name + " · " + miles(route.totalMeters(at: p) - route.totalMeters(at: session.startPosition)) + " driven")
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

private struct TimerPill: View {
    @ObservedObject var model: RideModel
    @ObservedObject var controls: FloatingTimer.Controls
    private var drive: Drive? { model.journal.active }
    private var session: TripSession? { model.session }
    private var paused: Bool { session.map { $0.runningSince == nil } ?? (drive?.runningSince == nil) }
    private var title: String {
        if model.reminderVisible, let session {
            return session.task.isEmpty ? "Back to focus?" : "Return to " + session.task
        }
        if let session { return session.task.isEmpty ? model.tripRoute?.info.name ?? "FocusRide" : session.task }
        return drive?.road.destination.name ?? "FocusRide"
    }
    private var fill: Double? {
        if let session { return session.target.map { min(1, session.elapsed(at: model.now) / $0) } }
        return drive?.fraction(at: model.now)
    }
    private var clock: String {
        session.map { tripClock($0, at: model.now) } ?? clockText(drive?.countdownReading(at: model.now) ?? 0)
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: controls.toggle) {
                Text(clock)
                    .font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 6)
                    .frame(width: 68, height: 34).contentShape(Rectangle())
            }
            .accessibilityLabel(controls.expanded ? "Hide timer controls" : "Show timer controls")
            .accessibilityValue(paused ? "Paused, " + clock : clock)
            Rectangle().fill(.secondary.opacity(0.35)).frame(width: 1, height: 15)
            Button { model.openDashboard?() } label: {
                Text(title).lineLimit(1).truncationMode(.tail)
                    .foregroundStyle(model.reminderVisible ? Color.orange : Color.primary)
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
            PillDragHandle(paused: paused && !controls.expanded).frame(width: 28, height: 32)
        }
        .padding(.trailing, 6)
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
                .frame(width: 27, height: 32).contentShape(Rectangle())
        }
        .accessibilityLabel(label).help(label)
    }
}

private struct PillDragHandle: NSViewRepresentable {
    let paused: Bool
    func makeNSView(context: Context) -> Handle {
        let view = Handle()
        view.imageScaling = .scaleProportionallyDown
        view.toolTip = "Drag timer"
        view.setAccessibilityLabel("Drag timer")
        return view
    }
    func updateNSView(_ view: Handle, context: Context) {
        view.image = NSImage(systemSymbolName: paused ? "pause.fill" : "steeringwheel", accessibilityDescription: "Drag timer")
    }
    final class Handle: NSImageView {
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
}
