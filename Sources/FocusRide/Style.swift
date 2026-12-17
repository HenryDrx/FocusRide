import SwiftUI
import RideCore

enum Ink {
    static let blue = Color(red: 0.13, green: 0.36, blue: 0.78)
    static let paper = Color(red: 0.955, green: 0.965, blue: 0.978)
    static let card = Color(red: 0.99, green: 0.993, blue: 1)
    static let forest = Color(red: 0.10, green: 0.19, blue: 0.29)
    static let text = Color(red: 0.10, green: 0.14, blue: 0.20)
    static let muted = Color(red: 0.30, green: 0.34, blue: 0.39)
    static let line = Color(red: 0.80, green: 0.82, blue: 0.86)
    static let pale = Color(red: 0.88, green: 0.92, blue: 0.98)
    static let clay = Color(red: 0.65, green: 0.27, blue: 0.15)
}

func miles(_ meters: Double) -> String { String(format: "%.1f mi", meters / 1609.344) }
func driveTime(_ road: Road) -> String { clockText(Int(ceil(road.drivingSeconds))) }
func clockText(_ seconds: Int) -> String {
    let minutes = seconds / 60
    if minutes >= 60 { return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, seconds % 60) }
    return String(format: "%02d:%02d", minutes, seconds % 60)
}
func placeTown(_ place: Place) -> String { String(place.detail.split(separator: ",").first ?? Substring(place.name)) }
func serif(_ size: CGFloat) -> Font { .system(size: size, weight: .regular, design: .serif) }

struct Kicker: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title.uppercased()).font(.system(size: 10, weight: .semibold, design: .monospaced))
            .tracking(1.4).foregroundStyle(Ink.muted)
    }
}

struct ActionButton: ButtonStyle {
    var filled = true
    func makeBody(configuration: Configuration) -> some View {
        Surface(label: configuration.label, pressed: configuration.isPressed, filled: filled)
    }
    private struct Surface<Content: View>: View {
        let label: Content; let pressed, filled: Bool
        @Environment(\.isEnabled) var enabled
        var body: some View {
            label.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 17).padding(.vertical, 11)
                .foregroundStyle(filled ? Ink.card : Ink.forest)
                .background(filled ? Ink.forest : Ink.card, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(filled ? .clear : Ink.line))
                .opacity(enabled ? (pressed ? 0.76 : 1) : 0.42)
        }
    }
}

extension View {
    func atlasCard() -> some View {
        self.background(Ink.card, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Ink.line))
    }
}

extension View {
    func glassPanel(_ radius: CGFloat) -> some View {
        self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.72)))
            .shadow(color: Color.black.opacity(0.13), radius: 9, y: 3)
    }
}
struct ChipStyle: ButtonStyle {
    var selected = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 11, weight: .semibold))
            .foregroundStyle(selected ? .white : Ink.forest).padding(.horizontal, 9).padding(.vertical, 6)
            .background(selected ? Ink.blue : Color.white.opacity(0.75), in: Capsule())
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}
