import AppKit
import SwiftUI
import Combine
import RideCore

@MainActor final class FloatingTimer: NSObject, NSWindowDelegate {
    private let panel: NSPanel
    private var subscriptions = Set<AnyCancellable>()
    private var expanded = false
    private var visibleID: UUID?
    private let compactSize = NSSize(width: 276, height: 36)

    init(model: RideModel) {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
        panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = true; panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.setContentSize(compactSize)
        let screen = NSScreen.main?.visibleFrame ?? .init(x: 0, y: 0, width: 1200, height: 800)
        let stored = UserDefaults.standard.string(forKey: "FocusRidePillOrigin").map(NSPointFromString)
        panel.setFrameOrigin(stored ?? NSPoint(x: screen.maxX - compactSize.width - 22, y: screen.maxY - 62))
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: TimerPill(model: model, resize: { [weak self] open in self?.resize(open) }))
        model.$journal.map { $0.expedition?.session?.id ?? $0.active?.id }.removeDuplicates()
            .combineLatest(model.$menuOnly, model.$hiddenPillSession)
            .sink { [weak self] id, menuOnly, hidden in
                DispatchQueue.main.async { self?.show(id: menuOnly || hidden == id ? nil : id) }
            }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.fitScreen() }.store(in: &subscriptions)
    }
    private func show(id: UUID?) {
        guard let id else { panel.orderOut(nil); visibleID = nil; return }
        if visibleID != id { resize(false) }
        visibleID = id; fitScreen(); panel.orderFrontRegardless()
    }
    private func resize(_ open: Bool) {
        guard expanded != open else { return }
        expanded = open
        let frame = panel.frame
        let size = open ? NSSize(width: 322, height: 124) : compactSize
        panel.setFrame(NSRect(x: frame.minX, y: frame.maxY-size.height, width: size.width, height: size.height), display: true)
        fitScreen()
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
        let origin = NSPoint(x: panel.frame.minX, y: panel.frame.maxY - compactSize.height)
        UserDefaults.standard.set(NSStringFromPoint(origin), forKey: "FocusRidePillOrigin")
    }
}

private struct TimerPill: View {
    @ObservedObject var model: RideModel
    let resize: (Bool) -> Void
    @State private var expanded = false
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
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button { setExpanded(!expanded) } label: {
                    Text(session.map { tripClock($0, at: model.now) } ?? clockText(drive?.remaining(at: model.now) ?? 0))
                        .font(.system(.body, design: .rounded).weight(.semibold)).monospacedDigit()
                }.accessibilityLabel("Show timer controls")
                Rectangle().fill(.secondary.opacity(0.35)).frame(width: 1, height: 15)
                Button(title) { model.openDashboard?() }.foregroundStyle(model.reminderVisible ? Color.orange : Color.primary).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                PillDragHandle(paused: paused).frame(width: 18, height: 18)
            }
            if expanded {
                if let route = model.tripRoute, let session {
                    let p = session.position(on: route, at: model.now), reading = route.progress(at: p)
                    Text(route.info.name + " · " + miles(route.totalMeters(at: p) - route.totalMeters(at: session.startPosition)) + " driven").lineLimit(1)
                    Text(reading.next.map { "Toward " + $0.place.name } ?? "Parked at " + route.road.destination.name).lineLimit(1)
                } else if let drive { Text("To " + drive.road.destination.name).lineLimit(1) }
                HStack {
                    Button(paused ? "Resume" : "Pause") { if session != nil { model.pauseTrip() } else { model.pauseResume() } }
                    if session != nil { Button("Finish focus") { model.parkTrip() } }
                    Spacer()
                    Button("Hide") { model.hiddenPillSession = session?.id ?? drive?.id }
                }.buttonStyle(.bordered)
            }
        }.font(.callout).buttonStyle(.plain).padding(.horizontal, 13)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack(alignment: .leading) {
                    Rectangle().fill(.ultraThinMaterial)
                    if let fill { GeometryReader { geo in (model.reminderVisible ? Color.orange : Color.accentColor).opacity(0.16).frame(width: geo.size.width * fill) } }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.secondary.opacity(0.28)))
            .onHover { setExpanded($0) }
            .onChange(of: model.menuOnly) { _,_ in setExpanded(false) }
            .onChange(of: model.hiddenPillSession) { _,_ in setExpanded(false) }
            .onChange(of: session?.id ?? drive?.id) { _,_ in setExpanded(false) }
    }
    private func setExpanded(_ value: Bool) { expanded = value; resize(value) }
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
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
}
