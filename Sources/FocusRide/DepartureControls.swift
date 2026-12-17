import SwiftUI
import RideCore

/// Each notch is five minutes. The readout opens the exact time editor.
struct TimeRuler: View {
    let minutes: Int?
    let choose: (Int) -> Void
    private let labels = [5, 30, 60, 90, 120]
    private var value: Int { min(120, max(5, minutes ?? 25)) }
    private var selection: Int? {
        guard let minutes, (5...120).contains(minutes) else { return nil }
        return minutes
    }

    var body: some View {
        GeometryReader { geo in
            let span = max(1, geo.size.width - 24)
            ZStack(alignment: .topLeading) {
                ForEach(1...24, id: \.self) { tick in
                    let minute = tick * 5
                    let x = 12 + span * CGFloat(minute - 5) / 115
                    let major = labels.contains(minute)
                    Capsule().fill(.white.opacity(major ? 0.95 : 0.55))
                        .frame(width: 1.5, height: major ? 21 : 11)
                        .position(x: x, y: 16)
                    if major {
                        Text(String(minute))
                            .font(.system(size: 12, weight: .medium)).monospacedDigit()
                            .foregroundStyle(DriveInk.secondary).position(x: x, y: 44)
                    }
                }
                if let selection {
                    Capsule().fill(DriveInk.sun).frame(width: 4, height: 32)
                        .shadow(color: DriveInk.sun.opacity(0.55), radius: 5)
                        .position(x: 12 + span * CGFloat(selection - 5) / 115, y: 16)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let fraction = max(0, min(1, (drag.location.x - 12) / span))
                let next = 5 + Int((fraction * 23).rounded()) * 5
                if minutes != next { choose(next) }
            })
        }
        .frame(height: 54)
        .focusable()
        .onKeyPress(.leftArrow) { choose(max(5, value - 5)); return .handled }
        .onKeyPress(.rightArrow) { choose(min(120, value + 5)); return .handled }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Focus duration")
        .accessibilityValue(minutes.map { "\($0) minutes" } ?? "Untimed")
        .accessibilityAdjustableAction { action in
            choose(max(5, min(120, value + (action == .increment ? 5 : -5))))
        }
    }
}

struct ModePicker: View {
    @Binding var draft: FocusDeparture
    let appCount: Int
    let chooseApps: () -> Void
    private var needsApps: Bool { draft.mode == .hyperfocus && appCount == 0 }
    @FocusState private var enteringTask: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            Button { draft.back() } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold))
                    Text(draft.minutes.map { "\($0) min" } ?? "Untimed")
                }.font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(DriveInk.light).frame(height: 28)
            }
            .buttonStyle(.plain).keyboardShortcut(.cancelAction).help("Back to duration")

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 0) {
                    ForEach(FocusDeparture.Mode.allCases, id: \.self) { mode in
                        let selected = mode == draft.mode
                        Button { draft.mode = mode } label: {
                            HStack(spacing: 6) {
                                Image(systemName: mode == .focus ? "scope" : "moon.fill")
                                Text(mode.rawValue)
                            }
                            .font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            .frame(maxWidth: .infinity).frame(height: 40)
                            .foregroundStyle(selected ? DriveInk.night : DriveInk.light)
                            .background(selected ? DriveInk.light : Color.clear, in: Capsule())
                            .contentShape(Capsule())
                        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }.padding(4).driveGlass()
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
                }.font(.system(size: 14, weight: .medium))
                    .foregroundStyle(DriveInk.light).multilineTextAlignment(.leading)
                    .frame(height: 36, alignment: .topLeading)
            }
            HStack(spacing: 10) {
                Image(systemName: "pencil").foregroundStyle(DriveInk.secondary)
                TextField("Task", text: $draft.task, prompt: Text("Add a task (optional)").foregroundColor(DriveInk.secondary))
                    .textFieldStyle(.plain).font(.system(size: 15)).focused($enteringTask)
                    .accessibilityLabel("Task").onSubmit(advance)
            }.padding(.horizontal, 15).frame(height: 46).driveGlass(radius: 13)
                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(enteringTask ? DriveInk.sun : .clear))
                .padding(.bottom, 6)

            Button(action: advance) {
                Label(needsApps ? "Choose apps" : "Get in", systemImage: needsApps ? "plus" : "car.side.fill")
            }.buttonStyle(FocusButton()).keyboardShortcut(.defaultAction)
        }
        .foregroundStyle(DriveInk.light)
    }

    private func advance() {
        if needsApps { chooseApps() }
        else { draft.getIn(hasReminderApps: appCount > 0) }
    }
}
