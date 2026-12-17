import RideCore
import SwiftUI
import AVFoundation
import Combine

enum DriveSound: String, CaseIterable {
    case off = "Off", road = "Road hum", rain = "Rain on glass", wind = "Open highway"
    case night = "Night drive", country = "Countryside", cockpit = "Racing cockpit"
}

@MainActor final class DriveAtmosphere: ObservableObject {
    @Published var sound = DriveSound(rawValue: UserDefaults.standard.string(forKey: "driveSound") ?? "") ?? .off {
        didSet { UserDefaults.standard.set(sound.rawValue, forKey: "driveSound"); update() }
    }
    @Published var volume = UserDefaults.standard.object(forKey: "driveVolume") as? Double ?? 0.22 {
        didSet { UserDefaults.standard.set(volume, forKey: "driveVolume"); player?.volume = Float(volume) }
    }
    @Published var weatherEnabled = UserDefaults.standard.bool(forKey: "journeyWeather") {
        didSet { UserDefaults.standard.set(weatherEnabled, forKey: "journeyWeather") }
    }
    private var player: AVAudioPlayer?
    private var playing: DriveSound?
    private var running = false
    func setRunning(_ value: Bool) {
        guard running != value else { return }
        running = value; update()
    }
    private func update() {
        guard running, sound != .off else { player?.pause(); return }
        if playing != sound {
            guard let url = JourneyCatalog.asset(sound.rawValue, extension: "wav"),
                  let next = try? AVAudioPlayer(contentsOf: url) else { player?.stop(); playing = nil; return }
            player = next; playing = sound; next.numberOfLoops = -1
        }
        player?.volume = Float(volume); player?.play()
    }
}

struct AtmosphereSettings: View {
    @AppStorage("FocusRidePaint") private var paint = Paint.blue
    @ObservedObject var settings: DriveAtmosphere
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Drive atmosphere").font(.headline)
            HStack {
                Text("Car color")
                Spacer()
                ForEach(Paint.allCases, id: \.self) { option in
                    Button { paint = option } label: {
                        Circle().fill(Color(nsColor: option.color)).frame(width: 23, height: 23)
                            .overlay { if paint == option { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                    }.buttonStyle(.plain).help(option.rawValue).accessibilityLabel(option.rawValue)
                        .accessibilityAddTraits(paint == option ? .isSelected : [])
                }
            }
            Divider()
            Picker("Soundscape", selection: $settings.sound) {
                ForEach(DriveSound.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Slider(value: $settings.volume, in: 0...1) { Text("Volume") }.disabled(settings.sound == .off)
            Toggle("Local weather and time", isOn: $settings.weatherEnabled)
            Text("Open-Meteo uses your virtual car’s location.").font(.caption).foregroundStyle(.secondary)
        }.padding().frame(width: 280)
    }
}
