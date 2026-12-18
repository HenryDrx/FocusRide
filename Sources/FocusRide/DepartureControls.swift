import SwiftUI
import RideCore

/// AppKit routes wheel events only to the view under the pointer.
struct TimeRuler: NSViewRepresentable {
    let minutes: Int?
    let choose: (Int) -> Void

    func makeNSView(context: Context) -> Scale {
        let view = Scale()
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.slider)
        view.setAccessibilityLabel("Focus duration")
        view.focusRingType = .exterior
        return view
    }

    func updateNSView(_ view: Scale, context: Context) {
        view.choose = choose
        if view.ruler.minutes != minutes { view.ruler = DurationRuler(minutes: minutes) }
        view.updateAccessibility()
    }

    final class Scale: NSView {
        var ruler = DurationRuler(minutes: nil) { didSet { needsDisplay = true } }
        var choose: ((Int) -> Void)?
        private var lastX: CGFloat?
        private var settle: Task<Void, Never>?

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }
        override var focusRingMaskBounds: NSRect { bounds }
        override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill() }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }

        override func draw(_ dirtyRect: NSRect) {
            let center = bounds.midX
            let accent = NSColor(AtlasInk.vermilion)
            func tick(_ x: CGFloat, width: CGFloat, height: CGFloat, color: NSColor) {
                color.setFill()
                let rect = NSRect(x: x - width / 2, y: 16 - height / 2, width: width, height: height)
                NSBezierPath(roundedRect: rect, xRadius: width / 2, yRadius: width / 2).fill()
            }
            func label(_ minute: Int, x: CGFloat, selected: Bool) {
                let font = NSFont.monospacedDigitSystemFont(ofSize: selected ? 15 : 13, weight: selected ? .bold : .medium)
                let text = NSAttributedString(string: String(minute), attributes: [
                    .font: font, .foregroundColor: NSColor(selected ? AtlasInk.vermilion : AtlasInk.muted)
                ])
                let size = text.size()
                guard x >= size.width / 2, x <= bounds.width - size.width / 2 else { return }
                text.draw(at: NSPoint(x: x - size.width / 2, y: 44 - size.height / 2))
            }

            for minute in ruler.ticks {
                let x = ruler.x(for: minute, width: bounds.width)
                guard x >= 1, x <= bounds.width - 1 else { continue }
                let major = minute.isMultiple(of: 5)
                let distance = abs(x - center)
                if ruler.minutes == nil || distance > 3 {
                    tick(x, width: major ? 1.8 : 1.3, height: major ? 22 : 12,
                         color: NSColor(major ? AtlasInk.ink : AtlasInk.muted))
                }
                // Keep the center clear even between major ticks or with four-digit values.
                if major && (ruler.minutes == nil || distance >= 37) { label(minute, x: x, selected: false) }
            }
            if let minutes = ruler.minutes {
                tick(center, width: 3.5, height: 32, color: accent)
                label(minutes, x: center, selected: true)
            }
        }

        private func change(_ update: (inout DurationRuler) -> Void) {
            let previous = ruler.minutes
            update(&ruler)
            guard let minutes = ruler.minutes, minutes != previous else { return }
            choose?(minutes)
            NSAccessibility.post(element: self, notification: .valueChanged)
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            settle?.cancel()
            lastX = event.locationInWindow.x
        }

        override func mouseDragged(with event: NSEvent) {
            guard let lastX else { return }
            let x = event.locationInWindow.x
            change { $0.slide(points: x - lastX, width: bounds.width) }
            self.lastX = x
        }

        override func mouseUp(with event: NSEvent) {
            mouseDragged(with: event)
            lastX = nil
            ruler.snap()
        }

        override func scrollWheel(with event: NSEvent) {
            guard lastX == nil, event.momentumPhase.isEmpty else { return }
            let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
            let delta = abs(dx) > abs(dy) ? dx : dy
            settle?.cancel()
            if !event.hasPreciseScrollingDeltas {
                change { $0.move(minutes: -delta); $0.snap() }
                return
            }
            change { $0.slide(points: delta, width: bounds.width) }
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                ruler.snap()
            } else {
                settle = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(140))
                    if !Task.isCancelled { self?.ruler.snap() }
                }
            }
        }

        private func step(_ amount: Double) {
            settle?.cancel()
            change { $0.snap(); $0.move(minutes: amount); $0.snap() }
        }

        override func keyDown(with event: NSEvent) {
            switch event.specialKey {
            case .leftArrow: step(-5)
            case .rightArrow: step(5)
            default: super.keyDown(with: event)
            }
        }

        func updateAccessibility() {
            setAccessibilityMinValue(ruler.limits.lowerBound)
            setAccessibilityMaxValue(ruler.limits.upperBound)
            setAccessibilityValue(ruler.minutes)
            setAccessibilityValueDescription(ruler.minutes.map { "\($0) minutes" } ?? "Untimed")
        }

        override func accessibilityPerformIncrement() -> Bool { step(5); return true }
        override func accessibilityPerformDecrement() -> Bool { step(-5); return true }
    }
}

struct ModePicker<Heading: View>: View {
    @Binding var draft: FocusDeparture
    let appCount: Int
    let compact: Bool
    let chooseApps: () -> Void
    @ViewBuilder let heading: () -> Heading
    private var needsApps: Bool { draft.mode == .hyperfocus && appCount == 0 }
    @FocusState private var enteringTask: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 15 : 22) {
            Button { draft.back() } label: {
                Label(draft.minutes.map { "\($0) min" } ?? "Untimed", systemImage: "chevron.left")
                    .font(.system(size: 14, weight: .medium)).frame(height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).keyboardShortcut(.cancelAction).help("Back to duration")
            .accessibilityLabel("Back to duration")
            heading()
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 0) {
                    ForEach(FocusDeparture.Mode.allCases, id: \.self) { mode in
                        let selected = mode == draft.mode
                        Button { draft.mode = mode } label: {
                            HStack(spacing: 6) {
                                Image(systemName: mode == .focus ? "scope" : "moon").accessibilityHidden(true)
                                Text(mode.rawValue)
                            }
                            .font(.system(size: 14, weight: .medium)).lineLimit(1)
                            .frame(maxWidth: .infinity).frame(height: 39)
                            .foregroundStyle(selected ? AtlasInk.paper : AtlasInk.ink)
                            .background(selected ? AtlasInk.cypress : .clear, in: RoundedRectangle(cornerRadius: 7))
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }.padding(3).background(AtlasInk.cypress.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
                Group {
                    if draft.mode == .focus {
                        Text("Focus without app reminders.")
                    } else if needsApps {
                        Text("Get a reminder after 15 seconds in an app you choose.")
                    } else {
                        Button(action: chooseApps) {
                            Text("Remind me after 15 seconds in ") +
                            Text(appCount == 1 ? "1 selected app" : "\(appCount) selected apps").underline()
                        }.buttonStyle(.plain)
                    }
                }.font(.system(size: 14)).foregroundStyle(AtlasInk.muted)
                    .multilineTextAlignment(.leading).frame(height: 38, alignment: .topLeading)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Task (optional)").font(.system(size: 14, weight: .medium))
                TextField("Task", text: $draft.task, prompt: Text("What are you working on?").foregroundColor(AtlasInk.muted))
                    .textFieldStyle(.plain).font(.system(size: 15)).focused($enteringTask)
                    .accessibilityLabel("Task").onSubmit(advance)
                    .padding(.horizontal, 13).frame(height: 42)
                    .background(.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(enteringTask ? AtlasInk.cypress : AtlasInk.muted, lineWidth: enteringTask ? 2 : 1))
            }
            Button(needsApps ? "Choose apps" : "Get in", action: advance)
                .buttonStyle(AtlasButton()).keyboardShortcut(.defaultAction)
                .padding(.top, compact ? 2 : 12)
        }
    }

    private func advance() {
        if needsApps { chooseApps() }
        else { draft.getIn(hasReminderApps: appCount > 0) }
    }
}
