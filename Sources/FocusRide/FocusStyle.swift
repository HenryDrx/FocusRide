import SwiftUI
import UniformTypeIdentifiers
import RideCore

struct AmbientExclusions: View {
    @ObservedObject var model: RideModel
    @State private var open = false
    var body: some View {
        let count = model.ambientExclusions.count
        Button(count == 0 ? "Exclude apps" : "Excluded apps · \(count)", systemImage: "minus.circle") { open.toggle() }
            .popover(isPresented: $open) { ActivityAppPicker(selected: $model.ambientExclusions, ambient: true) }
    }
}

struct ActivityAppPicker: View {
    @Binding var selected: [String: String]
    let ambient: Bool
    var reminders: Binding<Bool>? = nil
    @State private var candidates: [String: String] = [:]
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(ambient ? "Excluded apps" : "App reminders").font(serif(23))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text(ambient ? "Ambient pauses while a checked app is in front. These choices apply to all Ambient drives." : "After 15 seconds in a selected app, the floating timer and menu bar gently remind you of your task.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let reminders {
                Toggle("Remind me during focus sessions", isOn: reminders)
                    .disabled(selected.isEmpty)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(candidates.keys.sorted { candidates[$0]! < candidates[$1]! }, id: \.self) { id in
                        Toggle(candidates[id] ?? id, isOn: Binding(
                            get: { selected[id] != nil },
                            set: { flag in
                                selected[id] = flag ? candidates[id] : nil
                                if flag || selected.isEmpty { reminders?.wrappedValue = flag }
                            }))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 174)
            Button("Choose another app…") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.applicationBundle]
                panel.directoryURL = URL(fileURLWithPath: "/Applications")
                if panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier,
                   id != Bundle.main.bundleIdentifier {
                    let name = url.deletingPathExtension().lastPathComponent
                    candidates[id] = name
                    selected[id] = name
                    reminders?.wrappedValue = true
                }
            }
        }.padding(20).frame(width: 335)
            .onAppear {
                candidates = selected
                for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                    if let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier { candidates[id] = app.localizedName ?? id }
                }
            }
    }
}
