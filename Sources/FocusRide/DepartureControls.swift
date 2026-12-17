import SwiftUI
import RideCore

/// A five-minute scale for quick adjustments. Click the large time above it
/// for exact minutes, longer sessions, or no time limit.
struct TimeRuler: View {
    let minutes: Int?
    let choose: (Int) -> Void
    private let labels = [5, 15, 30, 45, 60, 75, 90, 105, 120]
    private var value: Int { min(120, max(5, minutes ?? 25)) }

    var body: some View {
        GeometryReader { geo in
            let span = max(1, geo.size.width - 26)
            ZStack(alignment: .topLeading) {
                ForEach(1...24, id: \.self) { tick in
                    let minute = tick * 5
                    let x = 13 + span * CGFloat(minute - 5) / 115
                    let isMajor = labels.contains(minute)
                    Capsule().fill(Ink.line)
                        .frame(width: 2, height: isMajor ? 16 : 9).position(x: x, y: 11)
                    if isMajor {
                        Text(String(minute))
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(Ink.muted).position(x: x, y: 34)
                    }
                }
                if let minutes, (5...120).contains(minutes) {
                    Capsule().fill(Ink.blue).frame(width: 6, height: 24)
                        .position(x: 13 + span * CGFloat(minutes - 5) / 115, y: 11)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let fraction = max(0, min(1, (drag.location.x - 13) / span))
                let next = 5 + Int((fraction * 23).rounded()) * 5
                if minutes != next { choose(next) }
            })
        }
        .frame(height: 42)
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

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button { draft.back() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                        Text(draft.minutes.map { "\($0) min" } ?? "Untimed")
                    }.font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.blue)
                }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction)
                .help("Back to duration")
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    ForEach(FocusDeparture.Mode.allCases, id: \.self) { mode in
                        let selected = mode == draft.mode
                        Button { draft.mode = mode } label: {
                            Label(mode.rawValue, systemImage: mode == .focus ? "scope" : "moon.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .padding(.horizontal, 14).frame(height: 35)
                                .foregroundStyle(selected ? .white : Ink.muted)
                                .background(selected ? Ink.forest : Color.clear, in: Capsule())
                                .contentShape(Capsule())
                        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }.padding(3).background(Ink.paper, in: Capsule())
            }
            HStack(spacing: 5) {
                if draft.mode == .focus {
                    Text("A quiet drive without app reminders.")
                } else if needsApps {
                    Text("Choose apps that should trigger a reminder after 15 seconds.")
                } else {
                    Text("A reminder after 15 seconds in")
                    Button(appCount == 1 ? "1 selected app" : "\(appCount) selected apps", action: chooseApps)
                        .buttonStyle(.link)
                }
                Spacer(minLength: 0)
            }.font(.system(size: 13)).foregroundStyle(Ink.muted)
            HStack(spacing: 12) {
                TextField("Add a task (optional)", text: $draft.task)
                    .textFieldStyle(.plain).font(.system(size: 14))
                    .padding(.horizontal, 14).frame(height: 43)
                    .background(Ink.paper, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityLabel("Task")
                Button {
                    if needsApps { chooseApps() }
                    else { draft.getIn(hasReminderApps: appCount > 0) }
                } label: {
                    Label(needsApps ? "Choose apps" : "Get in", systemImage: needsApps ? "plus" : "car.side.fill")
                }.buttonStyle(FocusButton()).keyboardShortcut(.defaultAction)
            }
        }
    }
}
