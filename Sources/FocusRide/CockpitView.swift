import SwiftUI
import RideCore

/// The illustration is a stationary interior. All instruments and the ignition
/// are native controls, positioned in the artwork's 1536 × 1024 coordinate space.
struct CockpitView: View {
    let draft: FocusDeparture
    let road: String
    let error: String?
    let back: () -> Void
    let start: () -> Void

    private static let interior = JourneyCatalog.asset("Cockpit", extension: "png")
        .flatMap { NSImage(contentsOf: $0) }
    private var task: String { draft.task.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        GeometryReader { geo in
            // Keep the hub visible on wide displays and crop the side windows on tall ones.
            let height = geo.size.height
            let width = geo.size.width
            let scale = max(height / 1024, min(width, height * 1.94) / 1536)
            let artWidth = 1536 * scale
            let artHeight = 1024 * scale
            let top = (height - artHeight) * 0.88
            let left = (width - artWidth) / 2
            ZStack {
                Color(red: 0.035, green: 0.06, blue: 0.09)
                if let interior = Self.interior {
                    Image(nsImage: interior).resizable()
                        .frame(width: artWidth, height: artHeight)
                        .position(x: width / 2, y: top + artHeight / 2)
                        .accessibilityHidden(true)
                }
                timeGauge(scale)
                    .position(x: left + 595 * scale, y: top + 670 * scale)
                modeGauge(scale)
                    .position(x: left + 941 * scale, y: top + 670 * scale)
                Button(action: start) {
                    VStack(spacing: 6 * scale) {
                        Image(systemName: "power")
                            .font(.system(size: 39 * scale, weight: .medium))
                        Text("START").tracking(2 * scale)
                            .font(.system(size: 29 * scale, weight: .semibold, design: .rounded))
                    }.frame(width: 190 * scale, height: 190 * scale).contentShape(Circle())
                }.buttonStyle(IgnitionStyle())
                    .keyboardShortcut(.defaultAction)
                    .accessibilityLabel("Start " + draft.mode.rawValue)
                    .help("Start the engine and focus timer")
                    .position(x: left + 763 * scale, y: top + 846 * scale)
                VStack(spacing: 12) {
                    ZStack {
                        HStack {
                            Button(action: back) {
                                Label("Back", systemImage: "chevron.left")
                                    .padding(.horizontal, 15).frame(height: 36)
                                    .background(.black.opacity(0.55), in: Capsule())
                            }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                            Spacer()
                        }
                        HStack(spacing: 9) {
                            Image(systemName: task.isEmpty ? "road.lanes" : "scope")
                            Text(task.isEmpty ? road : task).lineLimit(1)
                        }.padding(.horizontal, 18).frame(height: 36)
                            .background(.black.opacity(0.55), in: Capsule())
                            .frame(maxWidth: width - 320)
                    }.font(.system(size: 14, weight: .medium))
                    if let error {
                        Text(error).padding(12).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 14))
                    }
                    Spacer()
                }.padding(.horizontal, 24).padding(.top, 46)
            }
            .frame(width: width, height: height).clipped()
            .foregroundStyle(.white)
        }
    }

    private func timeGauge(_ scale: CGFloat) -> some View {
        VStack(spacing: 0) {
            if let minutes = draft.minutes {
                Text("\(minutes)").font(.system(size: 44 * scale, weight: .medium, design: .rounded))
                    .monospacedDigit()
                Text("MIN").tracking(2 * scale).font(.system(size: 16 * scale, weight: .medium))
            } else {
                Image(systemName: "infinity").font(.system(size: 40 * scale, weight: .medium))
                Text("Untimed").font(.system(size: 18 * scale, weight: .medium))
            }
        }.shadow(color: .cyan.opacity(0.5), radius: 6)
            .accessibilityElement(children: .combine)
    }

    private func modeGauge(_ scale: CGFloat) -> some View {
        VStack(spacing: 6 * scale) {
            Image(systemName: draft.mode == .focus ? "scope" : "moon.fill")
                .font(.system(size: 35 * scale, weight: .medium))
            Text(draft.mode.rawValue).font(.system(size: 19 * scale, weight: .semibold, design: .rounded))
        }.shadow(color: .cyan.opacity(0.5), radius: 6)
            .accessibilityElement(children: .combine)
    }
}

private struct IgnitionStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let light = Color(red: 0.42, green: 0.83, blue: 1)
        configuration.label
            .foregroundStyle(.white)
            .shadow(color: light.opacity(0.65), radius: 4)
            .background {
                Circle().fill(LinearGradient(colors: [Ink.forest, Ink.text, .black], startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().strokeBorder(light, lineWidth: pressed ? 4 : 2))
                    .shadow(color: light.opacity(pressed ? 1 : 0.55), radius: pressed ? 14 : 6)
                    .shadow(color: .black, radius: 4, y: 4)
            }
            .scaleEffect(pressed && !reduceMotion ? 0.94 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: pressed)
    }
}
